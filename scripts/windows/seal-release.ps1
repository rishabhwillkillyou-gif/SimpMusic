param([string]$ReleaseDirectory='output\RishiFy-Windows-v0.2-x64-RC2-P0-Final')
$ErrorActionPreference='Stop'
$release=(Resolve-Path -LiteralPath $ReleaseDirectory).Path
foreach($required in @('artifact-verification.json','installer-payload-verification.json','release-manifest.json','startup-benchmarks.json','runtime-tests.txt','publication-verification.json','library-upgrade-verification.json')) {
    if (!(Test-Path -LiteralPath (Join-Path $release $required))) { throw "Missing release evidence: $required" }
}
foreach($required in @('artifact-verification.json','installer-payload-verification.json','publication-verification.json','library-upgrade-verification.json','radio-p0-verification.json')) {
    if (!(Get-Content -LiteralPath (Join-Path $release $required) -Raw | ConvertFrom-Json).passed) { throw "Release verification has not passed: $required" }
}
$tests=Get-Content -LiteralPath (Join-Path $release 'automated-test-results.json') -Raw | ConvertFrom-Json
if ($tests.totals.failures -or $tests.totals.errors -or $tests.totals.skipped) { throw 'Automated verification is incomplete.' }
$manifest=Get-Content -LiteralPath (Join-Path $release 'release-manifest.json') -Raw | ConvertFrom-Json
$publication=Get-Content -LiteralPath (Join-Path $release 'publication-verification.json') -Raw | ConvertFrom-Json
if ($manifest.sourceCommit -ne $publication.parent.commit -or $manifest.coreCommit -ne $publication.core.commit) { throw 'Report and published source commits differ.' }
$payload=Get-Content -LiteralPath (Join-Path $release 'installer-payload-verification.json') -Raw | ConvertFrom-Json
if ((Get-FileHash -LiteralPath (Join-Path $release 'RishiFy-Windows-v0.2-x64.msi') -Algorithm SHA256).Hash.ToLowerInvariant() -ne $payload.installerSha256) { throw 'MSI changed after payload verification.' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$portable=Join-Path $release 'portable\RishiFy'
$archive=Join-Path $release 'RishiFy-Windows-v0.2-x64-portable.zip'
if (!(Test-Path -LiteralPath $archive)) {
    [IO.Compression.ZipFile]::CreateFromDirectory($portable,$archive,[IO.Compression.CompressionLevel]::Optimal,$true)
}
# Read every ZIP payload entry back and compare it with the runnable image.
$zip=[IO.Compression.ZipFile]::OpenRead($archive)
$zipEntries=0
try {
    foreach($entry in $zip.Entries) {
        if ($entry.FullName.EndsWith('/')) { continue }
        $relative=$entry.FullName.Replace('\','/')
        if (!$relative.StartsWith('RishiFy/') -or $relative.Contains('../')) { throw 'Unexpected portable archive path.' }
        $file=Join-Path $portable $relative.Substring(8)
        $expected=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        $stream=$entry.Open(); $algorithm=[Security.Cryptography.SHA256]::Create()
        try { $actual=([BitConverter]::ToString($algorithm.ComputeHash($stream))).Replace('-','') }
        finally { $stream.Dispose(); $algorithm.Dispose() }
        if($actual -ne $expected){ throw "Portable archive differs: $relative" }
        $zipEntries++
    }
} finally { $zip.Dispose() }
if ($zipEntries -ne @(Get-ChildItem -LiteralPath $portable -Recurse -File).Count) { throw 'Portable archive file count differs.' }
$excluded=@('SHA256SUMS.txt','artifact-sha256.json','checksum-verification.json')
$records=@(Get-ChildItem -LiteralPath $release -Recurse -File | Where-Object {
    $_.FullName -notlike (Join-Path $release 'verification\msi-extracted\*') -and
    $_.Name -notin $excluded
} | Sort-Object FullName | ForEach-Object {
    [pscustomobject]@{path=$_.FullName.Substring($release.Length+1).Replace('\','/');sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant();bytes=$_.Length}
})
$records | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $release 'artifact-sha256.json') -Encoding UTF8
($records | ForEach-Object { $_.sha256+'  '+$_.path }) | Set-Content -LiteralPath (Join-Path $release 'SHA256SUMS.txt') -Encoding UTF8
foreach($record in $records) {
    if((Get-FileHash -LiteralPath (Join-Path $release $record.path) -Algorithm SHA256).Hash.ToLowerInvariant() -ne $record.sha256){throw "Checksum readback failed: $($record.path)"}
}
[pscustomobject]@{passed=$true;verifiedAt=(Get-Date).ToUniversalTime().ToString('o');hashedFiles=$records.Count;portableZipEntriesVerified=$zipEntries;excluded='Checksum manifests themselves and the redundant administrative MSI extraction';installer=($records | Where-Object path -eq 'RishiFy-Windows-v0.2-x64.msi');portableArchive=($records | Where-Object path -eq 'RishiFy-Windows-v0.2-x64-portable.zip')} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $release 'checksum-verification.json') -Encoding UTF8
Write-Output "Verified $($records.Count) SHA-256 checksums and $zipEntries portable ZIP payload files."
