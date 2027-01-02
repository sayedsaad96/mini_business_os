param(
  [switch]$SkipCapture
)

$ErrorActionPreference = 'Stop'

if (-not $SkipCapture) {
  Write-Host '1/3 Capturing real screenshots from live Flutter widgets...' -ForegroundColor Cyan
  flutter test --no-pub --dart-define=CAPTURE_CATALOG=true test/catalog/capture_catalog_screenshots_test.dart
  if ($LASTEXITCODE -ne 0) {
    throw "Screenshot capture failed with exit code $LASTEXITCODE"
  }
} else {
  Write-Host '1/3 Skipping screenshot capture (-SkipCapture).' -ForegroundColor Yellow
}

Write-Host '2/3 Generating User Guide (HTML + PDF)...' -ForegroundColor Cyan
node tool/catalog/build_catalog.mjs
if ($LASTEXITCODE -ne 0) {
  throw "Catalog generation failed with exit code $LASTEXITCODE"
}

Write-Host '3/3 Generating Marketing Portfolio (HTML + PDF)...' -ForegroundColor Cyan
node tool/catalog/build_portfolio.mjs
if ($LASTEXITCODE -ne 0) {
  throw "Portfolio generation failed with exit code $LASTEXITCODE"
}

$outputs = @(
  'docs\catalog\dist\MiniBusinessOS-User-Guide-AR.html',
  'docs\catalog\dist\MiniBusinessOS-User-Guide-AR.pdf',
  'docs\portfolio\dist\MiniBusinessOS-Portfolio-AR.html',
  'docs\portfolio\dist\MiniBusinessOS-Portfolio-AR.pdf'
)

Write-Host ''
Write-Host 'All catalog and portfolio deliverables built successfully:' -ForegroundColor Green
foreach ($file in $outputs) {
  if (Test-Path $file) {
    $mb = [math]::Round((Get-Item $file).Length / 1MB, 2)
    Write-Host "  - $file ($mb MB)"
  }
}
