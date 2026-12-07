param([string]$ProfileDirectory=(Join-Path $PSScriptRoot '..\RishiFy-v0.2-RC2-user-test-profile'),[switch]$RadioTrace)
$ErrorActionPreference='Stop'
# Distributed beside the MSI and portable/ folder as Start-Isolated-Test.ps1.
$executable=Join-Path $PSScriptRoot 'portable\RishiFy\RishiFy.exe'
if (!(Test-Path -LiteralPath $executable)) { throw 'Run the release-folder copy of this script: Start-Isolated-Test.ps1.' }
New-Item -ItemType Directory -Force -Path $ProfileDirectory | Out-Null
$testHome=(Resolve-Path -LiteralPath $ProfileDirectory).Path
$testTemp=Join-Path $testHome 'tmp'
New-Item -ItemType Directory -Force -Path $testTemp | Out-Null
$previousOptions=$env:JAVA_TOOL_OPTIONS
try {
    $env:JAVA_TOOL_OPTIONS='"-Duser.home='+$testHome+'" "-Djava.io.tmpdir='+$testTemp+'" -Drishify.testProfile=true'
    if ($RadioTrace) { $env:JAVA_TOOL_OPTIONS+=' -Drishify.radioTrace=true' }
    Start-Process -FilePath $executable -WindowStyle Normal
} finally { $env:JAVA_TOOL_OPTIONS=$previousOptions }
Write-Output "RishiFy RC launched with isolated profile: $testHome"
