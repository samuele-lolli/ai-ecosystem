# ==============================================================================
# Ripristina un backup fatto con backup-ecosystem, comprese le versioni dei container.
# Serve per tornare indietro dopo un aggiornamento o per ripartire su un PC nuovo.
#
#   .\scripts\restore-ecosystem.ps1                       elenca i backup disponibili
#   .\scripts\restore-ecosystem.ps1 -Stamp 20261230-0140  ripristina tutto
#   ... -Component hermes | hindsight                     ripristina una sola parte
#
# ATTENZIONE: chat e ricordi successivi al backup vengono persi.
# ==============================================================================
param(
    [string]$Stamp = "",
    [ValidateSet("all", "hermes", "hindsight")][string]$Component = "all",
    [string]$OutDir = "$HOME\hermes-backups",
    [switch]$Yes
)
$ErrorActionPreference = "Stop"
$HermesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes"
$Compose = Join-Path $HermesDir "docker-compose.yml"

if (-not $Stamp) {
    Write-Host "Backup disponibili in ${OutDir}:"
    Get-ChildItem $OutDir -Filter "hermes-backup-*.zip" | Sort-Object Name -Descending | ForEach-Object {
        "  " + ($_.BaseName -replace '^hermes-backup-', '')
    }
    Write-Host "Per ripristinarne uno: .\scripts\restore-ecosystem.ps1 -Stamp <data>"
    return
}

$zip = Join-Path $OutDir "hermes-backup-$Stamp.zip"
$dump = Join-Path $OutDir "hindsight-pg-$Stamp.dump"
$oldCompose = Join-Path $OutDir "docker-compose-$Stamp.yml"
$doHermes = $Component -in "all", "hermes"
$doMemory = $Component -in "all", "hindsight"
if ($doHermes -and -not (Test-Path $zip)) { throw "Manca $zip" }
if ($doMemory -and -not (Test-Path $dump)) { throw "Manca $dump" }

if (-not $Yes) {
    Write-Host "Sto per sostituire i dati attuali ($Component) con il backup $Stamp." -ForegroundColor Yellow
    Write-Host "Chat e ricordi successivi a quel momento andranno persi." -ForegroundColor Yellow
    if ((Read-Host "Scrivi SI per continuare") -ne "SI") { Write-Host "Annullato."; return }
}

function Assert-Ok([string]$What) { if ($LASTEXITCODE -ne 0) { throw "$What non riuscito" } }

# Rimette le versioni dei container registrate con il backup, solo per la parte richiesta.
if (Test-Path $oldCompose) {
    $utf8 = New-Object Text.UTF8Encoding $false
    $now = [IO.File]::ReadAllText($Compose, $utf8)
    $old = [IO.File]::ReadAllText($oldCompose, $utf8)
    $images = @()
    if ($doHermes) { $images += "nousresearch/hermes-agent" }
    if ($doMemory) { $images += "ghcr.io/vectorize-io/hindsight" }
    foreach ($i in $images) {
        $re = [regex]::Escape($i) + '@sha256:[0-9a-f]{64}'
        $now = [regex]::Replace($now, $re, [regex]::Match($old, $re).Value)
    }
    $labels = @()
    if ($doHermes) { $labels += '\(Hermes v[0-9.]+\)' }
    if ($doMemory) { $labels += 'Hindsight v[0-9.]+ \(API' }
    foreach ($re in $labels) {
        $m = [regex]::Match($old, $re)
        if ($m.Success) { $now = [regex]::Replace($now, $re, $m.Value) }
    }
    [IO.File]::WriteAllText($Compose, $now, $utf8)
} else {
    Write-Host "[NOTA] Backup senza versioni registrate: uso quelle attuali." -ForegroundColor Yellow
}

Push-Location $HermesDir
try {
    # Crea container e volumi se mancano (PC nuovo), senza avviare l'assistente.
    docker compose stop gateway hindsight; Assert-Ok "Arresto"
    docker compose up -d hindsight-db; Assert-Ok "Avvio database"
    docker compose create gateway hindsight; Assert-Ok "Creazione container"

    if ($doHermes) {
        Write-Host "Ripristino Hermes..." -ForegroundColor Cyan
        $img = docker inspect --format '{{.Config.Image}}' hermes-gateway
        $vol = docker inspect --format '{{range .Mounts}}{{if eq .Destination \"/opt/data\"}}{{.Name}}{{end}}{{end}}' hermes-gateway
        docker run --rm -u 10000:10000 --entrypoint /opt/hermes/bin/hermes -e HOME=/opt/data -v "${vol}:/opt/data" -v "${OutDir}:/backups:ro" $img import --force "/backups/hermes-backup-$Stamp.zip"
        Assert-Ok "Import Hermes"
        docker run --rm --entrypoint sh -v "${vol}:/opt/data" $img -c "chmod +x /opt/data/bin/* 2>/dev/null || true"
    }
    if ($doMemory) {
        Write-Host "Ripristino memoria..." -ForegroundColor Cyan
        docker cp $dump hindsight-db:/tmp/restore.dump; Assert-Ok "Copia del dump"
        # Database ricreato da zero: niente resti di uno schema piu' recente.
        docker exec hindsight-db sh -c 'set -e; U=$POSTGRES_USER; D=$POSTGRES_DB; until pg_isready -q -U $U -d postgres; do sleep 1; done; dropdb -U $U --force --if-exists $D; createdb -U $U $D; pg_restore -U $U -d $D --no-owner --exit-on-error /tmp/restore.dump; rm -f /tmp/restore.dump'
        Assert-Ok "pg_restore"
    }
    docker compose up -d; Assert-Ok "Avvio"
    if ($doHermes) {
        # Il backup non contiene le librerie dei plugin: su un volume nuovo vanno reinstallate.
        $mem = docker exec -u hermes hermes-gateway hermes memory status | Out-String
        if ($mem -match "dependencies missing") {
            Write-Host "Reinstallo le librerie dei plugin..." -ForegroundColor Cyan
            docker exec -u hermes hermes-gateway hermes pm repair; Assert-Ok "Riparazione librerie"
            docker restart -t 60 hermes-gateway | Out-Null; Assert-Ok "Riavvio Hermes"
        }
    }
} finally { Pop-Location }
Write-Host "[OK] Ripristinato il backup $Stamp ($Component). Controlla con 'docker ps' che tutto torni healthy." -ForegroundColor Green
