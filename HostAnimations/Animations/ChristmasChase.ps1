<#
.SYNOPSIS
A green lightbar with a red segment between white caps traveling upward.
.DESCRIPTION
Three seconds of green followed by a four-second upward pass. Both ends of
the moving segment are clipped at the edges; no wrapping or RGB blending.
Requires an already armed Host; the show driver owns the streaming lifecycle.
#>
[CmdletBinding()]
param(
    [string]$LampId,
    [ValidateRange(1024, 65535)][int]$Port = 41005,
    [ValidateRange(1, 255)][int]$SegmentCount = 64,
    [ValidateRange(1, 3600)][int]$DurationSeconds = 45,
    [ValidateRange(10, 1000)][int]$FrameRefreshMs = 100,
    [switch]$Preview
)

$ErrorActionPreference = 'Stop'
if (-not $Preview -and [string]::IsNullOrWhiteSpace($LampId)) {
    throw '-LampId is required unless -Preview is specified.'
}
if ($SegmentCount -lt 3) {
    throw 'ChristmasChase requires at least 3 logical segments.'
}

# Tuning knobs. At 32 positions: four red positions plus two white caps.
$holdSeconds = 3.0
$travelSeconds = 1.0
$greenColor = '#00B000'
$redColor = '#FF0000'
$capColor = '#FFFFFF'
$redWidth = [Math]::Max(1, [int][Math]::Floor($SegmentCount / 4.0))
$trainWidth = $redWidth + 2
$cycleSeconds = $holdSeconds + $travelSeconds

$timer = [System.Diagnostics.Stopwatch]::StartNew()
$frameIndex = 0
$nextStatusCheck = 2.0
while ($true) {
    if ($Preview) {
        $t = $frameIndex * ($FrameRefreshMs / 1000.0)
        if ($t -ge $DurationSeconds) { break }
    }
    else {
        if ($timer.Elapsed.TotalSeconds -ge $DurationSeconds) { break }
        $t = $timer.Elapsed.TotalSeconds
        $frameStartedMs = $timer.ElapsedMilliseconds
    }

    [string[]]$colors = [string[]]::new($SegmentCount)
    [string[]]$glyphs = [string[]]::new($SegmentCount)
    for ($i = 0; $i -lt $SegmentCount; $i++) {
        $colors[$i] = $greenColor
        $glyphs[$i] = 'G'
    }

    $phase = $t % $cycleSeconds
    if ($phase -ge $holdSeconds) {
        $progress = ($phase - $holdSeconds) / $travelSeconds
        # Index 0 is the bottom of the H6072. Start fully off the bottom,
        # travel upward, then move completely off the top before repeating.
        $tail = -$trainWidth + [int][Math]::Floor($progress * ($SegmentCount + $trainWidth))
        for ($j = 0; $j -lt $trainWidth; $j++) {
            $index = $tail + $j
            if ($index -lt 0 -or $index -ge $SegmentCount) { continue }
            if ($j -eq 0 -or $j -eq ($trainWidth - 1)) {
                $colors[$index] = $capColor
                $glyphs[$index] = 'W'
            }
            else {
                $colors[$index] = $redColor
                $glyphs[$index] = 'R'
            }
        }
    }

    if ($Preview) {
        Write-Host ('{0,6:F2}s [{1}]' -f $t, ($glyphs -join ''))
    }
    else {
        Send-GoveeHostFrame -LampId $LampId -Port $Port -Colors $colors -ErrorAction Stop

        # Cached Host status only; never query the physical lamp during streaming.
        # If control was relinquished, stop rather than claiming it again.
        if ($timer.Elapsed.TotalSeconds -ge $nextStatusCheck) {
            $state = Get-GoveeHostStatus -LampId $LampId -Port $Port -ErrorAction Stop
            if ($state.mode -ne 'PcStreaming' -or -not $state.razerArmed) {
                throw "Host is no longer streaming for '$LampId' (mode: $($state.mode)). Show stopped."
            }
            $nextStatusCheck = $timer.Elapsed.TotalSeconds + 2.0
        }

        # Include frame generation and IPC time in the refresh interval.
        $remaining = $FrameRefreshMs - ($timer.ElapsedMilliseconds - $frameStartedMs)
        if ($remaining -gt 0) {
            Start-Sleep -Milliseconds ([int]$remaining)
        }
    }
    $frameIndex++
}
