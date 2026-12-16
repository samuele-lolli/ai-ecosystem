# ==============================================================================
# Script di installazione/sincronizzazione configurazione OpenCode CLI (Windows)
# Nessun percorso assoluto hardcoded: usa $PSScriptRoot e $HOME
# ==============================================================================
$ErrorActionPreference = "Stop"

$RepoRoot   = Split-Path -Parent $PSScriptRoot
$SourceFile = Join-Path $RepoRoot "opencode\opencode.json"
$TargetDir  = Join-Path $HOME ".config\opencode"
$TargetFile = Join-Path $TargetDir "opencode.json"

if (-not (Test-Path $SourceFile)) {
    throw "File sorgente non trovato: $SourceFile"
}

if (-not (Test-Path $TargetDir)) {
    New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
}

if (Test-Path $TargetFile) {
    $Timestamp  = Get-Date -Format "yyyyMMdd-HHmmss"
    $BackupFile = "$TargetFile.$Timestamp.bak"
    Copy-Item -Path $TargetFile -Destination $BackupFile -Force
    Write-Host "[BACKUP] Configurazione precedente salvata in: $BackupFile" -ForegroundColor Yellow
}

Copy-Item -Path $SourceFile -Destination $TargetFile -Force
Write-Host "[OK] Configurazione applicata in: $TargetFile" -ForegroundColor Green

if (Get-Command opencode -ErrorAction SilentlyContinue) {
    opencode reload | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK] Servizio OpenCode ricaricato con successo." -ForegroundColor Green
    } else {
        Write-Host "[WARN] opencode reload ha restituito exit code $LASTEXITCODE. La config e' stata copiata; verra' letta al prossimo avvio." -ForegroundColor Yellow
    }
} else {
    Write-Host "[INFO] opencode non trovato nel PATH: config copiata, installa la CLI prima di usarla." -ForegroundColor Cyan
}
