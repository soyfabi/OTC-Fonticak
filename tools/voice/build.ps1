param([string]$OutputDirectory, [switch]$Probe)
$ErrorActionPreference = 'Stop'
$env:PSModulePath = "$PSHOME\Modules;$env:PSModulePath"
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = "$root/build/voice"
$version = '1.15.0'
$name = "livekit-sdk-windows-x64-$version"
$hash = 'c5c0a7ec5d38d18bffa16af558852a21ea6fbdfb421de0f8577c2c389a3e0185'
$dest = Join-Path $OutputDirectory 'voice'
New-Item -ItemType Directory -Force $work,$dest | Out-Null
$dest = (Resolve-Path $dest).Path
$vs = & "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'Visual Studio C++ x64 tools required' }
if (!(Test-Path "$work/sdk.zip")) {
    Invoke-WebRequest "https://github.com/livekit/client-sdk-cpp/releases/download/v$version/$name.zip" -OutFile "$work/sdk.zip"
}
if ((Get-FileHash "$work/sdk.zip").Hash -ne $hash) {throw 'LiveKit archive checksum mismatch'}
if (!(Test-Path "$work/$name/lib/livekit.lib")) {Expand-Archive "$work/sdk.zip" $work -Force}
$flags = if ($Probe) { '/DVOICE_TEST' } else { '' }
Push-Location $work
try {
    $command = 'call "{0}\VC\Auxiliary\Build\vcvars64.bat" >nul && cl /nologo /EHsc /MD /std:c++20 /O2 /LD /utf-8 {1} /I"{2}\include" "{3}\livekit_voice.cpp" /link /OUT:"{4}\fonticak_voice.dll" /IMPLIB:voice.lib "{2}\lib\livekit.lib" user32.lib' -f $vs,$flags,$name,$PSScriptRoot,$dest
    & cmd.exe /d /c $command
    if ($LASTEXITCODE) {throw 'Voice plugin compilation failed'}
    Copy-Item "$name/bin/*.dll" $dest -Force
    $crt = Get-ChildItem "$vs/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT" -Directory | Sort-Object FullName | Select-Object -Last 1
    if (!$crt) {throw 'MSVC x64 redistributable missing'}
    Copy-Item "$($crt.FullName)/*.dll" $dest -Force
} finally { Pop-Location }
