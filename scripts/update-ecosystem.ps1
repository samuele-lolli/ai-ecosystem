# ==============================================================================
# Aggiorna Hermes o Hindsight in modo guidato: backup verificato, nuova versione,
# controlli finali e comando pronto per tornare indietro.
#
#   .\scripts\update-ecosystem.ps1                        mostra versioni attuali e disponibili
#   .\scripts\update-ecosystem.ps1 -Component hermes      aggiorna Hermes all'ultima stabile
#   .\scripts\update-ecosystem.ps1 -Component hindsight   aggiorna Hindsight
#   ... -Version 1.4.1                                    sceglie una versione precisa
#
# Aggiorna un componente per volta e leggi prima le note di rilascio.
# PostgreSQL non viene toccato: un cambio di versione maggiore richiede una migrazione a parte.
# ==============================================================================
param(
    [ValidateSet("", "hermes", "hindsight")][string]$Component = "",
    [string]$Version = "",
    [string]$OutDir = "$HOME\hermes-backups",
    [switch]$Yes
)
$ErrorActionPreference = "Stop"
$HermesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes"
$Compose = Join-Path $HermesDir "docker-compose.yml"
$Utf8 = New-Object Text.UTF8Encoding $false

$Info = @{
    hermes    = @{ Repo = "NousResearch/hermes-agent"; Image = "nousresearch/hermes-agent"; Tag = "v{0}"
                   Service = "gateway"; Container = "hermes-gateway"; Label = '(?<=\(Hermes v)[0-9.]+(?=\))' }
    hindsight = @{ Repo = "vectorize-io/hindsight"; Image = "ghcr.io/vectorize-io/hindsight"; Tag = "{0}"
                   Service = "hindsight"; Container = "hindsight"; Label = '(?<=Hindsight v)[0-9.]+(?= \(API)' }
}

function Get-Current($c) { [regex]::Match([IO.File]::ReadAllText($Compose, $Utf8), $Info[$c].Label).Value }
function Get-Latest($c) {
    $tags = git ls-remote --tags --refs "https://github.com/$($Info[$c].Repo).git"
    if ($LASTEXITCODE -ne 0) { throw "Non riesco a leggere le versioni da GitHub" }
    # Hermes ha anche vecchi tag con la data (v2026.9.24): sono precedenti alla 1.0 e vanno ignorati.
    $tags | ForEach-Object { if ($_ -match 'refs/tags/v(\d{1,3}\.\d+\.\d+)$') { [version]$Matches[1] } } |
        Sort-Object | Select-Object -Last 1 | ForEach-Object { $_.ToString() }
}
function Test-Http401([string]$Path) {
    try { Invoke-WebRequest "http://127.0.0.1:$Path" -UseBasicParsing -TimeoutSec 10 | Out-Null; $false }
    catch { $_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401 }
}
function Get-Port([string]$Name, [int]$Inside) { ((docker port $Name $Inside) | Select-Object -First 1) -replace '^.*:', '' }

if (-not $Component) {
    foreach ($c in "hermes", "hindsight") {
        $cur = Get-Current $c; $new = Get-Latest $c
        if ([version]$new -gt [version]$cur) {
            Write-Host "${c}: installata $cur, disponibile $new" -ForegroundColor Yellow
            Write-Host "   novita':  https://github.com/$($Info[$c].Repo)/releases/tag/v$new"
            Write-Host "   comando:  .\scripts\update-ecosystem.ps1 -Component $c"
        } else { Write-Host "${c}: $cur, gia' aggiornato" -ForegroundColor Green }
    }
    return
}

$i = $Info[$Component]
$cur = Get-Current $Component
$new = if ($Version) { $Version.TrimStart("v") } else { Get-Latest $Component }
if ([version]$new -eq [version]$cur) { Write-Host "$Component e' gia' alla versione $cur." -ForegroundColor Green; return }
if ([version]$new -lt [version]$cur) { throw "$new e' piu' vecchia di $cur. Per tornare indietro usa restore-ecosystem: i dati nuovi non sono leggibili dalle versioni vecchie." }

