# Hardware regression: run from a 3840x2160 interactive Windows desktop.
param(
    [Parameter(Mandatory=$true)][string]$Backend,
    [ValidateSet('vrr','fixed','control','ultra','ultra-fallback')]
    [string[]]$Cases = @('vrr','fixed','ultra','ultra-fallback')
)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Backend).Path
foreach ($mode in $Cases) {
    $vrr = [int]($mode -eq 'vrr')
    $ull = if ($mode.StartsWith('ultra')) { ' --ultra-low-latency' } else { '' }
    if ($mode -eq 'control') { $ull = ' --fixed-composition-control' }
    $timed = $mode -in 'vrr','control','ultra'
    Write-Output "Testing $mode presentation"
    $feed = Join-Path $env:TEMP ("streaming-timing-" + [guid]::NewGuid() + ".jsonl")
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $exe
    $start.WorkingDirectory = Split-Path $exe
    $start.Arguments = "demo-video --stats --overlay --timing-feed=`"$feed`" --check-backbuffer --presentation=fullscreen,1,0 --vrr=$vrr,1000,9950,120,500,1,0$ull"
    if ($vrr) {
        $trace = Join-Path $env:TEMP ("streaming-flips-" + [guid]::NewGuid())
        $start.Arguments += " --trace-dir=`"$trace`""
    }
    $start.UseShellExecute = $false
    $start.EnvironmentVariables.Remove('MOONLIGHT_VRR_COMPOSITION')
    if ($mode -eq 'ultra-fallback') { $start.EnvironmentVariables['MOONLIGHT_VRR_COMPOSITION'] = '0' }
    $start.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($start)
    try {
        $read = $p.StandardError.ReadToEndAsync()
        if (!$p.WaitForExit(35000)) { $p.Kill(); throw 'Demo timed out' }
        $text = $read.GetAwaiter().GetResult()
        Write-Output $text
        if ($p.ExitCode -ne 0) { throw "Demo exit $($p.ExitCode)" }
        foreach ($seq in 0,29,59) {
            if ($text -notmatch "sequence $seq, different rows 0/2160,") { throw "Missing pixel match for sequence $seq" }
        }
        $samples = @(Get-Content -LiteralPath $feed | ForEach-Object { ConvertFrom-Json $_ })
        if (!($samples | Where-Object { $_.contract -eq 'presentation-timing/1' -and $_.cpu_submit_interval.samples -gt 0 })) { throw 'No live CPU timing snapshots' }
        if ($samples | Where-Object { $_.PSObject.Properties.Name -notcontains 'capture_latency' -or $null -ne $_.capture_latency }) { throw 'Fixture must expose null capture latency, never infer host time' }
        if ($text -match 'GPU timing panel unavailable') { throw 'HUD initialization failed' }
        if ($vrr) {
            # VRR18 scores intervals. The retired input-percentile counters stay zero.
            $learned = @($samples | Where-Object { $_.vrr_policy.evaluated_us -ge 1000000 -and $_.vrr_policy.goal_ppm -eq 995000 -and $_.vrr_policy.cap_us -gt 0 })
            if (!$learned) { throw 'Controller never evaluated one second of VRR intervals' }
            $policy=$learned[-1].vrr_policy
            Write-Output "Controller evaluated $($policy.evaluated_us) us, applied $($policy.applied_us) us, cap $($policy.cap_us) us"
            $points = @($learned | ForEach-Object { $_.graph_frames } | Where-Object { $_.display_kind -eq 1 -and $_.display_interval_us -gt 0 -and $_.target_interval_us -gt 0 -and $_.submit_interval_us -gt 0 -and ($_.valid -band 2) } | Select-Object -ExpandProperty frame -Unique)
            if ($points.Count -lt 60) { throw 'Fewer than 60 aligned decode/target/submit/flip observations' }
            $csv = Get-Item (Join-Path $trace 'session-*\frames.csv')
            $flips = @(Import-Csv -LiteralPath $csv.FullName | Where-Object { [long]$_.display_us -gt 0 })
            if ($flips.Count -lt 60 -or ($flips | Where-Object {
                $_.fixed_mode -or [long]$_.present_id -le 0 -or [long]$_.submitted_us -le 0 -or
                [long]$_.display_us -lt [long]$_.submitted_us -or [long]$_.display_us -gt [long]$_.observed_us
            })) { throw 'Insufficient or invalid VRR flip correlations in frames.csv' }
            Write-Output "Matched $($flips.Count) VRR flips in frames.csv"
        }
        if ($timed) {
            if (!($samples | Where-Object { $_.presenter -eq 'composition-timed' -and $_.independent_flip_interval.samples -gt 0 -and $_.flip_minus_target.samples -gt 0 })) { throw 'No matched display timings in SDK feed' }
            if ($text -notmatch 'IPresentationManager presents [1-9]' -or $text -notmatch 'independent flip present \d+ -> frame') { throw 'No verified compositional independent flip' }
        } elseif ($text -notmatch 'DXGI flip-discard \(standard\)' -or $text -match 'IPresentationManager presents') { throw 'Wrong non-VRR presenter' }
        if ($mode -ne 'ultra' -and ($samples | Where-Object { $null -ne $_.fixed_one_pending_active })) { throw 'Unexpected fixed-refresh handoff on another path' }
        if ($mode -in 'fixed','control','ultra','ultra-fallback') {
            $source = if ($timed) { 'display_event' } else { 'dxgi_refresh_estimate' }
            $kind = if ($mode -eq 'ultra') { 'ullm' } elseif ($mode -eq 'control') { 'composition_control' } else { 'dxgi_vsync' }
            $windows = @($samples.fixed_refresh | Where-Object {
                $_.mode -eq $kind -and $_.endpoint -eq $source -and $_.matched -ge 30 -and
                $_.matched -le $_.accepted -and $_.matched -eq $_.decode_to_display.samples -and
                $_.matched -eq $_.submit_to_display.samples -and $_.decode_to_display.median_us -ge $_.submit_to_display.median_us
            })
            if (!$windows) { throw "Missing matched $kind latency measurements" }
            $last = $windows[-1]
            Write-Output "$kind $source latest window $($last.matched)/$($last.accepted) matched, decode to display median/p95 $($last.decode_to_display.median_us)/$($last.decode_to_display.p95_us) us"
            if ($mode -eq 'ultra') {
                if (!$last.flip_minus_refresh.samples -or $null -eq $last.late_refreshes -or
                    $last.late_refreshes -gt $last.flip_minus_refresh.samples) { throw 'Missing qualified ULLM refresh outcomes' }
                Write-Output "Late for planned refresh $($last.late_refreshes)/$($last.flip_minus_refresh.samples)"
            } elseif ($windows | Where-Object { $null -ne $_.flip_minus_refresh -or $null -ne $_.late_refreshes }) {
                throw 'Non-ULLM path claimed ULLM refresh outcomes'
            }
        } elseif ($samples | Where-Object { $null -ne $_.fixed_refresh }) { throw 'Unexpected fixed V-Sync timing' }
        if ($mode -eq 'ultra') {
            if ($text -notmatch 'latest present confirmed; one-pending pacing active' -or
                !($samples | Where-Object { $_.fixed_one_pending_active -eq $true -and $_.independent_flip_interval.samples -gt 0 -and $_.vrr_policy.cap_us -eq 0 })) {
                throw 'Fixed-refresh handoff did not qualify on matched display feedback'
            }
        }
        if ($mode -eq 'ultra' -and ($text -notmatch 'Ultra Low Latency: scheduled Composition active' -or $text -notmatch 'fixed refresh: Windows compositional swapchain')) { throw 'Ultra Low Latency did not use fixed-refresh Composition' }
        if ($mode -eq 'ultra-fallback' -and $text -notmatch 'Ultra Low Latency: unavailable; using normal presentation') { throw 'No Ultra Low Latency fallback message' }
        if (!$timed -and ($samples | Where-Object { $null -ne $_.vrr_policy -or  $null -ne $_.independent_flip_interval -or $null -ne $_.flip_minus_target })) { throw 'DXGI reported unsupported display samples' }
    } finally {
        $p.Dispose()
        Remove-Item -LiteralPath $feed -ErrorAction SilentlyContinue
        if ($vrr) { Remove-Item -LiteralPath $trace -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
