param(
  [switch]$SkipCapture
)

$ErrorActionPreference = 'Stop'

if (-not $SkipCapture) {
  Write-Host '1/2 Capturing real screenshots from live Flutter widgets...' -ForegroundColor Cyan
  flutter test --no-pub --dart-define=CAPTURE_CATALOG=true test/catalog/capture_catalog_screenshots_test.dart
  if ($LASTEXITCODE -ne 0) {
    throw "Screenshot capture failed with exit code $LASTEXITCODE"
  }
} else {
  Write-Host '1/2 Skipping screenshot capture (-SkipCapture).' -ForegroundColor Yellow
}

Write-Host '2/2 Generating interactive HTML and print-ready PDF sales portfolio...' -ForegroundColor Cyan
node tool/catalog/build_portfolio.mjs
if ($LASTEXITCODE -ne 0) {
  throw "Portfolio generation failed with exit code $LASTEXITCODE"
}

$htmlPath = 'docs\portfolio\dist\MiniBusinessOS-Portfolio-AR.html'
$pdfPath = 'docs\portfolio\dist\MiniBusinessOS-Portfolio-AR.pdf'

Write-Host ''
Write-Host 'Portfolio build completed successfully:' -ForegroundColor Green
foreach ($file in @($htmlPath, $pdfPath)) {
  if (Test-Path $file) {
    $mb = [math]::Round((Get-Item $file).Length / 1MB, 2)
    Write-Host "  - $file ($mb MB)"
  }
}
