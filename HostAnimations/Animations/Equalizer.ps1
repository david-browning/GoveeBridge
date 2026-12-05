<#
.SYNOPSIS
    A retro single-channel LED level meter with a time-based rise.
.DESCRIPTION
    Starts with every RGB position black, then fills from the bottom until
    Volume percent of the bar is illuminated. The rise is based on elapsed
    time, so late frames can advance multiple positions. The lower,
    middle and upper thirds are green, orange and red, respectively. Holds
    the resulting level until DurationSeconds expires. The show driver owns
    streaming, brightness and ARM/DISARM.
.PARAMETER Volume
    Target level, 0 through 100. Defaults to zero (all positions black).
.PARAMETER FullScaleRiseMs
    Time in milliseconds to fill the entire bar at 100% volume. Lower
    volumes take proportionally less time (rounded to whole positions).
.PARAMETER FrameRefreshMs
    Requested interval between frame starts. Actual cadence depends on
    rendering, IPC, operating-system scheduling, and Host configuration.
.PARAMETER ReverseDirection
    Reverse the mapping of logical positions to the lamp.
.EXAMPLE
    .\Equalizer.ps1 -Volume 50 -SegmentCount 64 -FullScaleRiseMs 300 -DurationSeconds 5 -Preview
.EXAMPLE
    # With the GoveeHost module imported and the lamp already streaming:
    .\Equalizer.ps1 -LampId floor -Volume 75 -FullScaleRiseMs 300 -FrameRefreshMs 5 -DurationSeconds 10
#>
[CmdletBinding()]
param(
    [string]$LampId,
    [ValidateRange(1024, 65535)][int]$Port = 41005,
    [ValidateRange(1, 255)][int]$SegmentCount = 64,
    [ValidateRange(1, 3600)][int]$DurationSeconds = 45,
    [ValidateRange(10, 1000)][int]$FrameRefreshMs = 10,
    [switch]$Preview,
    [ValidateRange(0, 100)][int]$Volume = 75,
    [ValidateRange(1, 60000)][int]$FullScaleRiseMs = 300,
    [switch]$ReverseDirection
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (-not $Preview -and [string]::IsNullOrWhiteSpace($LampId)) {
    throw '-LampId is required unless -Preview is specified.'
}

# Fixed color regions, independent of the requested volume. Round to the
# nearest whole logical position, with midpoint ties rounded upward.
$rounding = [MidpointRounding]::AwayFromZero
$greenEnd = [int][Math]::Round($SegmentCount / 3.0, $rounding)
$orangeEnd = [int][Math]::Round(2.0 * $SegmentCount / 3.0, $rounding)
$targetCount = [int][Math]::Round($SegmentCount * ($Volume / 100.0), $rounding)

# Cache the four colors once; use native Core RGB values when available.
$rgbValues = @(
    @{ R = 0;   G = 0;   B = 0   } # Off (RGB black, not a power command)
    @{ R = 0;   G = 255; B = 0   } # Green
    @{ R = 255; G = 128; B = 0   } # Orange
    @{ R = 255; G = 0;   B = 0   } # Red
)
$palette = [object[]]::new(4)
$rgbType = if (-not $Preview) {
    [Type]::GetType('GoveeBridge.Core.RgbColor, GoveeBridge.Core', $false)
} else { $null }
for ($i = 0; $i -lt $palette.Length; $i++) {
    $rgb = $rgbValues[$i]
    if ($null -ne $rgbType) {
        $palette[$i] = [GoveeBridge.Core.RgbColor]::new([byte]$rgb.R, [byte]$rgb.G, [byte]$rgb.B)
    }
    else {
        $palette[$i] = '#{0:X2}{1:X2}{2:X2}' -f $rgb.R, $rgb.G, $rgb.B
    }
}

# Reuse the full frame; only newly illuminated positions need updating.
$colors = [object[]]::new($SegmentCount)
$glyphs = [char[]]::new($SegmentCount)
for ($i = 0; $i -lt $SegmentCount; $i++) {
    $colors[$i] = $palette[0]
    $glyphs[$i] = '.'
}
$symbols = @('.', 'G', 'O', 'R')
$litCount = 0
$frameIndex = 0
$nextStatusCheck = 2.0
$timer = [System.Diagnostics.Stopwatch]::StartNew()

while ($true) {
    $frameStartedMs = $timer.Elapsed.TotalMilliseconds
    $elapsedMs = if ($Preview) { [double]$frameIndex * $FrameRefreshMs } else { $frameStartedMs }
    $elapsed = $elapsedMs / 1000.0
    if ($elapsed -ge $DurationSeconds) { break }

    # Render the state that should exist at this elapsed time. The first
    # submitted frame is always black; later frames catch up if necessary.
    # Clamp the fraction before converting to an integer to avoid overflow.
    $desiredCount = if ($frameIndex -eq 0) { 0 } else {
        [Math]::Min($targetCount, [int][Math]::Floor(
            $SegmentCount * [Math]::Min(1.0, $elapsedMs / $FullScaleRiseMs)
        ))
    }
    $changed = $false
    while ($litCount -lt $desiredCount) {
        $colorIndex = if ($litCount -lt $greenEnd) { 1 }
            elseif ($litCount -lt $orangeEnd) { 2 }
            else { 3 }
        $position = if ($ReverseDirection) { $SegmentCount - 1 - $litCount } else { $litCount }
        $colors[$position] = $palette[$colorIndex]
        $glyphs[$position] = $symbols[$colorIndex]
        $litCount++
        $changed = $true
    }

    if ($Preview) {
        # Show distinct states only; no network access or real-time sleeps.
        if ($frameIndex -eq 0 -or $changed) {
            Write-Host ('{0,6:F2}s [{1}] {2}/{3} lit (target {4}%)' -f $elapsed, (-join $glyphs), $litCount, $SegmentCount, $Volume)
        }
    }
    else {
        # Continue submitting unchanged frames while holding the target so
        # the Host mailbox does not expire. Host deduplication handles output.
        Send-GoveeHostFrame -LampId $LampId -Port $Port -Colors $colors -ErrorAction Stop
        if ($timer.Elapsed.TotalSeconds -ge $nextStatusCheck) {
            $state = Get-GoveeHostStatus -LampId $LampId -Port $Port -ErrorAction Stop
            if ($state.mode -ne 'PcStreaming' -or -not $state.razerArmed) {
                throw "Host is no longer streaming for '$LampId' (mode: $($state.mode)). Show stopped."
            }
            $nextStatusCheck = $timer.Elapsed.TotalSeconds + 2.0
        }
        $remaining = $FrameRefreshMs - ($timer.Elapsed.TotalMilliseconds - $frameStartedMs)
        if ($remaining -gt 0) {
            Start-Sleep -Milliseconds ([int][Math]::Ceiling($remaining))
        }
    }
    $frameIndex++
}
