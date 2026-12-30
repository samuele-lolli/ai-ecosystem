# ==============================================================================
# Backup completo ecosistema: Hermes + Hindsight (export portabile + pg_dump)
# Auto-rileva bank_id da hermes/hindsight-plugin.json (override con -BankId).
# Salva tutto in $HOME\hermes-backups (fuori dal repo Git, ACL ristrette).
# NOTA: i file locali hermes\hermes.env e hermes\hindsight.env NON sono inclusi
# negli archivi: conservali separatamente in un password manager / vault cifrato.
# ==============================================================================
param(
    [string]$BankId = "",
    [string]$OutDir = "$HOME\hermes-backups"
)

$ErrorActionPreference = "Stop"

foreach ($c in @("hermes-gateway", "hindsight", "hindsight-db")) {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $running = docker inspect --format "{{.State.Running}}" $c 2>$null
    $rc = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($rc -ne 0 -or $running -ne "true") {
        throw "Il container '$c' non e' in esecuzione. Avvia prima lo stack (cd hermes; docker compose up -d)."
    }
}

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
$sid = ([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value
icacls $OutDir /inheritance:r /grant:r "*${sid}:(OI)(CI)(M)" | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host "[WARN] ACL restrittive su $OutDir non applicate." -ForegroundColor Yellow
}

$tmpHermes = "/opt/data/backups/.hermes-backup-$stamp.zip"
$tmpBank   = "/tmp/.bank-export-$stamp.zip"
$tmpPg     = "/tmp/.hindsight-$stamp.dump"

try {
    # 1. Hermes hot WAL-safe snapshot
    $hermesZip = Join-Path $OutDir "hermes-backup-$stamp.zip"
    Write-Host "[1/3] Backup Hermes -> $hermesZip" -ForegroundColor Cyan
    docker exec -u hermes hermes-gateway hermes backup -o $tmpHermes
    if ($LASTEXITCODE -ne 0) { throw "hermes backup fallito" }
    docker cp "hermes-gateway:$tmpHermes" $hermesZip
    if ($LASTEXITCODE -ne 0) { throw "docker cp hermes backup fallito" }
    Write-Host "[OK] Hermes: $([Math]::Round((Get-Item $hermesZip).Length / 1MB, 2)) MB" -ForegroundColor Green

    # 2. Export portabile del banco Hindsight (senza embedding: si rigenerano all'import)
    $bankZip = Join-Path $OutDir "hindsight-bank-$BankId-$stamp.zip"
    Write-Host "[2/3] Export portabile Hindsight ($BankId) -> $bankZip" -ForegroundColor Cyan
    docker exec hindsight hindsight-admin export-bank --bank $BankId --output $tmpBank
    if ($LASTEXITCODE -ne 0) { throw "hindsight-admin export-bank fallito" }
    docker cp "hindsight:$tmpBank" $bankZip
    if ($LASTEXITCODE -ne 0) { throw "docker cp hindsight bank export fallito" }
    Write-Host "[OK] Hindsight bank JSON: $([Math]::Round((Get-Item $bankZip).Length / 1KB, 1)) KB" -ForegroundColor Green

    # 3. PostgreSQL 18 full custom-format dump (disaster recovery)
    $pgDump = Join-Path $OutDir "hindsight-pg-$stamp.dump"
    Write-Host "[3/3] pg_dump PostgreSQL 18 -> $pgDump" -ForegroundColor Cyan
    docker exec hindsight-db sh -c "umask 077 && pg_dump -U `"`${POSTGRES_USER:-hindsight}`" -Fc `"`${POSTGRES_DB:-hindsight}`" > '$tmpPg'"
    if ($LASTEXITCODE -ne 0) { throw "pg_dump fallito" }
    docker cp "hindsight-db:$tmpPg" $pgDump
    if ($LASTEXITCODE -ne 0) { throw "docker cp pg_dump fallito" }
    Write-Host "[OK] Postgres dump: $([Math]::Round((Get-Item $pgDump).Length / 1KB, 1)) KB" -ForegroundColor Green

    # 4. Verifica: gli archivi si aprono e il dump e' leggibile. Poi salva le versioni dei container.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    foreach ($z in $hermesZip, $bankZip) {
        $a = [IO.Compression.ZipFile]::OpenRead($z)
        try { if ($a.Entries.Count -eq 0) { throw "Archivio vuoto: $z" } } finally { $a.Dispose() }
    }
    docker exec hindsight-db pg_restore --list $tmpPg | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Il dump PostgreSQL non e' leggibile" }
    Copy-Item (Join-Path (Split-Path -Parent $PSScriptRoot) "hermes\docker-compose.yml") (Join-Path $OutDir "docker-compose-$stamp.yml")
    Write-Host "[OK] Archivi verificati" -ForegroundColor Green

    Write-Host "`nBackup completo completato in $OutDir" -ForegroundColor Green
    Write-Host "[NOTA] Conserva separatamente (es. password manager) hermes\hermes.env e hermes\hindsight.env." -ForegroundColor Yellow
} finally {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    docker exec -u hermes hermes-gateway rm -f $tmpHermes 2>$null | Out-Null
    docker exec hindsight rm -f $tmpBank 2>$null | Out-Null
    docker exec hindsight-db rm -f $tmpPg 2>$null | Out-Null
    $ErrorActionPreference = $prevEap
}
