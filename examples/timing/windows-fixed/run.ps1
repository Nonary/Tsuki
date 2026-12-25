# From an interactive x64 MSVC developer shell on the physical 120 Hz output.
param([Parameter(Mandatory)][string]$Offsets,
      [Parameter(Mandatory)][string]$Package,
      [Parameter(Mandatory)][string]$Results)
$ErrorActionPreference = 'Stop'
$Offsets = (Resolve-Path $Offsets).Path
$Package = (Resolve-Path $Package).Path
$dll = (Resolve-Path (Join-Path $Package 'core-plugins\core.vrr.dll')).Path
if (Test-Path $Results) { throw 'Choose a new results directory' }
$null = New-Item -ItemType Directory $Results
$native = (Resolve-Path "$PSScriptRoot\..\..\..\sdk\runtime\native").Path
$originalPath = $env:Path
Push-Location $Results
try {
    & cl.exe /nologo /O2 /EHsc /std:c++17 "/I$native" "$PSScriptRoot\handoff.cpp" /link user32.lib gdi32.lib d3d11.lib dxgi.lib dcomp.lib
    if ($LASTEXITCODE -ne 0) { throw 'Fixture build failed' }
    $env:Path = "$Package;$originalPath"
    foreach ($trial in 'stock-1000','one-1000','sync-1000','blank-1000','blank-5000','sync-5000','one-5000','stock-5000','aim-1000','aim-5000') {
        if (Get-Process -Name 'moonlight-7','moonlight-7-ui-backend' -ErrorAction SilentlyContinue) { throw 'Viewer is in use' }
        $arm,$phase = $trial.Split('-')
        # Native stderr is the fixture log, not a PowerShell error record.
        $args = @($arm,('"'+$Offsets+'"'),"$trial.csv",('"'+$dll+'"'),$phase)
        $p = Start-Process -FilePath .\handoff.exe -ArgumentList $args -WindowStyle Hidden -PassThru -RedirectStandardError "$trial.log"
        $null = $p.Handle
        if (!$p.WaitForExit(28000)) { $p.Kill(); throw "$trial timed out" }
        if ($p.ExitCode -ne 0) { throw "$trial did not qualify: see $trial.log" }
    }
} finally { Pop-Location; $env:Path = $originalPath }
