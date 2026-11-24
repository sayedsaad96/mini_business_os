#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Executable,
    [string] $CertificateSha256 = $env:MBOS_WINDOWS_CERTIFICATE_SHA256,
    [string] $TimestampUrl = $env:MBOS_WINDOWS_TIMESTAMP_URL,
    [string] $SignToolPath = $env:MBOS_WINDOWS_SIGNTOOL,
    [switch] $VerifyOnly
)

$ErrorActionPreference = 'Stop'
$expectedDigest = $CertificateSha256 -replace ':', ''
if ($expectedDigest -notmatch '^[a-f0-9]{64}$') {
    throw 'Set the approved Windows signing certificate SHA-256 fingerprint.'
}
if (-not $SignToolPath) {
    $command = Get-Command signtool.exe -ErrorAction SilentlyContinue
    if ($command) { $SignToolPath = $command.Source }
    else {
        $sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/bin'
        $SignToolPath = Get-ChildItem -LiteralPath $sdk -Directory |
            Where-Object { $_.Name -match '^\d+(?:\.\d+){3}$' } |
            Sort-Object { [version]$_.Name } -Descending |
            ForEach-Object { Join-Path $_.FullName 'x64/signtool.exe' } |
            Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
            Select-Object -First 1
    }
}
if (-not $SignToolPath) { throw 'Install SignTool or set MBOS_WINDOWS_SIGNTOOL.' }
$path = (Resolve-Path -LiteralPath $Executable).Path
$sha256 = [System.Security.Cryptography.HashAlgorithmName]::SHA256

if (-not $VerifyOnly) {
    $timestampUri = $null
    if (-not [uri]::TryCreate($TimestampUrl, [UriKind]::Absolute, [ref]$timestampUri) -or
        $timestampUri.Scheme -ne 'https') {
        throw 'Set MBOS_WINDOWS_TIMESTAMP_URL to the signing provider HTTPS timestamp endpoint.'
    }
    $certificate = @(Get-ChildItem -Path 'Cert:/CurrentUser/My' -CodeSigningCert | Where-Object {
        $_.HasPrivateKey -and $_.GetCertHashString($sha256) -eq $expectedDigest
    })
    if ($certificate.Count -ne 1) { throw 'The approved code-signing key must be available in the current user certificate store.' }
    & $SignToolPath sign /s My /sha1 $certificate[0].Thumbprint /fd SHA256 /tr $timestampUri.AbsoluteUri /td SHA256 $path
    if ($LASTEXITCODE -ne 0) { throw 'SignTool could not sign and timestamp the Windows executable.' }
}

& $SignToolPath verify /pa /all /tw $path
if ($LASTEXITCODE -ne 0) { throw 'The Windows executable lacks a trusted, timestamped Authenticode signature.' }
$signature = Get-AuthenticodeSignature -LiteralPath $path
if ($signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or
    $signature.SignerCertificate.GetCertHashString($sha256) -ne $expectedDigest -or
    -not $signature.TimeStamperCertificate) {
    throw 'The Windows executable signer or timestamp differs from the distribution policy.'
}
Write-Output 'Verified timestamped Windows Authenticode signature.'
