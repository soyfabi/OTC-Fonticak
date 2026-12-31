param([string]$Executable = 'otclient_dx_x64.exe', [string]$Name = 'fonticak-voice-x64')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
if ($Name -notmatch '^[a-zA-Z0-9_-]+$') {throw 'Invalid package name'}
$dir = "$root/dist/$Name"
if (Test-Path $dir) {throw "Select a new -Name to avoid overwriting $dir"}
New-Item -ItemType Directory "$dir/voice" -Force | Out-Null
foreach ($file in 'init.lua','cacert.pem','ffmpeg.exe','LICENSE',$Executable) {
    Copy-Item "$root/$file" $dir
}
foreach ($namePart in 'fonticak_voice.dll','livekit.dll','livekit_ffi.dll','msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll') {
    Copy-Item "$root/voice/$namePart" "$dir/voice"
}
foreach ($folder in 'data','modules') {
    & robocopy "$root/$folder" "$dir/$folder" /E /XD .git /XF *.rar *.log *.key *.pfx .env .gitignore /NFL /NDL /NJH /NJS /NP
    if ($LASTEXITCODE -ge 8) {throw "Copy of $folder failed"}
}
Copy-Item "$root/build/voice/livekit-sdk-windows-x64-1.15.0/share/livekit/build-info.json" "$dir/voice"
Copy-Item "$PSScriptRoot/LiveKit-LICENSE" "$dir/voice"
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($dir,"$dir.zip")
Write-Host "$dir.zip"
