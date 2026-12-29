#requires -Version 7.0
param(
    [string]$OutputDir = "$PSScriptRoot/../dist/fonticak",
    [switch]$FromArchive,
    [switch]$TestExecutable
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/..").Path
$destination = [IO.Path]::GetFullPath($OutputDir, $PWD.Path)
$stage = Join-Path $destination ('.pak-' + [guid]::NewGuid())

function Write-Package($name, $files, $required) {
    $path = Join-Path $stage $name
    $zip = [IO.Compression.ZipFile]::Open($path, 'Create')
    try {
        foreach ($entry in ($files.Keys | Sort-Object)) {
            # PhysFS seeks to individual sprites at runtime.
            $level = if ($entry.EndsWith('.spr')) { 'NoCompression' } else { 'Optimal' }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $files[$entry], $entry, $level)
        }
    } finally {
        $zip.Dispose()
    }
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    try {
        foreach ($entry in $required) {
            $item = $zip.GetEntry($entry)
            if (!$item -or !$item.Length) { throw "$name missing or empty entry $entry" }
        }
        Write-Host "$name ($($zip.Entries.Count) entries)"
    } finally {
        $zip.Dispose()
    }
}

[void][IO.Directory]::CreateDirectory($stage)
try {
    $client = @{ 'init.lua' = "$root/init.lua"; 'defaults/config.ini' = "$root/config.ini"; 'cacert.pem' = "$root/cacert.pem" }
    $sprites = @{}
    $tracked = git -C $root -c core.quotepath=false ls-files -- data modules
    if ($LASTEXITCODE) { throw 'Cannot list versioned client resources' }
    foreach ($file in $tracked) {
        if ($file -match '\.(gitignore|md|rar|psd|cpp|h|bat)$') { continue }
        # Match the virtual roots used by init.lua in a development checkout.
        $key = $file.Substring($file.IndexOf('/') + 1)
        if ($key.StartsWith('things/')) {
            $sprites.Add($key, "$root/$file")
        } else {
            $client.Add($key, "$root/$file")
        }
    }
    $source = "$root/data/things"
    if ($FromArchive -or !(Test-Path "$source/860/Tibia.spr") -or !(Test-Path "$source/860/Tibia.dat")) {
        $tar = if ($IsWindows) { "$env:SystemRoot/System32/tar.exe" } else { 'bsdtar' }
        & $tar -xf "$source/860.rar" -C $stage 860/Tibia.dat 860/Tibia.spr
        if ($LASTEXITCODE) { throw 'Unable to extract the 860 sprite resources' }
        $source = $stage
    }
    foreach ($file in 'Tibia.dat', 'Tibia.spr') {
        $sprites["things/860/$file"] = "$source/860/$file"
    }
    Write-Package 'client.pak' $client @('init.lua', 'defaults/config.ini', 'setup.otml', 'corelib/corelib.otmod')
    Write-Package 'sprites.pak' $sprites @('things/860/Tibia.dat', 'things/860/Tibia.spr', 'things/860/Tibia.otfi', 'things/860/global860.otmm')
    foreach ($name in 'client.pak', 'sprites.pak') {
        [IO.File]::Move("$stage/$name", "$destination/$name", $true)
    }
    if ($TestExecutable) {
        # --help mounts and validates both packages before any graphics initialization.
        $exe = Get-ChildItem -LiteralPath $destination -File -Filter 'otclient*.exe'
        if (@($exe).Count -ne 1 -or (Test-Path "$destination/init.lua")) {
            throw 'Expected one Windows client executable and no loose init.lua'
        }
        $process = Start-Process -FilePath $exe.FullName -ArgumentList '--help' -WorkingDirectory $destination -WindowStyle Hidden -PassThru
        if (!$process.WaitForExit(30000)) {
            $process.Kill()
            throw 'Package mount test timed out'
        }
        if ($process.ExitCode -ne 0) { throw "Package mount test failed ($($process.ExitCode))" }
        Write-Host 'Package mount test passed'
    }
} finally {
    if ([IO.Path]::GetDirectoryName($stage) -eq $destination.TrimEnd('\', '/') -and [IO.Path]::GetFileName($stage) -like '.pak-*') {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
