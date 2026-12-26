# ==============================================================================
# Carica hermes/config.yaml, hermes/SOUL.md e hermes/hindsight-plugin.json
# nel container in modo atomico (chown + chmod 600 prima del mv) e riavvia.
# Pensato per il bootstrap iniziale (o cambi strutturali). Nell'uso quotidiano,
# gestisci impostazioni, app e memorie direttamente dalla Web App.
# (Le modifiche a hermes/hermes.env richiedono invece: docker compose up -d)
# ==============================================================================
$ErrorActionPreference = "Stop"

$HermesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes"
$Container = "hermes-gateway"

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker non trovato nel PATH. Installa/avvia Docker Desktop."
}

$prevEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$state = docker inspect --format "{{.State.Running}}" $Container 2>$null
$inspectRc = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($inspectRc -ne 0 -or $state -ne "true") {
    throw "Il container $Container non e' avviato. Esegui prima: cd hermes; docker compose up -d"
}

$files = @("config.yaml", "SOUL.md")
foreach ($f in $files) {
    $src = Join-Path $HermesDir $f
    if (-not (Test-Path $src)) { throw "Manca hermes\$f - esegui prima scripts\init-hermes.ps1" }
}

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
docker exec -u hermes "$Container" mkdir -p /opt/data/backups /opt/data/workspace
if ($LASTEXITCODE -ne 0) { throw "Creazione directory /opt/data fallita" }

function Push-AtomicFile {
    param(
        [string]$LocalPath,
        [string]$RemoteDest,
        [string]$BackupName
    )
    $tmpRemote = "/opt/data/backups/.push-tmp-$stamp-$BackupName"

    docker exec -u hermes "$Container" sh -c "if [ -f '$RemoteDest' ]; then cp '$RemoteDest' '/opt/data/backups/pre-push-$stamp-$BackupName' && chmod 600 '/opt/data/backups/pre-push-$stamp-$BackupName'; fi"
    if ($LASTEXITCODE -ne 0) { throw "Backup preventivo fallito per $BackupName" }

    docker cp "$LocalPath" "${Container}:${tmpRemote}"
    if ($LASTEXITCODE -ne 0) { throw "docker cp fallito per $BackupName" }

    docker exec "$Container" sh -c "chown hermes:hermes '$tmpRemote' && chmod 600 '$tmpRemote' && mv -f '$tmpRemote' '$RemoteDest'"
    if ($LASTEXITCODE -ne 0) {
        docker exec "$Container" rm -f "$tmpRemote" 2>$null | Out-Null
        throw "Installazione atomica fallita per $BackupName"
    }
}

foreach ($f in $files) {
    Push-AtomicFile -LocalPath (Join-Path $HermesDir $f) -RemoteDest "/opt/data/$f" -BackupName $f
    Write-Host "[OK] Caricato $f" -ForegroundColor Green
}

$hsPluginSrc = Join-Path $HermesDir "hindsight-plugin.json"
if (Test-Path $hsPluginSrc) {
    docker exec -u hermes "$Container" mkdir -p /opt/data/hindsight
    if ($LASTEXITCODE -ne 0) { throw "Creazione /opt/data/hindsight fallita" }
    Push-AtomicFile -LocalPath $hsPluginSrc -RemoteDest "/opt/data/hindsight/config.json" -BackupName "hindsight-config.json"
    Write-Host "[OK] Caricato hindsight/config.json" -ForegroundColor Green
} else {
    Write-Host "[WARN] hermes\hindsight-plugin.json non trovato (saltato)" -ForegroundColor Yellow
}

# Mantieni solo gli ultimi 15 file pre-push-* (5 push completi)
docker exec -u hermes "$Container" sh -c 'ls -1t /opt/data/backups/pre-push-* 2>/dev/null | tail -n +16 | xargs -r rm -f'
if ($LASTEXITCODE -ne 0) { Write-Host "[WARN] Rotazione pre-push-* non riuscita" -ForegroundColor Yellow }

docker restart -t 30 "$Container" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Riavvio del container fallito" }
Write-Host "[OK] Hermes riavviato" -ForegroundColor Green
