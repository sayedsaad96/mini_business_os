# Run from PowerShell on x64 Windows. The production EXE never includes the test runner.
param([switch]$ReusePublicConfig, [switch]$Test, [switch]$CommercialCandidate, [string]$StagingGateway)
$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '../..')
try {
    $pageOptions = @('--desktop')
    if ($StagingGateway) {
        if ($ReusePublicConfig) { throw 'Supply the staging public key separately.' }
        $pageOptions += "--staging=$StagingGateway"
    }
    if ($ReusePublicConfig) { $pageOptions += '--reuse-public-config' }
    & node tool/release/build-admin.mjs @pageOptions
    if ($LASTEXITCODE) { throw 'Admin bundle validation failed.' }

    $version = '1.0.2903.40'
    $expected = 'EF128016DD1E51C59178C827ED5B8AA3322C57AFA8675D930F8109505542AD74'
    $sdk = New-Item -ItemType Directory -Force -Path 'build/admin-sdk'
    $package = Join-Path $sdk.FullName "webview2.$version.nupkg"
    if (!(Test-Path -LiteralPath $package)) {
        Invoke-WebRequest -UseBasicParsing -Uri "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$version/microsoft.web.webview2.$version.nupkg" -OutFile $package
    }
    if ((Get-FileHash $package -Algorithm SHA256).Hash -ne $expected) {
        throw 'Unexpected WebView2 SDK checksum.'
    }
    $target = if ($Test) { 'build/admin-windows-test' }
              elseif ($StagingGateway) { 'build/commercial-staging/MiniBusiness-Admin-Windows' }
              elseif ($CommercialCandidate) { 'build/commercial-candidate/MiniBusiness-Admin-Windows' }
              else { 'build/linked-delivery/MiniBusiness-Admin-Windows' }
    $out = (New-Item -ItemType Directory -Force -Path $target).FullName
    $files = @('lib/net462/Microsoft.Web.WebView2.Core.dll',
               'lib/net462/Microsoft.Web.WebView2.WinForms.dll',
               'runtimes/win-x64/native/WebView2Loader.dll','LICENSE.txt','NOTICE.txt')
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($package)
    try {
        foreach ($item in $files) {
            $entry = $zip.GetEntry($item)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $out $entry.Name), $true)
        }
    } finally { $zip.Dispose() }

    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $exe = Join-Path $out 'MiniBusiness-Admin.exe'
    $options = @('/nologo','/target:winexe','/platform:x64','/optimize+','/codepage:65001',
        '/win32manifest:admin\windows\app.manifest', '/win32icon:windows\runner\resources\app_icon.ico',
        '/resource:build\admin-desktop.html,admin.html', "/out:$exe",
        "/reference:$out\Microsoft.Web.WebView2.Core.dll", "/reference:$out\Microsoft.Web.WebView2.WinForms.dll",
        '/reference:System.Windows.Forms.dll','/reference:System.Drawing.dll','admin\windows\Program.cs')
    if ($Test) { $options += @('/define:ADMIN_TEST', 'admin\windows\SmokeTest.cs') }
    & $csc @options
    if ($LASTEXITCODE) { throw 'Windows admin compilation failed.' }
    if ($Test) {
        Copy-Item -LiteralPath 'admin/windows/fixture.js' -Destination $out -Force
        $process = Start-Process -FilePath $exe -WorkingDirectory $out -WindowStyle Hidden -PassThru
        if (!$process.WaitForExit(60000)) {
            $process.Kill()
            throw 'Admin WebView2 test timed out.'
        }
        Get-Content -LiteralPath (Join-Path $out 'result.txt') -Encoding UTF8
        if ($process.ExitCode) { throw "Admin test failed ($($process.ExitCode))" }
    } else {
        $deliver = @($exe)
        foreach ($item in $files) { $deliver += Join-Path $out ([IO.Path]::GetFileName($item)) }
        Compress-Archive -LiteralPath $deliver -DestinationPath "$out.zip" -Force
        Write-Output $exe
        Write-Output "$out.zip"
    }
} finally { Pop-Location }
