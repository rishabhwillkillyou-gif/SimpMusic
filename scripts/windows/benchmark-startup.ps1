param(
    [Parameter(Mandatory=$true)][string]$AppDirectory,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [int]$Runs = 3,
    [switch]$UseLauncher
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$appDir = (Resolve-Path -LiteralPath $AppDirectory).Path
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).Path
if (Test-Path -LiteralPath (Join-Path $OutputDirectory 'startup.json')) { throw 'Preserve existing benchmark evidence; choose a new output directory.' }
$java = Join-Path $env:JAVA_HOME 'bin\java.exe'
$cfg = Get-Content -LiteralPath (Join-Path $appDir 'app\RishiFy.cfg')
$cp = ($cfg | Where-Object { $_.StartsWith('app.classpath=') } | ForEach-Object { $_.Substring(14).Replace('$APPDIR', "$appDir\app") }) -join ';'
$opts = @($cfg | Where-Object { $_.StartsWith('java-options=') } | ForEach-Object { $_.Substring(13).Replace('$APPDIR', "$appDir\app") })
$results = @()
for ($i=1; $i -le $Runs; $i++) {
    # A test-only home isolates preferences, database, locks and radio history from the user.
    # The first run is a fresh profile; later runs reuse it. This does not flush OS disk caches.
    $testHome = Join-Path $OutputDirectory 'profile'
    New-Item -ItemType Directory -Force -Path $testHome | Out-Null
    $testTmp = Join-Path $testHome 'tmp'
    New-Item -ItemType Directory -Force -Path $testTmp | Out-Null
    $args = @($opts) + @("-Duser.home=$testHome", "-Djava.io.tmpdir=$testTmp", '-Drishify.testProfile=true', '-Drishify.startupTrace=true', '-Djava.awt.headless=false', '-cp', $cp, 'com.maxrave.simpmusic.MainKt')
    # Java's @argfile avoids Windows' command-line limit for a long packaged classpath.
    $argumentFile = Join-Path $OutputDirectory "run-$i.java.args"
    $quoted = ($args | ForEach-Object { '"' + $_.Replace('\','/').Replace('"','\"') + '"' }) -join "`n"
    [IO.File]::WriteAllText($argumentFile, $quoted, (New-Object Text.UTF8Encoding($false)))
    $oldOptions = $env:JAVA_TOOL_OPTIONS
    try {
        if ($UseLauncher) {
            $env:JAVA_TOOL_OPTIONS = '"-Duser.home=' + $testHome + '" "-Djava.io.tmpdir=' + $testTmp + '" -Drishify.testProfile=true -Drishify.startupTrace=true'
            $clock = [Diagnostics.Stopwatch]::StartNew()
            $p = Start-Process -FilePath (Join-Path $appDir 'RishiFy.exe') -PassThru -WindowStyle Normal -RedirectStandardOutput (Join-Path $OutputDirectory "run-$i.stdout.log") -RedirectStandardError (Join-Path $OutputDirectory "run-$i.stderr.log")
        } else {
            $clock = [Diagnostics.Stopwatch]::StartNew()
            $p = Start-Process -FilePath $java -ArgumentList ('"@' + $argumentFile + '"') -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $OutputDirectory "run-$i.stdout.log") -RedirectStandardError (Join-Path $OutputDirectory "run-$i.stderr.log")
        }
    } finally { $env:JAVA_TOOL_OPTIONS = $oldOptions }
    $windowMs = $null
    $tracked = @($p)
    $windowProcess = $p
    while ($clock.Elapsed.TotalSeconds -lt 90) {
        foreach ($candidate in $tracked) {
            $candidate.Refresh()
            if (!$candidate.HasExited -and $candidate.MainWindowHandle -ne 0 -and $candidate.MainWindowTitle -eq 'RishiFy') {
                $windowProcess=$candidate
                $windowMs = $clock.ElapsedMilliseconds
                break
            }
        }
        if ($windowMs) { break }
        if ($UseLauncher -and $tracked.Count -eq 1) {
            $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($p.Id)" -ErrorAction SilentlyContinue)
            foreach ($child in $children) {
                $childProcess=Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue
                if ($childProcess) { $tracked += $childProcess }
            }
        }
        if (@($tracked | Where-Object { !$_.HasExited }).Count -eq 0) { break }
        Start-Sleep -Milliseconds 50
    }
    $results += [pscustomobject]@{run=$i;launcher=[bool]$UseLauncher;profile= $(if($i -eq 1){'fresh profile (OS caches not flushed)'}else{'warm profile'});mainWindowMs=$windowMs;pid=$windowProcess.Id;exited=$windowProcess.HasExited;measuredAt=(Get-Date).ToUniversalTime().ToString('o');executable=(Join-Path $appDir 'RishiFy.exe')}
    $results | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutputDirectory 'startup.json')
    if ($windowMs) {
        Start-Sleep -Seconds 2
        & (Join-Path $env:JAVA_HOME 'bin\jcmd.exe') $windowProcess.Id Thread.print | Set-Content -LiteralPath (Join-Path $OutputDirectory "run-$i.threads.txt")
    }
    # Terminate only the disposable process started by this script; never the installed user app.
    foreach ($candidate in ($tracked | Sort-Object Id -Descending)) { if (!$candidate.HasExited) { Stop-Process -Id $candidate.Id -ErrorAction SilentlyContinue } }
}
$results | Format-Table -AutoSize
