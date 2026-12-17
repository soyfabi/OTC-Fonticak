param(
    [Parameter(Mandatory)][string]$AstraPath,
    [Parameter(Mandatory)][string]$AssetsPath,
    [Parameter(Mandatory)][string]$FloorMapsPath,
    [Parameter(Mandatory)][string]$ItemsPath,
    [Parameter(Mandatory)][string]$OutputPath
)
$ErrorActionPreference = 'Stop'
$astra = (Resolve-Path -LiteralPath $AstraPath).Path
$assets = (Resolve-Path -LiteralPath $AssetsPath).Path
$floors = (Resolve-Path -LiteralPath $FloorMapsPath).Path
$items = (Resolve-Path -LiteralPath $ItemsPath).Path
$output = [IO.Path]::GetFullPath($OutputPath)
if (Test-Path -LiteralPath $output) { throw "Output already exists: $output" }
foreach ($floor in 0..15) {
    if (-not (Test-Path -LiteralPath "$floors/$floor.otbm" -PathType Leaf)) {
        throw "Missing floor shard $floor.otbm"
    }
}

New-Item -ItemType Directory -Path $output | Out-Null
$typeRecords = [Collections.Generic.Dictionary[int, string]]::new()
$signatures = $null
foreach ($floor in @(7, 8, 9, 10, 11, 12, 13, 14, 15, 0, 1, 2, 3, 4, 5, 6)) {
    $profile = 'hdanim-' + [guid]::NewGuid().ToString('N').Substring(0, 16)
    $workspace = Join-Path $output "worker-$floor"
    New-Item -ItemType Directory -Path $workspace | Out-Null
    New-Item -ItemType Junction -Path "$workspace/data" -Target $assets | Out-Null
    foreach ($resource in @('modules', 'mods', 'layouts')) {
        New-Item -ItemType Junction -Path "$workspace/$resource" -Target "$astra/$resource" | Out-Null
    }
    Copy-Item -LiteralPath "$astra/init.lua" -Destination "$workspace/production-init.lua"
    Copy-Item -LiteralPath "$PSScriptRoot/export_animation.lua" -Destination "$workspace/test.lua"
    Copy-Item -LiteralPath "$floors/$floor.otbm" -Destination "$workspace/source-world.otbm"
    Copy-Item -LiteralPath $items -Destination "$workspace/source-items.otb"
    Set-Content -LiteralPath "$workspace/export-floor.txt" -Value $floor -Encoding ascii
    @"
APP_NAME = "$profile"
assert(loadstring(g_resources.readFileContents('/production-init.lua'), '@production-init.lua'))()
"@ | Set-Content -LiteralPath "$workspace/init.lua" -Encoding ascii
    $stdout = Join-Path $workspace 'stdout.log'
    $process = Start-Process -FilePath "$astra/otclient_dx_x64.exe" -ArgumentList '--test' `
        -WorkingDirectory $workspace -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput $stdout -RedirectStandardError "$workspace/stderr.log"
    Write-Output "Exporting animations on floor $floor (PID $($process.Id))"
    if (-not $process.WaitForExit(1200000)) {
        Stop-Process -Id $process.Id
        throw "Animation export timed out on floor $floor. See $stdout"
    }
    $log = Get-Content -LiteralPath $stdout -Raw
    $sourceMatch = [regex]::Match($log, '\[HD ANIMATION\] OUTPUT: ([^\r\n]+)')
    if (-not $sourceMatch.Success -or $log -match 'ERROR:|Failed to load|unable to create item') {
        throw "Animation export did not complete on floor $floor. See $stdout"
    }
    $source = $sourceMatch.Groups[1].Value.Trim()
    $currentSignatures = (Get-Content -LiteralPath "$source/signatures.txt" -Raw).Trim()
    if ($signatures -and $currentSignatures -ne $signatures) { throw "Asset signatures differ on floor $floor" }
    $signatures = $currentSignatures
    foreach ($record in [IO.File]::ReadLines("$source/types.txt")) {
        if (-not $record) { continue }
        $id = [int]$record.Substring(0, $record.IndexOf(' '))
        if ($typeRecords.ContainsKey($id) -and $typeRecords[$id] -ne $record) {
            throw "Sprite metadata differs for type $id on floor $floor"
        }
        $typeRecords[$id] = $record
    }
    Move-Item -LiteralPath "$source/$floor.txt" -Destination "$output/$floor.txt"
}
Set-Content -LiteralPath "$output/types.txt" -Value ($typeRecords.Values | Sort-Object) -Encoding ascii
Set-Content -LiteralPath "$output/signatures.txt" -Value $signatures -Encoding ascii
Write-Output "Animation source ready: $output"
