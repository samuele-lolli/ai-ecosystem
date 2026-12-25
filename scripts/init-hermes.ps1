# ==============================================================================
# Prepara i file locali di Hermes (Windows PowerShell).
# Non sovrascrive mai file esistenti.
# ==============================================================================
$ErrorActionPreference = "Stop"

$HermesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes"

$pairs = @(
    @("hermes.env.example",       "hermes.env"),
    @("hindsight.env.example",    "hindsight.env"),
    @("config.example.yaml",      "config.yaml"),
    @("SOUL.example.md",          "SOUL.md"),
    @("hindsight-plugin.example.json", "hindsight-plugin.json")
)

foreach ($p in $pairs) {
    $src = Join-Path $HermesDir $p[0]
    $dst = Join-Path $HermesDir $p[1]
    if (Test-Path $dst) {
        Write-Host "[SKIP] $($p[1]) esiste gia" -ForegroundColor Yellow
    } else {
        if (-not (Test-Path $src)) { throw "Template mancante: $src" }
        Copy-Item $src $dst
        Write-Host "[OK] Creato hermes\$($p[1])" -ForegroundColor Green
    }
    if ($p[1] -in @("hermes.env", "hindsight.env")) {
        $sid = ([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value
        icacls $dst /inheritance:r /grant:r "*${sid}:(M)" | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "[WARN] ACL $($p[1]) non ristrette; il file resta nel profilo utente." -ForegroundColor Yellow }
    }
}

Write-Host "`nProssimo passo: compila hermes\hermes.env e hermes\hindsight.env, personalizza hermes\hindsight-plugin.json e sostituisci {{NOME}} in hermes\SOUL.md" -ForegroundColor Cyan

