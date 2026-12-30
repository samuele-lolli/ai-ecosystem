# ==============================================================================
# Applica al banco Hindsight le regole di memoria e le Pages del repository
# (hermes\hindsight-bank-template.json e hermes\hindsight-pages.json).
# Si puo' rilanciare quando vuoi: aggiorna le regole, non tocca i ricordi.
# Uso: .\scripts\setup-memory.ps1 [-BankId personal]
# ==============================================================================
param([string]$BankId = "")
$ErrorActionPreference = "Stop"

$Repo = Split-Path -Parent $PSScriptRoot
$PluginJson = Join-Path $Repo "hermes\hindsight-plugin.json"
if (-not $BankId -and (Test-Path $PluginJson)) {
    $BankId = (Get-Content $PluginJson -Raw -Encoding UTF8 | ConvertFrom-Json).bank_id
}
if (-not $BankId) { $BankId = "personal" }

$health = docker inspect --format '{{.State.Health.Status}}' hindsight
if ($health -ne "healthy") { throw "Il container hindsight non e' pronto (stato: $health). Riprova quando 'docker ps' lo mostra healthy." }

$files = @(
    @("hermes\hindsight-bank-template.json", "hindsight-bank-template.json"),
    @("hermes\hindsight-pages.json", "hindsight-pages.json"),
    @("scripts\hindsight-import-bank.py", "hindsight-import-bank.py"),
    @("scripts\hindsight-setup-pages.py", "hindsight-setup-pages.py")
)
try {
    foreach ($f in $files) {
        docker cp (Join-Path $Repo $f[0]) "hindsight:/tmp/$($f[1])" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Copia fallita: $($f[0])" }
    }
    foreach ($s in "hindsight-import-bank.py", "hindsight-setup-pages.py") {
        docker exec -e PYTHONIOENCODING=utf-8 hindsight python "/tmp/$s" $BankId
        if ($LASTEXITCODE -ne 0) { throw "$s fallito" }
    }
    Write-Host "[OK] Memoria '$BankId' allineata al repository" -ForegroundColor Green
} finally {
    docker exec -u root hindsight rm -f ($files | ForEach-Object { "/tmp/$($_[1])" }) | Out-Null
}
