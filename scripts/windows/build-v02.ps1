param([switch]$SkipTests, [switch]$RadioOnline)
$ErrorActionPreference='Stop'
$repoRoot=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
Set-Location -LiteralPath $repoRoot
if ((git branch --show-current) -ne 'rishify-windows-v0.2') { throw 'Use the isolated rishify-windows-v0.2 worktree.' }
$env:GRADLE_USER_HOME=Join-Path $repoRoot '.build-tools\gradle'
New-Item -ItemType Directory -Force -Path (Join-Path $repoRoot '.build-tools') | Out-Null
$nativeArchive=Join-Path $repoRoot '.build-tools\mpv-windows-x64.tar.gz'
$expected='256f17cf402c7583b8684d5a7cf585ad1b59695469219671f4887b9d8d272a99'
if (!(Test-Path -LiteralPath $nativeArchive)) {
    Invoke-WebRequest -Uri 'https://github.com/maxrave-dev/simpmusic-files/releases/download/abc/mpv-natives-windows-x64.tar.gz' -OutFile $nativeArchive
}
if ((Get-FileHash -LiteralPath $nativeArchive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected) { throw 'Project-pinned mpv archive checksum mismatch.' }
$nativeRoot=Join-Path $repoRoot 'mpv-natives'
New-Item -ItemType Directory -Force -Path $nativeRoot | Out-Null
tar -xzf $nativeArchive -C $nativeRoot
if ($LASTEXITCODE -ne 0) { throw 'Native archive extraction failed' }
$tasks=@(':desktopApp:createDistributable',':desktopApp:packageMsi')
if (!$SkipTests) { $tasks+=@(':composeApp:jvmTest',':domain:jvmTest',':data:jvmTest',':media-jvm:test') }
$radioArguments=@()
if ($RadioOnline) { $radioArguments+= '-PradioOnline=true' }
& .\gradlew.bat @tasks @radioArguments -PisFullBuild=false --no-configuration-cache --console=plain
if ($LASTEXITCODE -ne 0) { throw 'Windows build or tests failed; inspect Gradle output.' }
