# ==============================================================================
# Inizializza la cartella dati locale di Hermes Agent (Windows PowerShell)
# Copia i template .example in hermes/data/ senza mai sovrascrivere file esistenti
# ==============================================================================
$ErrorActionPreference = "Stop"

$RepoRoot   = Split-Path -Parent $PSScriptRoot
$HermesDir  = Join-Path $RepoRoot "hermes"
$DataDir    = Join-Path $HermesDir "data"

$EnvExample = Join-Path $HermesDir ".env.example"
$CfgExample = Join-Path $HermesDir "config.example.yaml"
$EnvTarget  = Join-Path $DataDir ".env"
$CfgTarget  = Join-Path $DataDir "config.yaml"

if (-not (Test-Path $DataDir)) {
    New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
    Write-Host "[OK] Creata cartella dati locale (ignorata da Git): $DataDir" -ForegroundColor Green
}

if (-not (Test-Path $EnvTarget)) {
    Copy-Item -Path $EnvExample -Destination $EnvTarget
    Write-Host "[OK] Creato file segreti da compilare: $EnvTarget" -ForegroundColor Green
} else {
    Write-Host "[SKIP] $EnvTarget esiste gia (non sovrascritto)." -ForegroundColor Yellow
}

if (-not (Test-Path $CfgTarget)) {
    Copy-Item -Path $CfgExample -Destination $CfgTarget
    Write-Host "[OK] Creata configurazione Hermes: $CfgTarget" -ForegroundColor Green
} else {
    Write-Host "[SKIP] $CfgTarget esiste gia (non sovrascritto)." -ForegroundColor Yellow
}
