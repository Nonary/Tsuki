#Requires -Version 5.1
# Follow the release helper's offline checks on the exact packaged binaries,
# after deployment of the app-local VC runtime. Keep the test profile private.
param([Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $Output).ProviderPath
$spec = Get-Content -LiteralPath "$root\Product.json" -Raw | ConvertFrom-Json
if ($spec.Name -ne 'Tsuki') { throw 'Expected a Tsuki build directory' }
$dir = Join-Path $root ('runtime-' + [Guid]::NewGuid().ToString('N'))
Copy-Item -LiteralPath "$root\payload" -Destination $dir -Recurse
Push-Location $dir
$oldPath = $env:Path
$oldPlatform = $env:QT_QPA_PLATFORM
$oldBackend = $env:QT_QUICK_BACKEND
try {
    $list = Get-Content -LiteralPath "$root\files.sha256" -Encoding UTF8
    foreach ($entry in $list) {
        if ((Get-FileHash -LiteralPath $entry.Substring(66)).Hash -ne $entry.Substring(0,64)) {
            throw "Unexpected package entry $entry"
        }
    }
    "Checked all $($list.Count) staged file hashes."
    $env:PATH = "$env:WINDIR\System32;$env:WINDIR"
    $env:QT_QPA_PLATFORM = 'offscreen'
    $env:QT_QUICK_BACKEND = 'software'
    [void](New-Item -ItemType File -Path 'portable.dat')
    function Test-Companion([string]$Arguments, [switch]$Native) {
        $start = New-Object System.Diagnostics.ProcessStartInfo
        $start.FileName = "$dir\tsuki-ui-backend.exe"
        $start.WorkingDirectory = $dir
        $start.Arguments = $Arguments
        $start.UseShellExecute = $false
        $start.EnvironmentVariables['STREAMING_CORE_SANDBOX'] = if ($Native) { 'off' } else { 'on' }
        $start.RedirectStandardError = $true
        $start.RedirectStandardOutput = $true
        $proc = [Diagnostics.Process]::Start($start)
        try {
            $errorText = $proc.StandardError.ReadToEndAsync()
            $outputText = $proc.StandardOutput.ReadToEndAsync()
            if (!$proc.WaitForExit(25000)) { $proc.Kill(); throw "Companion timed out ($Arguments)" }
            if ($proc.ExitCode) { throw "Companion check failed ($Arguments): $($errorText.Result)" }
            $outputText.Result + $errorText.Result
        } finally { $proc.Dispose() }
    }
    foreach ($check in 'plugins check-pacing --require-timing-proposals','plugins check-media') {
        $isolated = Test-Companion $check
        $native = Test-Companion $check -Native
        $pattern = 'core\.client: shared SDK User worker, no additional grants'
        if ($native -match $pattern -or ($check -match 'check-pacing' -and
            [regex]::Matches($isolated, $pattern).Count -ne 1)) {
            throw "Unexpected core sandbox selection ($check)"
        }
    }
    $inventory = Test-Companion 'plugins list'
    if ($inventory -notmatch '(?m)^core\.launcher-ui\s+launcher-ui/1\s') {
        throw 'Missing launcher plugin'
    }
    Test-Companion 'fixture'
    foreach ($check in '--smoke-test','--smoke-test-native','--test-plugin-settings') {
        $start = New-Object System.Diagnostics.ProcessStartInfo
        $start.FileName = "$dir\UI\Tsuki.exe"
        $start.WorkingDirectory = "$dir\UI"
        $start.Arguments = $check
        $start.UseShellExecute = $false
        $start.RedirectStandardError = $true
        $proc = [Diagnostics.Process]::Start($start)
        try {
            $errorText = $proc.StandardError.ReadToEndAsync()
            if (!$proc.WaitForExit(25000)) { $proc.Kill(); throw "Offscreen check timed out ($check)" }
            if ($proc.ExitCode) { throw "Offscreen check failed ($check): $($errorText.Result)" }
            # A child can return success after writing shell caches into
            # the signed generation. Re-open the exact image after each run.
            $state = Test-Companion 'generation status'
            if (!(($state | ConvertFrom-Json).active.sequence)) {
                throw "Launcher invalidated its signed generation ($check)"
            }
            "$check passed"
        } finally { $proc.Dispose() }
    }
} finally {
    $env:Path = $oldPath
    $env:QT_QPA_PLATFORM = $oldPlatform
    $env:QT_QUICK_BACKEND = $oldBackend
    Pop-Location
}
