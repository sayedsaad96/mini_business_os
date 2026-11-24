#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Apk,
    [string] $Bundle,
    [string] $ApplicationId = $env:MBOS_ANDROID_APPLICATION_ID,
    [string] $CertificateSha256 = $env:MBOS_ANDROID_CERTIFICATE_SHA256,
    [string] $BuildToolsPath = $env:MBOS_ANDROID_BUILD_TOOLS
)

$ErrorActionPreference = 'Stop'
if ($ApplicationId -cnotmatch '^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$' -or
    $ApplicationId -match '^com\.example(?:\.|$)') {
    throw 'Set the approved Android application ID before verifying a distribution artifact.'
}
$expectedDigest = $CertificateSha256 -replace ':', ''
if ($expectedDigest -notmatch '^[a-f0-9]{64}$') {
    throw 'Set the expected Android signing certificate SHA-256 fingerprint.'
}

if (-not $BuildToolsPath) { throw 'Set MBOS_ANDROID_BUILD_TOOLS to the Android SDK build-tools version directory.' }
$aapt2 = Join-Path $BuildToolsPath $(if ($IsWindows) { 'aapt2.exe' } else { 'aapt2' })
$apksigner = Join-Path $BuildToolsPath $(if ($IsWindows) { 'apksigner.bat' } else { 'apksigner' })
$apkPath = (Resolve-Path -LiteralPath $Apk).Path
$permissions = & $aapt2 dump permissions $apkPath
if ($LASTEXITCODE -ne 0) { throw 'aapt2 could not read the APK manifest.' }
$signature = & $apksigner verify --print-certs $apkPath
if ($LASTEXITCODE -ne 0) { throw 'apksigner could not verify the APK signature.' }

$problems = [System.Collections.Generic.List[string]]::new()
$package = [regex]::Match(($permissions -join "`n"), '(?m)^package:\s*(?<id>\S+)').Groups['id'].Value
if ($package -match '^com\.example(?:\.|$)') { $problems.Add('APK has an example package ID.') }
if ($package -cne $ApplicationId) { $problems.Add('APK package ID differs from the approved application ID.') }
if (-not ($permissions -match "^uses-permission: name='android\.permission\.INTERNET'(?:\s|$)")) {
    $problems.Add('APK does not declare android.permission.INTERNET.')
}
if ($signature -match '(?i)certificate DN:.*\bCN\s*=\s*Android Debug(?:\s*,|\s*$)') {
    $problems.Add('APK uses an Android Debug certificate.')
}
$digests = @($signature | ForEach-Object {
    if ($_ -match '^.*certificate SHA-256 digest:\s*([a-f0-9]{64})\s*$') { $Matches[1] }
} | Sort-Object -Unique)
if ($digests.Count -ne 1 -or $digests[0] -ne $expectedDigest) {
    $problems.Add('APK signing certificate differs from the approved certificate.')
}
if ($problems.Count) { throw ($problems -join [Environment]::NewLine) }

if ($Bundle) {
    $bundlePath = (Resolve-Path -LiteralPath $Bundle).Path
    $exe = if ($IsWindows) { '.exe' } else { '' }
    $jarsigner = Join-Path $env:JAVA_HOME "bin/jarsigner$exe"
    $keytool = Join-Path $env:JAVA_HOME "bin/keytool$exe"
    $verification = & $jarsigner '-J-Duser.language=en' '-J-Duser.country=US' -verify $bundlePath
    if ($LASTEXITCODE -ne 0 -or $verification -notcontains 'jar verified.' -or
        ($verification -match 'unsigned entries')) {
        throw 'The Android App Bundle contains unsigned entries or its signature could not be verified.'
    }
    $certificate = & $keytool '-J-Duser.language=en' '-J-Duser.country=US' -printcert -jarfile $bundlePath
    if ($LASTEXITCODE -ne 0) { throw 'keytool could not read the Android App Bundle certificate.' }
    $signers = @($certificate -match '^Signer #\d+:\s*$')
    $leafDigest = [regex]::Match(($certificate -join "`n"), '(?m)^\s*SHA256:\s*([a-fA-F0-9:]+)').Groups[1].Value -replace ':', ''
    if ($signers.Count -ne 1 -or $leafDigest -ne $expectedDigest) {
        throw 'The Android App Bundle signer differs from the approved certificate.'
    }
}

Write-Output "Verified Android distribution package $package."
