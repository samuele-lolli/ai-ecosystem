# ==============================================================================
# Backup completo ecosistema: Hermes + Hindsight (40-year portable JSON + pg_dump)
# Auto-rileva bank_id da hermes/hindsight-plugin.json (override con -BankId).
# Salva tutto in $HOME\hermes-backups (fuori dal repo Git).
# ==============================================================================
param(
    [string]$BankId = "",
    [string]$OutDir = "$HOME\hermes-backups"
)

$ErrorActionPreference = "Stop"

if (-not $BankId) {
    $pluginCfg = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes\hindsight-plugin.json"
    if (Test-Path $pluginCfg) {
        try {
            $parsed = Get-Content $pluginCfg -Raw | ConvertFrom-Json
            if ($parsed.bank_id) { $BankId = [string]$parsed.bank_id }
        } catch {}
    }
    if (-not $BankId) { $BankId = "personal" }
}

$stamp = Get-Date -Format "yyyyMMdd-HHmm"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# 1. Hermes hot WAL-safe snapshot
$hermesZip = Join-Path $OutDir "hermes-backup-$stamp.zip"
Write-Host "[1/3] Backup Hermes -> $hermesZip" -ForegroundColor Cyan
docker exec -u hermes hermes-gateway hermes backup -o /opt/data/backups/hermes-backup.zip
if ($LASTEXITCODE -ne 0) { throw "hermes backup fallito" }
docker cp "hermes-gateway:/opt/data/backups/hermes-backup.zip" $hermesZip
if ($LASTEXITCODE -ne 0) { throw "docker cp hermes backup fallito" }
docker exec -u hermes hermes-gateway rm -f /opt/data/backups/hermes-backup.zip
Write-Host "[OK] Hermes: $([Math]::Round((Get-Item $hermesZip).Length / 1MB, 2)) MB" -ForegroundColor Green

# 2. Hindsight portable 40-year JSON archive (no embeddings — regenerated on import)
$bankZip = Join-Path $OutDir "hindsight-bank-$BankId-$stamp.zip"
Write-Host "[2/3] Export portabile Hindsight ($BankId) -> $bankZip" -ForegroundColor Cyan
docker exec hindsight hindsight-admin export-bank --bank $BankId --output /tmp/bank-export.zip
if ($LASTEXITCODE -ne 0) { throw "hindsight-admin export-bank fallito" }
docker cp "hindsight:/tmp/bank-export.zip" $bankZip
if ($LASTEXITCODE -ne 0) { throw "docker cp hindsight bank export fallito" }
docker exec hindsight rm -f /tmp/bank-export.zip
Write-Host "[OK] Hindsight bank JSON: $([Math]::Round((Get-Item $bankZip).Length / 1KB, 1)) KB" -ForegroundColor Green

# 3. PostgreSQL 18 full custom-format dump (disaster recovery)
$pgDump = Join-Path $OutDir "hindsight-pg-$stamp.dump"
Write-Host "[3/3] pg_dump PostgreSQL 18 -> $pgDump" -ForegroundColor Cyan
docker exec hindsight-db sh -c 'pg_dump -U "${POSTGRES_USER:-hindsight}" -Fc "${POSTGRES_DB:-hindsight}" > /tmp/hindsight.dump'
if ($LASTEXITCODE -ne 0) { throw "pg_dump fallito" }
docker cp "hindsight-db:/tmp/hindsight.dump" $pgDump
if ($LASTEXITCODE -ne 0) { throw "docker cp pg_dump fallito" }
docker exec hindsight-db rm -f /tmp/hindsight.dump
Write-Host "[OK] Postgres dump: $([Math]::Round((Get-Item $pgDump).Length / 1KB, 1)) KB" -ForegroundColor Green

Write-Host "`nBackup completo completato in $OutDir" -ForegroundColor Green
