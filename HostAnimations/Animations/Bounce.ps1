<#
.SYNOPSIS
    A red segment bounces under gravity against a solid blue background.
.DESCRIPTION
    Index zero is the bottom of the lamp. Motion is analytic (constant
    gravity and a coefficient of restitution), independent of frame rate.
    The show driver owns streaming, brightness, and ARM/DISARM.
    The default cycle is 15 seconds, aligning with a 45-second playlist slot.
#>
[CmdletBinding()]
param(
    [string]$LampId,
    [ValidateRange(1024, 65535)][int]$Port = 41005,
    [ValidateRange(1, 255)][int]$SegmentCount = 64,
    [ValidateRange(1, 3600)][int]$DurationSeconds = 45,
    [ValidateRange(10, 1000)][int]$FrameRefreshMs = 25,
    [switch]$Preview
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (-not $Preview -and [string]::IsNullOrWhiteSpace($LampId)) {
    throw '-LampId is required unless -Preview is specified.'
}

# Artistic/physical controls. All distances are fractions of lamp height.
$segmentWidth = 0.12
$firstPeak = 0.93 # Height of the TOP of the red segment at its first apex.
$restitution = 0.85 # Fraction of vertical speed retained after each impact.
$bounceCount = 5 # rebounds after the initial launch (five flights).
$motionSeconds = 4.5 # Total time spent in all five ballistic flights.
$initialBlueSeconds = 0.5
$restSeconds = 10.0
$blueRgb = @(0, 0, 176)
$redRgb = @(255, 0, 0)
$reverseDirection = $false # Set true if the device maps index zero to the top.

if ($segmentWidth -le 0.0 -or $segmentWidth -ge 1.0 -or
    $firstPeak -le $segmentWidth -or $firstPeak -gt 1.0 -or
    $restitution -le 0.0 -or $restitution -ge 1.0 -or
    $bounceCount -lt 0 -or $motionSeconds -le 0.0 -or
    $initialBlueSeconds -lt 0.0 -or $restSeconds -lt 0.0) {
    throw 'Invalid bounce geometry or timing parameters.'
}

# Precompute the ballistic arcs. Flight durations form a geometric series:
# T, e*T, e^2*T, ... . Solve for T from the desired total motion duration.
$flightCount = $bounceCount + 1
$flightWeights = 0.0
for ($i = 0; $i -lt $flightCount; $i++) {
    $flightWeights += [Math]::Pow($restitution, $i)
}
$firstFlight = $motionSeconds / $flightWeights
$firstHeight = $firstPeak - $segmentWidth # Height of the LOWER edge at apex.
$gravity = 8.0 * $firstHeight / ($firstFlight * $firstFlight)
$flightEnds = [double[]]::new($flightCount)
$flightDurations = [double[]]::new($flightCount)
$endTime = 0.0
for ($i = 0; $i -lt $flightCount; $i++) {
    $flightDurations[$i] = $firstFlight * [Math]::Pow($restitution, $i)
    $endTime += $flightDurations[$i]
    $flightEnds[$i] = $endTime
}
$cycleSeconds = $initialBlueSeconds + $motionSeconds + $restSeconds

# Cache native Core RGB values (or hex strings in offline preview). Fractional
# cell coverage blends only the two moving edges; interior cells stay pure red.
$palette = [object[]]::new(256)
$rgbType = if (-not $Preview) {
    [Type]::GetType('GoveeBridge.Core.RgbColor, GoveeBridge.Core', $false)
} else { $null }
for ($i = 0; $i -lt $palette.Length; $i++) {
    $a = $i / 255.0
    $r = [byte][Math]::Round($blueRgb[0] + ($redRgb[0] - $blueRgb[0]) * $a)
    $g = [byte][Math]::Round($blueRgb[1] + ($redRgb[1] - $blueRgb[1]) * $a)
    $b = [byte][Math]::Round($blueRgb[2] + ($redRgb[2] - $blueRgb[2]) * $a)
    if ($null -ne $rgbType) {
        $palette[$i] = [GoveeBridge.Core.RgbColor]::new($r, $g, $b)
    }
    else {
        $palette[$i] = '#{0:X2}{1:X2}{2:X2}' -f $r, $g, $b
    }
}

$background = [object[]]::new($SegmentCount)
$colors = [object[]]::new($SegmentCount)
for ($i = 0; $i -lt $SegmentCount; $i++) { $background[$i] = $palette[0] }
$glyphs = [char[]]::new($SegmentCount)
$widthInCells = $segmentWidth * $SegmentCount
$timer = [System.Diagnostics.Stopwatch]::StartNew()
$frameIndex = 0
$nextStatusCheck = 2.0

while ($true) {
    $frameStartedMs = $timer.Elapsed.TotalMilliseconds
    $elapsed = if ($Preview) { $frameIndex * ($FrameRefreshMs / 1000.0) } else { $frameStartedMs / 1000.0 }
    if ($elapsed -ge $DurationSeconds) { break }

    $phase = $elapsed % $cycleSeconds
    $flightTime = $phase - $initialBlueSeconds
    $active = $flightTime -ge 0.0 -and $flightTime -lt $motionSeconds
    [Array]::Copy($background, $colors, $SegmentCount)
    if ($Preview) {
        for ($i = 0; $i -lt $SegmentCount; $i++) { $glyphs[$i] = '.' }
    }

    if ($active) {
        # Locate the current flight directly, even if a frame was skipped.
        $flight = 0
        while ($flight -lt ($flightCount - 1) -and $flightTime -ge $flightEnds[$flight]) {
            $flight++
        }
        $flightStart = if ($flight -eq 0) { 0.0 } else { $flightEnds[$flight - 1] }
        $duration = $flightDurations[$flight]
        $t = [Math]::Clamp($flightTime - $flightStart, 0.0, $duration)

        # y = v*t - g*t^2/2, with v = g*T/2 for a flight of duration T.
        # Equivalent factored form: zero at launch and landing, nonnegative.
        $height = 0.5 * $gravity * $t * ($duration - $t)
        $lower = [Math]::Clamp($height, 0.0, 1.0 - $segmentWidth) * $SegmentCount
        $upper = [Math]::Min([double]$SegmentCount, $lower + $widthInCells)
        $first = [Math]::Max(0, [int][Math]::Floor($lower))
        $last = [Math]::Min($SegmentCount - 1, [int][Math]::Ceiling($upper) - 1)
        for ($i = $first; $i -le $last; $i++) {
            # Integrate overlap of the red interval with LED cell [i, i+1].
            $coverage = [Math]::Clamp([Math]::Min($upper, $i + 1.0) - [Math]::Max($lower, [double]$i), 0.0, 1.0)
            $index = [int][Math]::Round(255.0 * $coverage)
            $target = if ($reverseDirection) { $SegmentCount - 1 - $i } else { $i }
            $colors[$target] = $palette[$index]
            if ($Preview) {
                $glyphs[$target] = if ($index -ge 230) { 'R' } elseif ($index -gt 0) { '+' } else { '.' }
            }
        }
    }

    if ($Preview) {
        $label = if ($active) { 'flight {0}/{1}' -f ($flight + 1), $flightCount } else { 'blue hold' }
        Write-Host ('{0,6:F2}s [{1}] {2}' -f $elapsed, (-join $glyphs), $label)
    }
    else {
        # Keep submitting even during the ten-second blue hold; otherwise the
        # Host's frame-staleness policy can release ownership before the bounce.
        Send-GoveeHostFrame -LampId $LampId -Port $Port -Colors $colors -ErrorAction Stop
        if ($timer.Elapsed.TotalSeconds -ge $nextStatusCheck) {
            $state = Get-GoveeHostStatus -LampId $LampId -Port $Port -ErrorAction Stop
            if ($state.mode -ne 'PcStreaming' -or -not $state.razerArmed) {
                throw "Host is no longer streaming for '$LampId' (mode: $($state.mode)). Show stopped."
            }
            $nextStatusCheck = $timer.Elapsed.TotalSeconds + 2.0
        }
        # Include rendering and IPC time in the frame budget. Never catch up
        # by sending a burst of obsolete frames.
        $remaining = $FrameRefreshMs - ($timer.Elapsed.TotalMilliseconds - $frameStartedMs)
        if ($remaining -gt 0) {
            Start-Sleep -Milliseconds ([int][Math]::Ceiling($remaining))
        }
    }
    $frameIndex++
}
