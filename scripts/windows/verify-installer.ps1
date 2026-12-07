param([string]$ReleaseDirectory='output\RishiFy-Windows-v0.2-x64-RC2-P0-Final',[switch]$ReuseExtraction)
$ErrorActionPreference='Stop'
$release=(Resolve-Path -LiteralPath $ReleaseDirectory).Path
$msi=Join-Path $release 'RishiFy-Windows-v0.2-x64.msi'
$extracted=Join-Path $release 'verification\msi-extracted'
if ((Test-Path -LiteralPath $extracted) -and !$ReuseExtraction) { throw 'Choose a new extraction directory or explicitly reuse existing evidence.' }
if (!$ReuseExtraction) {
New-Item -ItemType Directory -Path $extracted | Out-Null
# Administrative extraction only: does not install or upgrade the user's application.
$log=Join-Path $release 'verification\msi-extraction.log'
$p=Start-Process -FilePath 'msiexec.exe' -ArgumentList @('/a',('"'+$msi+'"'),'/qn',('TARGETDIR="'+$extracted+'"'),'/L*v',('"'+$log+'"')) -PassThru -Wait -WindowStyle Hidden
if ($p.ExitCode -ne 0) { throw "MSI administrative extraction failed: $($p.ExitCode)" }
}
$launchers=@(Get-ChildItem -LiteralPath $extracted -Recurse -Filter RishiFy.exe)
if ($launchers.Count -ne 1) { throw 'Expected one extracted application launcher.' }
$installed=$launchers[0].Directory.FullName
if ((Get-Content -LiteralPath (Join-Path $installed 'app\.package') -Raw).Trim() -ne 'RishiFy') { throw 'Unexpected MSI package marker.' }
$portable=Join-Path $release 'portable\RishiFy'
$checks=@()
Add-Type -AssemblyName System.IO.Compression.FileSystem
$portableStub=@(Get-ChildItem (Join-Path $portable 'app') -Filter 'skiko-awt-runtime-windows-x64-*.jar')
$installedStub=@(Get-ChildItem (Join-Path $installed 'app') -Filter 'skiko-awt-runtime-windows-x64-*.jar')
if ($portableStub.Count -ne 1 -or $installedStub.Count -ne 1) { throw 'Expected one Skiko native-resource stub in each image.' }
# Compose extracts native DLLs and emits an empty resource JAR. ZIP timestamps
# differ between packaging tasks; compare every uncompressed entry instead.
function Read-ZipEntries($file) {
    $zip=[IO.Compression.ZipFile]::OpenRead($file)
    try {
        @($zip.Entries | ForEach-Object {
            $stream=$_.Open(); $memory=New-Object IO.MemoryStream
            try { $stream.CopyTo($memory); $_.FullName+':'+[Convert]::ToBase64String($memory.ToArray()) }
            finally { $stream.Dispose(); $memory.Dispose() }
        }) | Sort-Object
    } finally { $zip.Dispose() }
}
if (Compare-Object @(Read-ZipEntries $portableStub[0].FullName) @(Read-ZipEntries $installedStub[0].FullName)) { throw 'Skiko resource-stub entries differ.' }
foreach ($file in Get-ChildItem -LiteralPath $portable -Recurse -File) {
    $relative=$file.FullName.Substring($portable.Length+1)
    # jpackage's app-image build marker is intentionally omitted by its MSI packager.
    if ($relative -eq 'app\.jpackage.xml') { continue }
    if ($relative -eq ('app\'+$portableStub[0].Name)) {
        $checks += [pscustomobject]@{path=$relative;installedPath=('app\'+$installedStub[0].Name);comparison='All uncompressed ZIP entries identical; ZIP timestamps differ'}
        continue
    }
    $other=Join-Path $installed $relative
    if (!(Test-Path -LiteralPath $other)) { throw "Missing MSI payload: $relative" }
    $expected=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    $actual=(Get-FileHash -LiteralPath $other -Algorithm SHA256).Hash
    if ($expected -ne $actual) {
        if ($relative -ne 'app\RishiFy.cfg') { throw "MSI payload mismatch: $relative" }
        $left=[IO.File]::ReadAllText($file.FullName).Replace($portableStub[0].Name,'SKIKO_NATIVE_RESOURCE_STUB')
        $right=[IO.File]::ReadAllText($other).Replace($installedStub[0].Name,'SKIKO_NATIVE_RESOURCE_STUB')
        if ($left -ne $right) { throw 'Launcher configuration differs beyond the equivalent native-resource stub filename.' }
    }
    $checks += [pscustomobject]@{path=$relative;sha256=$expected.ToLowerInvariant();bytes=$file.Length}
}
$extra=@(Get-ChildItem -LiteralPath $installed -Recurse -File | Where-Object {$_.FullName -ne (Join-Path $installed 'app\.package')}).Count-$checks.Count
if ($extra -ne 0) { throw "Unexpected MSI payload files: $extra" }
[pscustomobject]@{passed=$true;method='Windows Installer administrative extraction; runtime payload hashes compared with portable image; native-resource stub ZIP contents compared independently of timestamps';excludedBuildMetadata=@('portable:app\.jpackage.xml','MSI:app\.package');launcherConfigComparison='Identical after normalizing equivalent Skiko resource-stub filename';installerSha256=(Get-FileHash -LiteralPath $msi -Algorithm SHA256).Hash.ToLowerInvariant();files=$checks.Count;payload=$checks} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $release 'installer-payload-verification.json')
$cds=Start-Process -FilePath (Join-Path $portable 'runtime\bin\java.exe') -ArgumentList @('-Xshare:on','-version') -Wait -PassThru -WindowStyle Hidden -RedirectStandardError (Join-Path $release 'verification\cds-validation.txt') -RedirectStandardOutput (Join-Path $release 'verification\cds-validation.stdout.txt')
if ($cds.ExitCode -ne 0) { throw 'Bundled runtime CDS validation failed.' }
Write-Output "Verified $($checks.Count) MSI payload files against the portable image."
