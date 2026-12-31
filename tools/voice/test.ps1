param([switch]$Manual, [switch]$PrepareOnly)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
Push-Location $root
try {
    $base = "$root/build/voice"
    $test = if ($Manual) { "$base/manual" } else { "$base/probe" }
    New-Item -ItemType Directory -Force $test | Out-Null
    $hash='e97e314cde8907ed0a99aebca43f569f9e1ddb0a04e995c37bd04c4acf202734'
    if (!(Test-Path "$base/livekit.zip")) {
        Invoke-WebRequest 'https://github.com/livekit/livekit/releases/download/v1.14.1/livekit_1.14.1_windows_amd64.zip' -OutFile "$base/livekit.zip"
    }
    if ((Get-FileHash "$base/livekit.zip").Hash -ne $hash) {throw 'Server archive checksum mismatch'}
    Expand-Archive "$base/livekit.zip" "$base/livekit" -Force
    Copy-Item otclient_dx_x64_voice.exe $test -Force
    if ($Manual) {
        Copy-Item init.lua,cacert.pem,voice $test -Recurse -Force
        foreach ($folder in 'data','modules') {
            & robocopy $folder "$test/$folder" /E /XF *.rar *.log /NFL /NDL /NJH /NJS /NP
            if ($LASTEXITCODE -ge 8) {throw 'Could not stage test client'}
        }
        foreach ($user in 'alice','bob') {
            New-Item -ItemType Directory -Force "$test/$user/otcFonticak" | Out-Null
        }
        # Only the test copies enable PTT before game login.
        $lua = Get-Content modules/game_voice/voice.lua -Raw
        $lua += "`nscheduleEvent(function() if not g_game.isOnline() then login() if not window:isVisible() then toggle() end window:setText('Voice Chat - local test') end end, 2000)"
        Set-Content "$test/modules/game_voice/voice.lua" $lua -Encoding ascii
    } else {
        & "$PSScriptRoot/build.ps1" -OutputDirectory $test -Probe
    }
    if (!$PrepareOnly) {
        if ($Manual) { & node tools/voice/probe.mjs --manual }
        else { & node tools/voice/probe.mjs }
        if ($LASTEXITCODE) {throw 'Voice test failed'}
    }
} finally {Pop-Location}
