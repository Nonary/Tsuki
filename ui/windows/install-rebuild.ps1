# Run from the Windows release workspace after building both executables.
param([string]$RuntimePackage, [string]$QtPrefix, [switch]$ValidateOnly, [switch]$UseBuiltPyro, [switch]$StageOnly,
      [string]$StageOutput)
$ErrorActionPreference = 'Stop'
$workspace = (Get-Location).Path
# Keep a verified package only on explicit request. Never promote or overwrite
# a directory when building an installer, even if the caller omits -StageOnly.
if ($PSBoundParameters.ContainsKey('StageOutput')) {
    if (!$StageOnly -or $ValidateOnly -or $StageOutput -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$') {
        throw 'Use -StageOnly -StageOutput with a new directory name in the build workspace.'
    }
    $destination = Join-Path $workspace $StageOutput
    if (Test-Path -LiteralPath $destination) { throw "Refusing to overwrite $destination" }
}
$share = Join-Path $env:USERPROFILE 'Network Share'
$live = Join-Path $share 'Tsuki'
$previous = Join-Path $share 'Tsuki.previous'
$shortcut = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Tsuki Portable.lnk'
if (!$RuntimePackage) { $RuntimePackage = $live }
$backend = Join-Path $workspace 'backend-target\release\tsuki.exe'
$gui = Join-Path $workspace 'ui\windows\out\release\Tsuki.exe'
$providerDir = Join-Path $workspace 'backend-target\release\core-plugins'
$sceneDir = Join-Path $workspace 'ui\windows\out\release\core-plugins'
# Only copy selected build outputs. Extra DLLs and old runtime bindings
# never become part of the next package by directory enumeration.
function Get-ProviderFiles([string]$Root, [string]$Slot, [string]$Family,
                           [string]$Extension, [switch]$Optional, [string]$Name) {
    $suffix = if ($Name) { ".$Name" } else { '' }
    $binding = Join-Path $Root "$Slot$suffix.json"
    if ($Optional -and !(Test-Path -LiteralPath $binding)) { return }
    $file = Get-Item -LiteralPath $binding
    $limit = if ($Optional) { 65536 } else { 4096 }
    if ($file.PSIsContainer -or $file.Length -gt $limit -or
        ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Invalid binding: $binding" }
    $provider = Get-Content -LiteralPath $binding -Raw -Encoding UTF8 | ConvertFrom-Json
    $pattern = '\A' + [regex]::Escape($Family) + '(?:\.[a-z][a-z0-9-]*)*\z'
    if ($provider.contract -cne "$Slot/1" -or $provider.id -isnot [string] -or
        $provider.id.Length -gt 64 -or $provider.id -cnotmatch $pattern -or
        ($Name -and $provider.id -cne "$Family.$Name")) { throw "Invalid provider for $Slot" }
    # One library can serve several contracts. Each binding then names it.
    $library = $provider.id
    if ($null -ne $provider.library) {
        $library = $provider.library
        if ($Extension -ne 'dll' -or $library -isnot [string] -or $library.Length -gt 64 -or
            $library -cnotmatch '\Acore(?:\.[a-z][a-z0-9-]*)+\z') { throw "Invalid library for $Slot" }
    }
    $artifact = Get-Item -LiteralPath (Join-Path $Root ($library + '.' + $Extension))
    if ($artifact.PSIsContainer -or ($artifact.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ($Slot -eq 'client-protocol' -and $artifact.Length -gt 16384)) {
        throw "Invalid artifact for $Slot"
    }
    $binding
    $artifact.FullName
}
# Every plugin of a contract: SLOT.json and any SLOT.NAME.json. The backend
# decides which of them run. A library without a binding is never packaged.
function Get-PluginFiles([string]$Root, [string]$Slot, [string]$Extension = 'dll', [string]$Family = "core.$Slot") {
    Get-ProviderFiles $Root $Slot $Family $Extension -Optional
    if (!(Test-Path -LiteralPath $Root)) { return }
    $prefix = "$Slot."
    foreach ($file in Get-ChildItem -LiteralPath $Root -File | Sort-Object Name) {
        if ($file.Name -ceq "$Slot.json" -or $file.Extension -cne '.json' -or
            !$file.Name.StartsWith($prefix, [StringComparison]::Ordinal)) { continue }
        Get-ProviderFiles $Root $Slot $Family $Extension -Name $file.BaseName.Substring($prefix.Length)
    }
}
$protocolFiles = @(Get-PluginFiles $providerDir 'client-protocol' 'json')
$backendFiles = @(
    Get-ProviderFiles $providerDir 'video-pacing' 'core.vrr' 'dll'
    Get-PluginFiles $providerDir 'video-pacing' 'dll' 'core.vrr'
    $protocolFiles
    foreach ($slot in 'host-provider','session-provider') {
        Get-ProviderFiles $providerDir $slot "core.$slot" 'dll' -Optional
    }
    foreach ($slot in 'session-hooks','video-decode','video-render','video-filter','video-repair','video-source','video-draw','controller-source','desktop-input','audio-output','data-output') {
        Get-PluginFiles $providerDir $slot
    }
) | Select-Object -Unique
$sceneFiles = @(Get-ProviderFiles $sceneDir 'launcher-ui' 'core.launcher-ui' 'rcc')
$pyro = if ($UseBuiltPyro) { Join-Path $workspace 'sdk\modules\client\pyro\streaming-client-pyro.dll' } else { "$RuntimePackage\streaming-client-pyro.dll" }
foreach ($f in $backend,$gui,"$RuntimePackage\UI\platforms\qoffscreen.dll",$pyro) {
    if (!(Test-Path -LiteralPath $f -PathType Leaf)) { throw "Missing build or matching runtime: $f" }
}
if ($ValidateOnly) { Write-Output "Publish destination: $live"; return }
# SDL2-compat loads SDL3 by name before the companion starts. The Qt kit
# under UI is a separate runtime. Never substitute that DLL for the backend.
$sdl2 = (Get-Item -LiteralPath (Join-Path $RuntimePackage 'SDL2.dll')).FullName
if ([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($sdl2)).IndexOf('SDL3.dll', [StringComparison]::OrdinalIgnoreCase) -ge 0) {
    $sdl3 = Join-Path $RuntimePackage 'SDL3.dll'
    if (!(Test-Path -LiteralPath $sdl3 -PathType Leaf) -or (Get-Item -LiteralPath $sdl3).Length -eq 0) {
        throw 'Missing backend dependency: SDL3.dll (SDL2-compat). Supply the matching x64 library beside SDL2.dll.'
    }
}
$parent = if ($StageOnly) { $workspace } else { $share }
$stage = Join-Path $parent ('.Tsuki-stage-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    Get-ChildItem -LiteralPath $RuntimePackage -File | Where-Object { $_.Extension -eq '.dll' -or $_.Name -like 'LICENSE*' } | Copy-Item -Destination $stage
    Copy-Item -LiteralPath "$RuntimePackage\UI" -Destination "$stage\UI" -Recurse
    # The signed ZIP picker uses QtQuick.Dialogs. Older verified runtime
    # packages may have only empty directories for this QML module.
    if ($QtPrefix) {
        foreach ($dll in 'Qt6QuickDialogs2','Qt6QuickDialogs2QuickImpl','Qt6QuickDialogs2Utils') {
            Copy-Item -LiteralPath "$QtPrefix\bin\$dll.dll" -Destination "$stage\UI" -Force
        }
        $src = "$QtPrefix\qml\QtQuick\Dialogs"
        $dest = "$stage\UI\qml\QtQuick\Dialogs"
        & robocopy.exe $src $dest /E /XD .git /XF *plugind.dll *.pdb /NJH /NJS /NFL /NDL /R:0 /W:0 | Out-Null
        if ($LASTEXITCODE -ge 8) {throw 'Failed to stage Qt Quick Dialogs'}
    }
    if (!(Test-Path -LiteralPath "$stage\UI\qml\QtQuick\Dialogs\qmldir" -PathType Leaf)) {
        throw 'Missing QtQuick.Dialogs. Supply -QtPrefix with the same Qt kit used by the launcher.'
    }
    if ($UseBuiltPyro) { Copy-Item -LiteralPath $pyro "$stage\streaming-client-pyro.dll" -Force }
    # Never inherit stale executable QML or pacing code from the runtime package.
    $stageUiPlugins = "$stage\UI\core-plugins"
    if (Test-Path -LiteralPath $stageUiPlugins) { Remove-Item -LiteralPath $stageUiPlugins -Recurse -Force }
    New-Item -ItemType Directory -Path $stageUiPlugins,"$stage\core-plugins" | Out-Null
    Copy-Item -LiteralPath $backendFiles -Destination "$stage\core-plugins"
    if (Test-Path -LiteralPath "$stage\core-plugins\core.video-repair.fsr3.dll") {
        Copy-Item -LiteralPath "$workspace\backend-target\release\LICENSE-FidelityFX.txt" -Destination $stage
    }
    Copy-Item -LiteralPath $sceneFiles -Destination $stageUiPlugins
    # Include the renderer source and the upstream GPL/MPL notices.
    Copy-Item -LiteralPath (Join-Path $workspace 'sdk\runtime\native\dualsense') -Destination "$stage\LICENSE-DualSense" -Recurse
    Copy-Item $gui "$stage\UI\Tsuki.exe" -Force
    foreach ($n in 'tsuki.exe','tsuki-ui-backend.exe') { Copy-Item $backend "$stage\$n" }
    $env:QT_QPA_PLATFORM='offscreen'; $env:QT_QUICK_BACKEND='software'; $env:PATH="$env:WINDIR\System32;$env:WINDIR"
    # Smoke checks read only the staged package's empty preferences.
    $marker = Join-Path $stage 'portable.dat'
    New-Item -ItemType File -Path $marker | Out-Null
    Push-Location $stage
    $oldSandbox = $env:STREAMING_CORE_SANDBOX
    try {
        # Verify the isolated worker and the packaged DLLs independently.
        # The embedded policies can still run when an external DLL is broken.
        $pacing = @('plugins','check-pacing')
        if (Test-Path -LiteralPath '.\core-plugins\core.video-repair.fsr3.dll') {
            $pacing += '--require-timing-proposals'
        }
        foreach ($mode in 'off','on') {
            $env:STREAMING_CORE_SANDBOX = $mode
            & '.\tsuki-ui-backend.exe' @pacing
            if ($LASTEXITCODE -ne 0) { throw "Pacing provider check failed (sandbox $mode)" }
            & '.\tsuki-ui-backend.exe' plugins check-media
            if ($LASTEXITCODE -ne 0) { throw "Media provider check failed (sandbox $mode)" }
        }
        # A scene may load in Qt even if its own settings declaration is
        # unusable. The companion must recognize that exact binding too.
        $inventory = @(& '.\tsuki-ui-backend.exe' plugins list)
        $sceneId = [IO.Path]::GetFileNameWithoutExtension($sceneFiles[1])
        if ($LASTEXITCODE -ne 0 -or !($inventory | Where-Object { $_.StartsWith("$sceneId`tlauncher-ui/1`t") })) {
            throw "The companion did not admit the launcher settings for $sceneId"
        }
        # Binding and artifact alternate. Only the artifact is named by its ID.
        for ($i = 1; $i -lt $protocolFiles.Count; $i += 2) {
            $protocolId = [IO.Path]::GetFileNameWithoutExtension($protocolFiles[$i])
            if (!($inventory | Where-Object { $_.StartsWith("$protocolId`tclient-protocol/1`t") })) {
                throw "The companion did not admit the client protocol for $protocolId"
            }
        }
        & '.\tsuki-ui-backend.exe' fixture
        if ($LASTEXITCODE -ne 0) { throw 'Backend fixture failed' }
        foreach ($check in '--smoke-test','--smoke-test-native','--test-plugin-settings') {
            # Preserve the failing QML component and line for replacement UI authors.
            $start = New-Object System.Diagnostics.ProcessStartInfo
            $start.FileName = "$stage\UI\Tsuki.exe"
            $start.WorkingDirectory = "$stage\UI"
            $start.Arguments = $check
            $start.UseShellExecute = $false
            $start.RedirectStandardError = $true
            $start.EnvironmentVariables['QT_FORCE_STDERR_LOGGING'] = '1'
            $p = [Diagnostics.Process]::Start($start)
            try {
                $errors = $p.StandardError.ReadToEndAsync()
                if (!$p.WaitForExit(25000)) { $p.Kill(); throw "GUI check timed out ($check)" }
                if ($p.ExitCode -ne 0) {
                    $detail = if ($errors.Wait(1000)) { $errors.Result.Trim() } else { '' }
                    throw "GUI check failed ($check, exit $($p.ExitCode))`n$($detail.Substring(0, [Math]::Min(4096, $detail.Length)))"
                }
            } finally { $p.Dispose() }
        }
    } finally {
        $env:STREAMING_CORE_SANDBOX = $oldSandbox
        Pop-Location
    }
    Remove-Item -LiteralPath $marker
    if ($StageOnly) {
        if ($StageOutput) {
            # A sandboxed Qt child can still be releasing a DLL after its
            # parent exits. Retry transient contention, never replace a stage.
            for ($attempt = 0; ; $attempt++) {
                try { [IO.Directory]::Move($stage, $destination); break }
                catch [System.UnauthorizedAccessException], [System.IO.IOException] {
                    if ($attempt -ge 20 -or (Test-Path -LiteralPath $destination)) {throw}
                    Start-Sleep -Milliseconds 250
                }
            }
            Write-Output "Verified package: $destination"
        }
        Write-Output 'Staged package checks passed. No deployment performed.'
        return
    }
    $exe = "$live\UI\Tsuki.exe"
    foreach ($proto in 'TCP','UDP') {
        $name="Tsuki-Launcher-LAN-$proto"
        if (!(Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue)) {
            New-NetFirewallRule -Name $name -DisplayName "Tsuki launcher (local subnet, $proto)" -Program $exe -Direction Inbound -Action Allow -Protocol $proto -RemoteAddress LocalSubnet -Profile Private,Public | Out-Null
        }
    }
    $hadLive = Test-Path -LiteralPath $live
    # Same-volume directory renames only: Move-Item on Windows PowerShell can
    # move individual files and strand an empty, locked UI folder on failure.
    $retired = $null
    if ($hadLive) {
        if (Test-Path -LiteralPath $previous) {
            $retired = Join-Path $share ('.Tsuki-retired-' + [guid]::NewGuid())
            [IO.Directory]::Move($previous, $retired)
        }
        try { [IO.Directory]::Move($live, $previous) } catch {
            if ($retired) { [IO.Directory]::Move($retired, $previous) }; throw
        }
    }
    try { [IO.Directory]::Move($stage, $live) } catch {
        if ($hadLive) { [IO.Directory]::Move($previous, $live) }
        if ($retired) { [IO.Directory]::Move($retired, $previous) }; throw
    }
    $ws=New-Object -ComObject WScript.Shell
    $lnk=$ws.CreateShortcut($shortcut)
    $lnk.TargetPath=$exe
    $lnk.WorkingDirectory="$live\UI"
    $lnk.Description='Tsuki'
    $lnk.IconLocation="$exe,0"
    $lnk.Save()
    if ($ws.CreateShortcut($shortcut).TargetPath -ne $exe) { throw 'Shortcut update failed' }
    if ($retired) { Remove-Item -LiteralPath $retired -Recurse -Force }
    Write-Output "Published: $exe"
} finally { if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force } }
