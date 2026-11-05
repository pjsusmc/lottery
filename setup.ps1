# One-time setup: generates the Android/iOS project folders around the app code,
# adds the internet permission Android needs, then runs the tests.
# Run from this folder in PowerShell:   .\setup.ps1
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

flutter create --org com.ncpicker --project-name nc_lottery_picker --platforms android,ios .

# flutter create adds a sample test that refers to a demo app we don't use.
$sample = "test/widget_test.dart"
if ((Test-Path $sample) -and (Select-String -Path $sample -Pattern "MyApp" -Quiet)) {
    Remove-Item $sample
}

# Release builds on Android need explicit internet permission to download results.
$manifest = "android/app/src/main/AndroidManifest.xml"
if (-not (Select-String -Path $manifest -Pattern "android.permission.INTERNET" -Quiet)) {
    $xml = Get-Content $manifest -Raw
    $xml = [regex]::Replace($xml, '<manifest[^>]*>', "`$0`r`n    <uses-permission android:name=`"android.permission.INTERNET`"/>", 1)
    Set-Content -Path $manifest -Value $xml -NoNewline
}

# App name shown under the icon on Android.
$xml = Get-Content $manifest -Raw
$xml = $xml -replace 'android:label="[^"]*"', 'android:label="NC Lottery Picker"'
Set-Content -Path $manifest -Value $xml -NoNewline

flutter pub get
dart run flutter_launcher_icons
flutter test
Write-Host ""
Write-Host "Setup done. Plug in your phone (USB debugging on) and run:  flutter run --release"
