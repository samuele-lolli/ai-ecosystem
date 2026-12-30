# ==============================================================================
# Prepara i file locali di Hermes (Windows PowerShell).
# Non sovrascrive mai file esistenti.
# ==============================================================================
$ErrorActionPreference = "Stop"

$HermesDir = Join-Path (Split-Path -Parent $PSScriptRoot) "hermes"

$envNuovi = -not (Test-Path (Join-Path $HermesDir "hermes.env")) -and -not (Test-Path (Join-Path $HermesDir "hindsight.env"))

function New-RandomBytes([int]$n) {
    $b = New-Object byte[] $n
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($b); $rng.Dispose()
    return ,$b
}
function New-HexKey { -join ((New-RandomBytes 24) | ForEach-Object { $_.ToString("x2") }) }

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

# Chiavi interne generate a caso, uguali nei due file dove devono coincidere.
if ($envNuovi) {
    $chiavi = @{
        "INSERISCI_PASSWORD_POSTGRES_HEX_32"         = New-HexKey
        "INSERISCI_CHIAVE_API_HINDSIGHT_HEX_32"      = New-HexKey
        "INSERISCI_CHIAVE_UI_CONTROL_PLANE_HEX_32"   = New-HexKey
        "INSERISCI_QUI_SECRET_BASE64_32_BYTE"        = [Convert]::ToBase64String((New-RandomBytes 32))
    }
    foreach ($f in "hermes.env", "hindsight.env") {
        $path = Join-Path $HermesDir $f
        $testo = [IO.File]::ReadAllText($path)
        foreach ($k in $chiavi.Keys) { $testo = $testo.Replace($k, $chiavi[$k]) }
        [IO.File]::WriteAllText($path, $testo)
    }
    Write-Host "[OK] Generate le chiavi interne (database, memoria, accessi)" -ForegroundColor Green
}

Write-Host "`nProssimo passo: inserisci le chiavi OpenCode Go e Tavily in hermes\hermes.env e hermes\hindsight.env, personalizza hermes\hindsight-plugin.json e sostituisci {{NOME}} in hermes\SOUL.md" -ForegroundColor Cyan

