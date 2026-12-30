# ==============================================================================
# Controlla la qualita' della memoria senza modificarla.
#   .\scripts\check-memory.ps1               cosa e' stato salvato negli ultimi 30 giorni
#   .\scripts\check-memory.ps1 -Days 90      periodo diverso
#   .\scripts\check-memory.ps1 -TestRules    prova le regole su chat inventate (alcune chiamate al modello)
# ==============================================================================
param([int]$Days = 30, [switch]$TestRules, [string]$BankId = "")
$ErrorActionPreference = "Stop"
if (-not $BankId) {
    $cfg = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes\hindsight-plugin.json"
    $BankId = [string](Get-Content $cfg -Raw -Encoding UTF8 | ConvertFrom-Json).bank_id
}
$name = if ($TestRules) { "hindsight-test-retain-rules.py" } else { "hindsight-memory-check.py" }
docker cp (Join-Path $PSScriptRoot $name) "hindsight:/tmp/$name" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Il container hindsight non risponde. Avvia prima lo stack." }
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if ($TestRules) { docker exec -e PYTHONIOENCODING=utf-8 hindsight python "/tmp/$name" $BankId }
else { docker exec -e PYTHONIOENCODING=utf-8 hindsight python "/tmp/$name" $BankId $Days }
$rc = $LASTEXITCODE
docker exec -u root hindsight rm -f "/tmp/$name"
exit $rc
