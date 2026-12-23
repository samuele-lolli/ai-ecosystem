# ==============================================================================
# Carica hermes/config.yaml e hermes/SOUL.md nel container e riavvia (Windows).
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

foreach ($f in $files) {
    $src = Join-Path $HermesDir $f

    # Salva copia preventiva del file vivo nel volume prima di sovrascriverlo
    docker exec -u hermes "$Container" sh -c "if [ -f '/opt/data/$f' ]; then cp '/opt/data/$f' '/opt/data/backups/pre-push-$stamp-$f' && chmod 600 '/opt/data/backups/pre-push-$stamp-$f'; fi"
    if ($LASTEXITCODE -ne 0) { throw "Backup preventivo fallito per $f" }

    docker cp "$src" "${Container}:/opt/data/$f"
    if ($LASTEXITCODE -ne 0) { throw "docker cp fallito per $f" }

    docker exec "$Container" chown hermes:hermes "/opt/data/$f"
    if ($LASTEXITCODE -ne 0) { throw "chown fallito per $f" }

    docker exec "$Container" chmod 600 "/opt/data/$f"
    if ($LASTEXITCODE -ne 0) { throw "chmod fallito per $f" }

    Write-Host "[OK] Caricato $f" -ForegroundColor Green
}

$hsPluginSrc = Join-Path $HermesDir "hindsight-plugin.json"
if (Test-Path $hsPluginSrc) {
    docker exec -u hermes "$Container" mkdir -p /opt/data/hindsight
    if ($LASTEXITCODE -ne 0) { throw "Creazione /opt/data/hindsight fallita" }
    docker exec -u hermes "$Container" sh -c "if [ -f '/opt/data/hindsight/config.json' ]; then cp '/opt/data/hindsight/config.json' '/opt/data/backups/pre-push-$stamp-hindsight-config.json' && chmod 600 '/opt/data/backups/pre-push-$stamp-hindsight-config.json'; fi"
    docker cp "$hsPluginSrc" "${Container}:/opt/data/hindsight/config.json"
    if ($LASTEXITCODE -ne 0) { throw "docker cp fallito per hindsight-plugin.json" }
    docker exec "$Container" chown hermes:hermes /opt/data/hindsight/config.json
    docker exec "$Container" chmod 600 /opt/data/hindsight/config.json
    Write-Host "[OK] Caricato hindsight/config.json" -ForegroundColor Green
}

docker restart "$Container" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Riavvio del container fallito" }
Write-Host "[OK] Hermes riavviato" -ForegroundColor Green
