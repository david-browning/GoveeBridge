<#
.SYNOPSIS
    Calm, cool-blue Christmas snowfall for a vertical Govee lamp.
.DESCRIPTION
    Index zero is the bottom. Soft icy-white snowflakes drift downward over
    a slowly breathing blue background. The show driver owns ARM/DISARM.
    Uses normalized coordinates and smooth spatial envelopes, not integer
    position jumps. Compatible with Start-GoveeShow.ps1 from version 2.
#>
[CmdletBinding()]
param(
    [string]$LampId,
    [ValidateRange(1024, 65535)][int]$Port = 41005,
    [ValidateRange(1, 255)][int]$SegmentCount = 64,
    [ValidateRange(1, 3600)][int]$DurationSeconds = 45,
    [ValidateRange(10, 1000)][int]$FrameRefreshMs = 50,
    [switch]$Preview
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (-not $Preview -and [string]::IsNullOrWhiteSpace($LampId)) {
    throw '-LampId is required unless -Preview is specified.'
}

# Artistic controls. Width is the radius of a flake as a fraction of the bar.
# Period is the time for one complete descent (including its off-bar travel).
$backgroundLevel = 0.20
$backgroundVariation = 0.065
$backgroundPeriod = 24.0
$flakes = @(
    @{ Period = 12.0; Phase = 0.11; Width = 0.045; Peak = 0.85 }
    @{ Period = 17.0; Phase = 0.52; Width = 0.075; Peak = 0.72 }
    @{ Period = 23.0; Phase = 0.78; Width = 0.050; Peak = 0.94 }
    @{ Period = 31.0; Phase = 0.32; Width = 0.105; Peak = 0.55 }
)

# Palette stops: midnight blue -> winter blue -> ice blue -> snow white.
# RGB intensities are deliberately restrained for ambient lighting.
$stops = @(
    @{ At = 0.00; R = 3;   G = 9;   B = 31 }
    @{ At = 0.35; R = 12;  G = 47;  B = 115 }
    @{ At = 0.70; R = 65;  G = 143; B = 212 }
    @{ At = 1.00; R = 205; G = 232; B = 255 }
)

# Precompute the palette once. When the real Host module is loaded, use its
# native RgbColor objects so the cmdlet can bypass hex parsing each frame.
$palette = [object[]]::new(256)
$rgbType = if (-not $Preview) {
    [Type]::GetType('GoveeBridge.Core.RgbColor, GoveeBridge.Core', $false)
} else { $null }
$stopIndex = 0
for ($i = 0; $i -lt $palette.Length; $i++) {
    $v = $i / 255.0
    while ($stopIndex -lt ($stops.Count - 2) -and $v -gt $stops[$stopIndex + 1].At) {
        $stopIndex++
    }
    $a = $stops[$stopIndex]
    $b = $stops[$stopIndex + 1]
    $u = ($v - $a.At) / ($b.At - $a.At)
    $r = [byte][Math]::Round($a.R + ($b.R - $a.R) * $u)
    $g = [byte][Math]::Round($a.G + ($b.G - $a.G) * $u)
    $blue = [byte][Math]::Round($a.B + ($b.B - $a.B) * $u)
    if ($null -ne $rgbType) {
        $palette[$i] = [GoveeBridge.Core.RgbColor]::new($r, $g, $blue)
    }
    else {
        $palette[$i] = '#{0:X2}{1:X2}{2:X2}' -f $r, $g, $blue
    }
}

$positions = [double[]]::new($SegmentCount)
$levels = [double[]]::new($SegmentCount)
$colors = [object[]]::new($SegmentCount)
$glyphs = [char[]]::new($SegmentCount)
$last = $SegmentCount - 1
for ($i = 0; $i -lt $SegmentCount; $i++) {
    $positions[$i] = if ($last -eq 0) { 0.5 } else { $i / [double]$last }
}

$tau = 2.0 * [Math]::PI
# A shared monotonic time base keeps the pattern continuous when a single-effect
# playlist repeats. Preview starts at time zero for repeatable inspection.
$epoch = [System.Diagnostics.Stopwatch]::GetTimestamp() / [double][System.Diagnostics.Stopwatch]::Frequency
$timer = [System.Diagnostics.Stopwatch]::StartNew()
$frameIndex = 0
$nextStatusCheck = 2.0
while ($true) {
    $frameStartedMs = $timer.Elapsed.TotalMilliseconds
    $elapsed = if ($Preview) { $frameIndex * ($FrameRefreshMs / 1000.0) } else { $frameStartedMs / 1000.0 }
    if ($elapsed -ge $DurationSeconds) { break }
    $t = if ($Preview) { $elapsed } else { $epoch + $elapsed }

    # A broad, slowly traveling blue gradient; always illuminated.
    $backgroundPhase = $tau * (($t % $backgroundPeriod) / $backgroundPeriod)
    for ($i = 0; $i -lt $SegmentCount; $i++) {
        $levels[$i] = $backgroundLevel + $backgroundVariation * [Math]::Cos($tau * $positions[$i] - $backgroundPhase)
    }

    foreach ($flake in $flakes) {
        $phase = (($t / $flake.Period) + $flake.Phase) % 1.0
        $width = [double]$flake.Width
        # Start and finish entirely outside the bar: no visible wrap/reset.
        $center = 1.0 + $width - $phase * (1.0 + 2.0 * $width)
        $first = [Math]::Max(0, [int][Math]::Ceiling(($center - $width) * $last))
        $end = [Math]::Min($last, [int][Math]::Floor(($center + $width) * $last))
        for ($i = $first; $i -le $end; $i++) {
            $distance = [Math]::Abs($positions[$i] - $center) / $width
            if ($distance -ge 1.0) { continue }
            # Raised cosine: zero slope at its center and edges. Continuous
            # fractional-position movement and feathered intensity falloff.
            $weight = 0.5 + 0.5 * [Math]::Cos([Math]::PI * $distance)
            $alpha = $weight * $flake.Peak
            # Blend toward white without clipping when two flakes overlap.
            $levels[$i] += (1.0 - $levels[$i]) * $alpha
        }
    }

    for ($i = 0; $i -lt $SegmentCount; $i++) {
        $index = [int][Math]::Round(255.0 * [Math]::Clamp($levels[$i], 0.0, 1.0))
        $colors[$i] = $palette[$index]
        if ($Preview) {
            $glyphs[$i] = if ($index -ge 205) { '*' } elseif ($index -ge 150) { '+' } elseif ($index -ge 95) { ':' } else { '.' }
        }
    }

    if ($Preview) {
        Write-Host ('{0,6:F2}s [{1}]' -f $elapsed, (-join $glyphs))
    }
    else {
        Send-GoveeHostFrame -LampId $LampId -Port $Port -Colors $colors -ErrorAction Stop
        if ($timer.Elapsed.TotalSeconds -ge $nextStatusCheck) {
            $state = Get-GoveeHostStatus -LampId $LampId -Port $Port -ErrorAction Stop
            if ($state.mode -ne 'PcStreaming' -or -not $state.razerArmed) {
                throw "Host is no longer streaming for '$LampId' (mode: $($state.mode)). Show stopped."
            }
            $nextStatusCheck = $timer.Elapsed.TotalSeconds + 2.0
        }
        # Budget for actual rendering and IPC work rather than sleeping a fixed
        # interval after every frame. No catch-up bursts if a frame runs late.
        $remaining = $FrameRefreshMs - ($timer.Elapsed.TotalMilliseconds - $frameStartedMs)
        if ($remaining -gt 0) {
            Start-Sleep -Milliseconds ([int][Math]::Ceiling($remaining))
        }
    }
    $frameIndex++
}
