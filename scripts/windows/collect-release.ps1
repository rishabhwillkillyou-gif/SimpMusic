param([string]$OutputDirectory='output\RishiFy-Windows-v0.2-x64-RC2-P0-Final', [string]$BuildLog='.build-tools\build-radio-p0-final.log')
$ErrorActionPreference='Stop'
$repoRoot=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
Set-Location -LiteralPath $repoRoot
$release=Join-Path $repoRoot $OutputDirectory
New-Item -ItemType Directory -Force -Path $release | Out-Null
if (!(Select-String -LiteralPath $BuildLog -Pattern 'BUILD SUCCESSFUL' -Quiet)) { throw 'Final build has not passed.' }
$portable=Join-Path $release 'portable'
if (Test-Path -LiteralPath $portable) { throw 'A portable release is already present; preserve it and choose a new output directory.' }
New-Item -ItemType Directory -Path $portable | Out-Null
Copy-Item -LiteralPath 'desktopApp\build\compose\binaries\main\app\RishiFy' -Destination $portable -Recurse
Copy-Item -LiteralPath 'desktopApp\build\compose\binaries\main\msi\RishiFy-2.2.1.msi' -Destination (Join-Path $release 'RishiFy-Windows-v0.2-x64.msi')
Copy-Item -LiteralPath 'LICENSE','branding\windows-v0.2-engineering-report.txt','branding\windows-v0.2-changelog.txt' -Destination $release
$logs=Join-Path $release 'verification'
New-Item -ItemType Directory -Path $logs | Out-Null
Copy-Item -LiteralPath $BuildLog,'.build-tools\network-recovery-concurrent-fixture.log' -Destination $logs
$testResults=@{
    'domain'='core\domain\build\test-results\jvmTest'
    'data'='core\data\build\test-results\jvmTest'
    'native'='core\media\media-jvm\build\test-results\test'
    'desktop'='composeApp\build\test-results\jvmTest'
}
foreach ($suite in $testResults.Keys) {
    $target=Join-Path $logs $suite
    New-Item -ItemType Directory -Path $target | Out-Null
    Get-ChildItem -LiteralPath $testResults[$suite] -Filter '*.xml' | Copy-Item -Destination $target
}
$installerPath=(Resolve-Path -LiteralPath (Join-Path $release 'RishiFy-Windows-v0.2-x64.msi')).Path
$installer=New-Object -ComObject WindowsInstaller.Installer
$database=$installer.OpenDatabase($installerPath,0)
$view=$database.OpenView('SELECT `Property`, `Value` FROM `Property`')
$view.Execute()
$properties=@{}
while($record=$view.Fetch()) {
    if($record.StringData(1) -in @('ProductName','ProductVersion','UpgradeCode','Manufacturer')) { $properties[$record.StringData(1)]=$record.StringData(2) }
}
$properties | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $release 'installer-properties.json')
Get-FileHash -LiteralPath $installerPath,(Join-Path $portable 'RishiFy\RishiFy.exe') -Algorithm SHA256 | Select-Object Hash,Path | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $release 'artifact-sha256.json')
Write-Output $release