Write-Host "Aggiornamento di ${Component}: $cur -> $new"
Write-Host "Note di rilascio: https://github.com/$($i.Repo)/releases/tag/v$new"
if (-not $Yes -and (Read-Host "Le hai lette e vuoi procedere? Scrivi SI") -ne "SI") { Write-Host "Annullato."; return }

Write-Host "`n[1/4] Backup" -ForegroundColor Cyan
& (Join-Path $PSScriptRoot "backup-ecosystem.ps1") -OutDir $OutDir
$stamp = (Get-ChildItem $OutDir -Filter "docker-compose-*.yml" | Sort-Object LastWriteTime | Select-Object -Last 1).BaseName -replace '^docker-compose-', ''

Write-Host "`n[2/4] Scarico la versione $new" -ForegroundColor Cyan
$ref = "$($i.Image):$($i.Tag -f $new)"
docker pull $ref
if ($LASTEXITCODE -ne 0) { throw "Download di $ref non riuscito. Non e' stato cambiato nulla." }
$digest = (docker image inspect --format '{{join .RepoDigests \"\n\"}}' $ref) | Where-Object { $_ -like "$($i.Image)@sha256:*" } | Select-Object -First 1
if ($digest -notmatch '@sha256:[0-9a-f]{64}$') { throw "Digest non trovato per $ref. Non e' stato cambiato nulla." }

Write-Host "`n[3/4] Riavvio con la versione nuova" -ForegroundColor Cyan
$text = [IO.File]::ReadAllText($Compose, $Utf8)
$text = [regex]::Replace($text, [regex]::Escape($i.Image) + '@sha256:[0-9a-f]{64}', $digest)
$text = [regex]::Replace($text, $i.Label, $new)
[IO.File]::WriteAllText($Compose, $text, $Utf8)
Push-Location $HermesDir
try { docker compose up -d $i.Service; $upRc = $LASTEXITCODE } finally { Pop-Location }

Write-Host "`n[4/4] Controlli (possono volerci alcuni minuti)" -ForegroundColor Cyan
$problems = @()
if ($upRc -ne 0) { $problems += "il container non e' partito" }
$deadline = (Get-Date).AddMinutes(15)
do {
    Start-Sleep -Seconds 5
    $health = docker inspect --format '{{.State.Health.Status}}' $i.Container
} while ($health -ne "healthy" -and (Get-Date) -lt $deadline)
if ($health -ne "healthy") { $problems += "$($i.Container) non e' healthy" }
foreach ($p in @("hermes-gateway", 9120, "api/sessions"), @("hindsight", 8888, "v1/default/banks"), @("hindsight", 9999, "api/banks")) {
    if (-not (Test-Http401 "$(Get-Port $p[0] $p[1])/$($p[2])")) { $problems += "$($p[0]):$($p[1]) non risponde o non chiede la password" }
}
$mem = docker exec -u hermes hermes-gateway hermes memory status | Out-String
if ($mem -notmatch 'Status:\s+available') { $problems += "Hermes non raggiunge la memoria" }

$back = ".\scripts\restore-ecosystem.ps1 -Stamp $stamp -Component $Component"
if ($problems) {
    Write-Host "`n[ATTENZIONE] Qualcosa non va:" -ForegroundColor Red
    $problems | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
    Write-Host "Per tornare alla versione ${cur}:  $back"
    exit 1
}
Write-Host "`n[OK] $Component aggiornato a $new e funzionante." -ForegroundColor Green
Write-Host "Ora prova una chat. Se qualcosa non ti convince, torni indietro con:  $back"
Write-Host "I plugin si aggiornano a parte: docker exec -u hermes hermes-gateway hermes plugins check-updates"
