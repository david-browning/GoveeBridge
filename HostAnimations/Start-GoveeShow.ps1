<#
.SYNOPSIS
Runs a rotating playlist of animations through GoveeBridge.Host.
.DESCRIPTION
Acquire PC control and arm once, stream through every animation, then release
in finally. No direct lamp traffic. Use pwsh 7.6+ and a matching built Core DLL.
.EXAMPLE
.\Start-GoveeShow.ps1 -LampId floor -Animations Twinkle,GoldenWave
.EXAMPLE
.\Start-GoveeShow.ps1 -LampId floor -SegmentCount 8 -Once -AnimationSeconds 15
.EXAMPLE
.\Start-GoveeShow.ps1 -Animations Twinkle -Once -AnimationSeconds 8 -Preview
#>
[CmdletBinding()]
param(
    [string]$LampId,
    [ValidateRange(1024, 65535)][int]$Port = 41005,
    [ValidateRange(1, 255)][int]$SegmentCount = 64,
    [ValidateRange(1, 3600)][int]$AnimationSeconds = 45,
    [ValidateNotNullOrEmpty()][string[]]$Animations = @('ChristmasChase'),
    [ValidateRange(8, 1000)][int]$FrameRefreshMs = 50,
    [ValidateRange(1, 100)][int]$Brightness,
    [hashtable]$AnimationParameters = @{},
    [string]$ModulePath,
    [switch]$Once,
    [switch]$Preview
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not $Preview -and [string]::IsNullOrWhiteSpace($LampId)) {
    throw '-LampId is required unless -Preview is specified.'
}

# Validate the entire playlist before changing Host state.
$playlist = @(
    foreach ($name in $Animations) {
        if ($name -notmatch '^[A-Za-z][A-Za-z0-9-]*$') {
            throw "Invalid animation name '$name'. Specify a name, not a path."
        }
        $path = Join-Path (Join-Path $PSScriptRoot 'Animations') ($name + '.ps1')
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Animation '$name' was not found at '$path'."
        }
        [pscustomobject]@{ Name = $name; Path = $path }
    }
)

$hostArgs = @{ LampId = $LampId; Port = $Port; ErrorAction = 'Stop' }
$releaseOnExit = $false

if (-not $Preview) {
    if ($ModulePath) {
        Import-Module -Name (Resolve-Path -LiteralPath $ModulePath).Path -ErrorAction Stop
    }
    else {
        $moduleCandidates = @(
            (Join-Path $PSScriptRoot '../src/GoveeBridge.PowerShell.Host/GoveeHost.psd1'),
            (Join-Path $PSScriptRoot '../../src/GoveeBridge.PowerShell.Host/GoveeHost.psd1')
        )
        $foundModule = $moduleCandidates | Where-Object {
            Test-Path -LiteralPath $_ -PathType Leaf
        } | Select-Object -First 1
        if ($foundModule) {
            Import-Module -Name $foundModule -ErrorAction Stop
        }
        else {
            Import-Module -Name GoveeHost -ErrorAction Stop
        }
    }

    $initial = Get-GoveeHostStatus @hostArgs
    if ($initial.mode -eq 'PcStreaming' -or $initial.razerArmed) {
        throw "Lamp '$LampId' is already armed. Stop the previous producer and release or disarm it before starting this show."
    }
}

Write-Host ("Govee Host show: {0} | {1} logical segments | {2}s/animation | {3}ms refresh{4}" -f
    ($Animations -join ', '), $SegmentCount, $AnimationSeconds, $FrameRefreshMs,
    $(if ($Preview) { ' | PREVIEW (no network)' } else { '' }))

try {
    if (-not $Preview) {
        # A timeout can occur after Host has processed resume, so arrange cleanup
        # before sending it. Do not run concurrently with another producer.
        $releaseOnExit = $true
        $resumed = Resume-GoveeHostControl @hostArgs
        if ($resumed.mode -ne 'Pc') {
            throw "Expected Pc mode after resume; got '$($resumed.mode)'."
        }
        if ($PSBoundParameters.ContainsKey('Brightness')) {
            # Optional global brightness, BEFORE arming. No ordinary commands
            # are sent to the lamp by this show during streaming.
            $null = Set-GoveeHostBrightness @hostArgs -BrightnessPercent $Brightness
        }
        $armed = Arm-GoveeHostStreaming @hostArgs
        if ($armed.mode -ne 'PcStreaming' -or -not $armed.razerArmed) {
            throw 'Host did not enter armed PC Streaming mode.'
        }
        Write-Host 'Host armed; streaming frames.'
    }

    do {
        foreach ($item in $playlist) {
            Write-Host ("Playing {0}..." -f $item.Name)
            & $item.Path -LampId $LampId -Port $Port `
                -SegmentCount $SegmentCount `
                -DurationSeconds $AnimationSeconds `
                -FrameRefreshMs $FrameRefreshMs `
                -Preview:$Preview `
                @AnimationParameters
        }
    } while (-not $Once)
}
finally {
    if ($releaseOnExit) {
        try {
            # Release includes best-effort physical DISARM. No need for a
            # separate disarm command on the normal exit path.
            $released = Release-GoveeHostControl @hostArgs
            if ($released.razerArmed) {
                Write-Warning 'Host reports an unresolved DISARM. Retry Disarm-GoveeHostStreaming or Release-GoveeHostControl.'
            }
            elseif ($released.mode -eq 'Manual') {
                Write-Host 'Host returned to Manual; DISARM bookkeeping cleared.'
            }
            else {
                Write-Warning "Unexpected mode after release: $($released.mode)."
            }
        }
        catch {
            Write-Warning "Could not release Host control: $($_.Exception.Message). Release manually if needed."
        }
    }
    Write-Host 'Show stopped.'
}
