param(
    [Parameter(Mandatory=$true)][string]$AppDirectory,
    [Parameter(Mandatory=$true)][string]$ProfileDirectory
)
$ErrorActionPreference='Stop'
$appDir=(Resolve-Path -LiteralPath $AppDirectory).Path
New-Item -ItemType Directory -Force -Path $ProfileDirectory | Out-Null
$profile=(Resolve-Path -LiteralPath $ProfileDirectory).Path
$testTmp=Join-Path $profile 'tmp'
New-Item -ItemType Directory -Force -Path $testTmp | Out-Null
$oldOptions=$env:JAVA_TOOL_OPTIONS
try {
    $env:JAVA_TOOL_OPTIONS='"-Duser.home=' + $profile + '" "-Djava.io.tmpdir=' + $testTmp + '" -Drishify.testProfile=true -Drishify.startupTrace=true'
    $p=Start-Process -FilePath (Join-Path $appDir 'RishiFy.exe') -PassThru -WindowStyle Normal -RedirectStandardOutput (Join-Path $profile 'runtime.stdout.log') -RedirectStandardError (Join-Path $profile 'runtime.stderr.log')
} finally { $env:JAVA_TOOL_OPTIONS=$oldOptions }
[pscustomobject]@{launcherPid=$p.Id;executable=(Join-Path $appDir 'RishiFy.exe');testHome=$profile} | ConvertTo-Json
while (!$p.HasExited) { Start-Sleep -Seconds 1; $p.Refresh() }
