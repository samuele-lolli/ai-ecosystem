# ==============================================================================
# Carica hermes/config.yaml e hermes/SOUL.md nel container e riavvia (Windows).
# Da rilanciare ogni volta che modifichi uno dei due file.
# (Le modifiche a hermes/.env richiedono invece: docker compose up -d)
# ==============================================================================
$ErrorActionPreference = "Stop"

$HermesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes"
$Container = "hermes-gateway"

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker non trovato nel PATH. Installa/avvia Docker Desktop."
}

$state = docker inspect --format "{{.State.Running}}" $Container 2>$null
if ($LASTEXITCODE -ne 0 -or $state -ne "true") {
    throw "Il container $Container non e' avviato. Esegui prima: cd hermes; docker compose up -d"
}

foreach ($f in @("config.yaml", "SOUL.md")) {
    $src = Join-Path $HermesDir $f
    if (-not (Test-Path $src)) { throw "Manca hermes\$f - esegui prima scripts\init-hermes.ps1" }

    docker cp "$src" "${Container}:/opt/data/$f"
    if ($LASTEXITCODE -ne 0) { throw "docker cp fallito per $f" }

    docker exec "$Container" chown hermes:hermes "/opt/data/$f"
    if ($LASTEXITCODE -ne 0) { throw "chown fallito per $f" }

    docker exec "$Container" chmod 600 "/opt/data/$f"
    if ($LASTEXITCODE -ne 0) { throw "chmod fallito per $f" }

    Write-Host "[OK] Caricato $f" -ForegroundColor Green
}

docker exec -u hermes "$Container" mkdir -p /opt/data/workspace
if ($LASTEXITCODE -ne 0) { throw "Creazione /opt/data/workspace fallita" }

docker restart "$Container" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Riavvio del container fallito" }
Write-Host "[OK] Hermes riavviato" -ForegroundColor Green