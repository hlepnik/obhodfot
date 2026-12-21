# Authenticode-подпись бинарников Windows.
#
# Секреты (задаются в GitHub Actions / переменных окружения):
#   WINDOWS_CERT_PFX_BASE64  — .pfx-сертификат в base64 (обязателен для подписи)
#   WINDOWS_CERT_PASSWORD    — пароль от .pfx
#   WINDOWS_CERT_TIMESTAMP_URL — RFC3161-сервер меток времени (необязательно)
#
# Если WINDOWS_CERT_PFX_BASE64 не задан, скрипт ничего не подписывает и
# завершается с кодом 0, чтобы сборка без сертификата оставалась рабочей.
param(
  [Parameter(Mandatory = $false)]
  [string[]]$Files = @()
)

$ErrorActionPreference = 'Stop'

$b64 = $env:WINDOWS_CERT_PFX_BASE64
if ([string]::IsNullOrWhiteSpace($b64)) {
  Write-Host '::warning::WINDOWS_CERT_PFX_BASE64 is not configured - skipping Authenticode signing.'
  exit 0
}

$password = $env:WINDOWS_CERT_PASSWORD
if ([string]::IsNullOrEmpty($password)) {
  throw 'WINDOWS_CERT_PASSWORD secret is required for Authenticode signing.'
}

$tempBase = $env:RUNNER_TEMP
if ([string]::IsNullOrWhiteSpace($tempBase)) {
  $tempBase = [IO.Path]::GetTempPath()
}
$pfx = Join-Path $tempBase ('obhodfot-cert-' + [guid]::NewGuid().ToString('N') + '.pfx')

try {
  [IO.File]::WriteAllBytes($pfx, [Convert]::FromBase64String($b64.Trim()))

  $signtool = $null
  $roots = @(
    "${env:ProgramFiles(x86)}\Windows Kits\10\bin",
    "$env:ProgramFiles\Windows Kits\10\bin"
  ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
  foreach ($root in $roots) {
    $candidate = Get-ChildItem -LiteralPath $root -Recurse -Filter 'signtool.exe' -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match '\\x64\\' } |
      Sort-Object FullName -Descending |
      Select-Object -First 1
    if ($candidate) {
      $signtool = $candidate.FullName
      break
    }
  }
  if (-not $signtool) {
    $cmd = Get-Command 'signtool.exe' -ErrorAction SilentlyContinue
    if ($cmd) { $signtool = $cmd.Source }
  }
  if (-not $signtool) {
    Write-Host '::warning::signtool.exe was not found - skipping Authenticode signing.'
    exit 0
  }

  $timestamp = $env:WINDOWS_CERT_TIMESTAMP_URL
  if ([string]::IsNullOrWhiteSpace($timestamp)) {
    $timestamp = 'http://timestamp.digicert.com'
  }

  $targets = @($Files | Where-Object { $_ -and (Test-Path -LiteralPath $_) })
  if ($targets.Count -eq 0) {
    Write-Host 'No files to sign.'
    exit 0
  }

  foreach ($file in $targets) {
    $resolved = (Resolve-Path -LiteralPath $file).Path
    Write-Host "Signing: $resolved"
    & $signtool sign /f $pfx /p $password /fd sha256 /tr $timestamp /td sha256 $resolved
    if ($LASTEXITCODE -ne 0) {
      throw "signtool failed for $resolved (exit code $LASTEXITCODE)"
    }
    $sig = Get-AuthenticodeSignature -LiteralPath $resolved
    if (-not $sig.SignerCertificate) {
      throw "Signature verification failed for ${resolved}: no signer certificate"
    }
    if ($sig.Status -ne 'Valid') {
      # Самоподписанный сертификат даёт NotTrusted/UnknownError, но подпись
      # при этом присутствует — не валим сборку, а предупреждаем.
      Write-Host "::warning::Signature status for ${resolved}: $($sig.Status) $($sig.StatusMessage)"
    }
    Write-Host "Signed: $resolved"
  }
} finally {
  if (Test-Path -LiteralPath $pfx) {
    Remove-Item -LiteralPath $pfx -Force -ErrorAction SilentlyContinue
  }
}
