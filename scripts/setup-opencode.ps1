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

try {
    opencode reload | Out-Null
    Write-Host "[OK] Servizio OpenCode ricaricato con successo." -ForegroundColor Green
} catch {
    Write-Host "[INFO] Nessun server OpenCode in background da ricaricare (verra avviato alla prossima esecuzione)." -ForegroundColor Cyan
}
