<#
.SYNOPSIS
    A traveling sinusoidal light pattern with a stepped frequency sweep.
.DESCRIPTION
    Tests spatial and temporal resolution using a continuous traveling wave.
    By default four bands travel upward, doubling their temporal frequency
    every five seconds. Phase remains continuous across stage boundaries and
    across repeated sweeps. A lookup table avoids per-position trigonometry
    in the render loop. Reports local frame submission rates, not lamp FPS.
    The show driver owns streaming, brightness, and ARM/DISARM.
.PARAMETER BandCount
    Number of complete spatial wavelengths across the lamp.
.PARAMETER FrequenciesHz
    Temporal frequencies, in cycles per second at a fixed LED position.
    A band moves one wavelength per cycle, not one lamp height per cycle.
.PARAMETER StageSeconds
    Duration of each frequency stage.
.PARAMETER FrameRefreshMs
    Requested minimum interval between frame starts. Actual cadence depends
    on PowerShell, IPC, the operating system, and Host configuration.
.PARAMETER ReverseDirection
    Reverse the mapping of logical positions to the lamp.
.EXAMPLE
    .\WaveSweep.ps1 -Preview -DurationSeconds 25 -SegmentCount 64
.EXAMPLE
    # With GoveeHost imported and the lamp already streaming:
    .\WaveSweep.ps1 -LampId floor -SegmentCount 151 -FrameRefreshMs 5 -DurationSeconds 25
