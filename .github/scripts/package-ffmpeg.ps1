param([Parameter(Mandatory)][string]$ArtifactDir)

$ErrorActionPreference = 'Stop'
# Pin the static Windows x64 release and its GitHub release asset digest together.
$version = '9.1'
$package = "ffmpeg-$version-essentials_build"
$url = "https://github.com/GyanD/codexffmpeg/releases/download/$version/$package.zip"
$sha256 = 'b9bbbb3acece000cbeec994f856649354e52c773807841e78908374b24d658fd'
$archive = Join-Path $env:RUNNER_TEMP "$package.zip"

curl.exe --fail --silent --show-error --location --retry 3 --max-time 300 --output $archive $url
if ($LASTEXITCODE -ne 0) { throw "Failed to download $package" }
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $sha256) {
    throw "SHA-256 mismatch for $package"
}

# ClipRecorder looks for ffmpeg.exe next to the client. Keep the upstream
# license and build/source information without shipping ffplay or ffprobe.
$files = @{
    'bin/ffmpeg.exe' = 'ffmpeg.exe'
    'LICENSE'        = 'FFmpeg-LICENSE.txt'
    'README.txt'     = 'FFmpeg-README.txt'
}
$zip = [System.IO.Compression.ZipFile]::OpenRead($archive)
try {
    foreach ($file in $files.GetEnumerator()) {
        $entry = $zip.GetEntry("$package/$($file.Key)")
        if (!$entry) { throw "Missing $($file.Key) in $package" }
        $target = Join-Path $ArtifactDir $file.Value
        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
    }
} finally {
    $zip.Dispose()
}

& (Join-Path $ArtifactDir 'ffmpeg.exe') -version
if ($LASTEXITCODE -ne 0) { throw 'Packaged FFmpeg failed to start' }