#>
[CmdletBinding()]
param(
    [string]$LampId,
    [ValidateRange(1024, 65535)][int]$Port = 41005,
    [ValidateRange(1, 255)][int]$SegmentCount = 64,
    [ValidateRange(1, 3600)][int]$DurationSeconds = 45,
    [ValidateRange(8, 1000)][int]$FrameRefreshMs = 8,
    [switch]$Preview,
    [ValidateRange(1, 64)][int]$BandCount = 4,
    [ValidateNotNullOrEmpty()][ValidateCount(1, 16)][ValidateRange(0.01, 100.0)][double[]]$FrequenciesHz = @(0.5, 1.0, 2.0, 4.0, 8.0),
    [ValidateRange(0.25, 120.0)][double]$StageSeconds = 5.0,
    [switch]$ReverseDirection
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (-not $Preview -and [string]::IsNullOrWhiteSpace($LampId)) {
    throw '-LampId is required unless -Preview is specified.'
}
if ($BandCount * 2 -ge $SegmentCount) {
    Write-Warning 'Spatial sampling is at or below Nyquist. Expect aliasing rather than a faithful traveling wave.'
}

# Artistic controls: dark blue troughs and icy-blue crests.
$lowRgb = @(3, 9, 30)
$highRgb = @(175, 220, 255)

# Precompute one wavelength. A power-of-two length permits cheap wrapping
# with a bit mask. Palette entries are cached native RGB values when possible.
$lutSize = 1024
$lutMask = $lutSize - 1
$palette = [object[]]::new($lutSize)
$previewPalette = [char[]]::new($lutSize)
$symbols = '.:-=+*#@'
$rgbType = if (-not $Preview) {
    [Type]::GetType('GoveeBridge.Core.RgbColor, GoveeBridge.Core', $false)
} else { $null }
for ($i = 0; $i -lt $lutSize; $i++) {
    $a = 0.5 + 0.5 * [Math]::Cos(2.0 * [Math]::PI * $i / $lutSize)
    $r = [byte][Math]::Round($lowRgb[0] + ($highRgb[0] - $lowRgb[0]) * $a)
    $g = [byte][Math]::Round($lowRgb[1] + ($highRgb[1] - $lowRgb[1]) * $a)
    $b = [byte][Math]::Round($lowRgb[2] + ($highRgb[2] - $lowRgb[2]) * $a)
    if ($null -ne $rgbType) {
        $palette[$i] = [GoveeBridge.Core.RgbColor]::new($r, $g, $b)
    } else {
        $palette[$i] = '#{0:X2}{1:X2}{2:X2}' -f $r, $g, $b
    }
    $previewPalette[$i] = $symbols[[int][Math]::Round($a * ($symbols.Length - 1))]
}

# Sample at cell centers. Bake direction into the offsets, rather than
# branching on it for every position in every frame.
$offsets = [int[]]::new($SegmentCount)
for ($i = 0; $i -lt $SegmentCount; $i++) {
    $position = if ($ReverseDirection) { $SegmentCount - 1 - $i } else { $i }
    $offsets[$i] = ([int][Math]::Round($lutSize * $BandCount * ($position + 0.5) / $SegmentCount)) -band $lutMask
}

# Integral of the piecewise-constant frequency: precompute cumulative
# phase (in cycles) at the start of each stage, including the whole sweep.
$phaseOffsets = [double[]]::new($FrequenciesHz.Length)
$cyclesPerSweep = 0.0
for ($i = 0; $i -lt $FrequenciesHz.Length; $i++) {
    $phaseOffsets[$i] = $cyclesPerSweep
    $cyclesPerSweep += $FrequenciesHz[$i] * $StageSeconds
}

$colors = [object[]]::new($SegmentCount)
$glyphs = [char[]]::new($SegmentCount)
$frameIndex = 0L
$nextStatusCheck = 2.0
$nextPreview = 0.0
$previousStage = -1L
$stageStartedMs = 0.0
$stageFrames = 0L
$lastFrameStartedMs = 0.0
$maxGapMs = 0.0
$totalFrames = 0L

function Write-StageResult {
    param([long]$Frames, [double]$ElapsedMs, [double]$MaxGapMs)
    if ($ElapsedMs -gt 0.0) {
        Write-Host ('  Submitted {0} frames | {1:F1} FPS | max within-stage start gap {2:F1} ms' -f $Frames, (1000.0 * $Frames / $ElapsedMs), $MaxGapMs)
    }
}

$timer = [System.Diagnostics.Stopwatch]::StartNew()
while ($true) {
    $frameStartedMs = $timer.Elapsed.TotalMilliseconds
    $elapsed = if ($Preview) { $frameIndex * ($FrameRefreshMs / 1000.0) } else { $frameStartedMs / 1000.0 }
    if ($elapsed -ge $DurationSeconds) { break }

    # Absolute stage number (not just index within a sweep) also handles
    # late frames that skip a stage and repeated sweeps without phase jumps.
    $stageOrdinal = [long][Math]::Floor($elapsed / $StageSeconds)
    $stage = [int]($stageOrdinal % $FrequenciesHz.Length)
    $sweep = [long][Math]::Floor($stageOrdinal / [double]$FrequenciesHz.Length)
    $stageTime = $elapsed - $stageOrdinal * $StageSeconds
    $frequency = $FrequenciesHz[$stage]
    $phase = ($sweep * $cyclesPerSweep + $phaseOffsets[$stage] + $stageTime * $frequency) % 1.0
    $phaseIndex = [int][Math]::Floor($phase * $lutSize)

    $stageChanged = $stageOrdinal -ne $previousStage
    if ($stageChanged) {
        if (-not $Preview -and $previousStage -ge 0) {
            Write-StageResult -Frames $stageFrames -ElapsedMs ($frameStartedMs - $stageStartedMs) -MaxGapMs $maxGapMs
        }
        Write-Host ('Sweep {0} | stage {1}/{2} | {3:G} Hz | {4:G} lamp heights/s | {5} bands' -f ($sweep + 1), ($stage + 1), $FrequenciesHz.Length, $frequency, ($frequency / $BandCount), $BandCount)
        $previousStage = $stageOrdinal
        $stageStartedMs = $frameStartedMs
        $stageFrames = 0L
        $maxGapMs = 0.0
    } elseif (-not $Preview) {
        $maxGapMs = [Math]::Max($maxGapMs, $frameStartedMs - $lastFrameStartedMs)
    }
    $lastFrameStartedMs = $frameStartedMs

    if ($Preview) {
        # Offline preview is sampled to avoid thousands of console lines.
        # It is not a timing benchmark and can alias at high frequencies.
        if ($stageChanged -or $elapsed -ge $nextPreview) {
            for ($i = 0; $i -lt $SegmentCount; $i++) {
                $glyphs[$i] = $previewPalette[($offsets[$i] - $phaseIndex) -band $lutMask]
            }
            Write-Host ('{0,7:F3}s [{1}]' -f $elapsed, (-join $glyphs))
            $nextPreview = $elapsed + 0.1
        }
    } else {
        # cos(2*pi*(BandCount*x - phase)) travels in the positive x direction.
        # No per-cell trig, RGB construction, or frame-array allocation here.
        for ($i = 0; $i -lt $SegmentCount; $i++) {
            $colors[$i] = $palette[($offsets[$i] - $phaseIndex) -band $lutMask]
        }
        Send-GoveeHostFrame -LampId $LampId -Port $Port -Colors $colors -ErrorAction Stop
        $stageFrames++
        $totalFrames++

        if ($timer.Elapsed.TotalSeconds -ge $nextStatusCheck) {
            $state = Get-GoveeHostStatus -LampId $LampId -Port $Port -ErrorAction Stop
            if ($state.mode -ne 'PcStreaming' -or -not $state.razerArmed) {
                throw "Host is no longer streaming for '$LampId' (mode: $($state.mode)). Show stopped."
            }
            $nextStatusCheck = $timer.Elapsed.TotalSeconds + 2.0
        }
        # Do not send obsolete frames in a catch-up burst. The next frame
        # always represents the actual elapsed time.
        $remaining = $FrameRefreshMs - ($timer.Elapsed.TotalMilliseconds - $frameStartedMs)
        if ($remaining -gt 0.0) {
            Start-Sleep -Milliseconds ([int][Math]::Ceiling($remaining))
        }
    }
    $frameIndex++
}
if (-not $Preview) {
    Write-StageResult -Frames $stageFrames -ElapsedMs ($frameStartedMs - $stageStartedMs) -MaxGapMs $maxGapMs
    Write-Host ('Total: {0} locally submitted frames in {1:F3}s ({2:F1} FPS). Host and lamp rates may differ.' -f $totalFrames, ($frameStartedMs / 1000.0), (1000.0 * $totalFrames / $frameStartedMs))
}
