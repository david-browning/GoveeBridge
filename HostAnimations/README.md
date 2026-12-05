# GoveeBridge Host Animations

PowerShell lighting effects for Govee lamps controlled by `GoveeBridge.Host`. The collection includes ambient lighting, holiday effects, and animations for experimenting with spatial resolution, frame pacing, and motion smoothness.

The scripts use the public [GoveeHost PowerShell module](../src/GoveeBridge.PowerShell.Host/). They generate ordered RGB frames and submit them to the Host over loopback UDP. The Host owns lamp communication, real-time streaming, rate limiting, and control arbitration.

## Directory structure

    HostAnimations/
    ├── Start-GoveeShow.ps1
    ├── Animations/
    │   ├── Bounce.ps1
    │   ├── ChristmasChase.ps1
    │   ├── Equalizer.ps1
    │   ├── WaveSweep.ps1
    │   └── WinterSnowfall.ps1
    └── README.md

The driver can locate the Host module when `HostAnimations` is in the repository root or one directory deeper (for example, `scripts/HostAnimations`). Alternatively, supply the module path explicitly or install the module on the PowerShell module path.

## Requirements

* PowerShell 7.6 or later, running on .NET 10 (`pwsh`, not Windows PowerShell).
* A compatible build of `GoveeBridge.Core.dll` and the GoveeHost module.
* A running Host configured for a real lamp (`Bridge.Diagnostic = false`).
* A lamp with LAN Control enabled and support for real-time segmented RGB frames.
* No competing frame producers or direct-LAN lighting tools controlling the same lamp.

Use matching builds of Core and Host. The module searches the usual Core build locations; `GOVEEBRIDGE_CORE_DLL` can be set before importing the module to specify an alternative assembly. Restart PowerShell after rebuilding an assembly that is already loaded.

Offline preview does not require a running Host, a configured lamp, or the Core assembly.

## Quick start

Start the configured Host, turn on the lamp, and open PowerShell in the repository root. Replace `floor` with the configured lamp ID, not its IP address.
    cd .\HostAnimations

    # Start conservatively with eight logical positions.
    .\Start-GoveeShow.ps1 -LampId floor -SegmentCount 8

    # Run the default effect with the driver's default 64 positions.
    .\Start-GoveeShow.ps1 -LampId floor

    # Cool ambient lighting for five minutes, then release control.
    .\Start-GoveeShow.ps1 -LampId floor -Animations WinterSnowfall `
        -SegmentCount 151 -Brightness 40 -AnimationSeconds 300 -Once

    # Cycle through all five effects, 45 seconds per effect.
    .\Start-GoveeShow.ps1 -LampId floor `
        -Animations Bounce,ChristmasChase,Equalizer,WaveSweep,WinterSnowfall `
        -SegmentCount 64

**Frame length matters:** the checked-in Host configuration accepts at most eight logical positions and contains no real lamp definitions. The driver defaults to 64 positions. Configure the Host and the selected lamp before using the default or high-resolution examples. See [Host configuration](#host-configuration).

The playlist repeats until interrupted unless `-Once` is supplied. Press **Ctrl+C** to stop a repeating show. The driver attempts to release control and disarm the lamp on exit.

### Offline preview

    .\Start-GoveeShow.ps1 -Animations ChristmasChase `
        -SegmentCount 32 -AnimationSeconds 8 -Once -Preview
    
    .\Start-GoveeShow.ps1 -Animations WaveSweep `
        -SegmentCount 64 -AnimationSeconds 25 -Once -Preview

Preview uses simulated elapsed time, not real-time sleeps. Characters represent logical positions, generally from bottom to top (left to right). Depending on the effect, they represent colors, coverage, or brightness. Equalizer prints distinct states, and WaveSweep samples its console output approximately every 100 ms and at stage transitions. Preview is useful for inspecting geometry and sequencing, not for measuring performance or reproducing the lamp's appearance.

## Animation collection

| Animation        | Description                                                                           | Typical use                                         |
| ---------------- | ------------------------------------------------------------------------------------- | --------------------------------------------------- |
| `Bounce`         | A red segment follows progressively smaller ballistic arcs against a blue background. | Acceleration, edge blending, and motion smoothness. |
| `ChristmasChase` | A red block with white end caps travels upward through a green background.            | Holiday lighting and discrete-position motion.      |
| `Equalizer`      | A green, orange, and red level meter rises from black to a specified percentage.      | Fast transitions and segmented level indicators.    |
| `WaveSweep`      | Icy-blue sinusoidal bands travel upward at increasing temporal frequencies.           | Spatial and temporal sampling experiments.          |
| `WinterSnowfall` | Soft icy-white highlights descend across a slowly evolving blue background.           | Slow, cool ambient lighting.                        |

### Bounce

The red segment occupies 12% of the lamp height. Its first apex places the top of the segment at 93% of the lamp height. Motion follows constant-gravity ballistic arcs with a coefficient of restitution of 0.85, retaining 85% of vertical speed at each rebound.

The default 15-second cycle consists of:

* 0.5 seconds of solid blue.
* 4.5 seconds of motion, comprising the initial flight and five rebounds (six flights total).
* 10 seconds of solid blue.

A 45-second invocation contains three nominal cycles. Fractional cell coverage blends the moving segment's edges with the background, reducing visible stepping without blurring its entire interior.

Edit `$segmentWidth`, `$firstPeak`, `$restitution`, `$bounceCount`, `$motionSeconds`, `$initialBlueSeconds`, and `$restSeconds` in `Bounce.ps1` to change its geometry and timing. Set `$reverseDirection` to `$true` in the script to reverse the mapping of logical positions.
    .\Start-GoveeShow.ps1 -LampId floor -Animations Bounce `
        -SegmentCount 151 -FrameRefreshMs 10

### ChristmasChase

The lamp holds solid green for three seconds, followed by a one-second upward pass. The moving train contains a red core of `floor(SegmentCount / 4)` positions (at least one), with one white position at each end. It enters and exits the lamp rather than wrapping around visibly.

At 32 positions the red core is eight positions wide, plus two white caps. At 151 positions it is 37 positions wide, plus two white caps. At least three logical positions are required.

The default cycle is four seconds. Edit `$holdSeconds`, `$travelSeconds`, `$redWidth`, and the color constants to adjust the effect. Motion uses integer positions and discrete colors; the diffuser may still blend adjacent colors optically.
    .\Start-GoveeShow.ps1 -LampId floor -Animations ChristmasChase `
        -SegmentCount 151 -FrameRefreshMs 10

### Equalizer

A single-channel retro LED level meter. The first submitted frame is black, then the illuminated portion rises from the bottom to a fixed target. The lower, middle, and upper thirds of the full bar are green, orange, and red respectively. The target is held until the invocation ends. This is a synthetic level indicator, not an audio-reactive equalizer.

| Effect parameter   | Default | Accepted values               |
| ------------------ | ------- | ----------------------------- |
| `Volume`           | `75`    | Integer percentage, 0–100     |
| `FullScaleRiseMs`  | `300`   | Integer milliseconds, 1–60000 |
| `ReverseDirection` | Off     | Switch                        |

The target count is rounded to the nearest whole position, with midpoint ties rounded upward. `FullScaleRiseMs` specifies the time to fill the entire bar, not the time to reach the requested volume. A 50% target with a 300 ms full-scale rise therefore takes approximately 150 ms, subject to position rounding and frame sampling. If the invocation ends before the target is reached, the rise is truncated.

Set `Volume = 0` explicitly for an all-black bar. Black is an RGB frame, not a power-off command. The Host may coalesce the initial black frame with a later frame, so its display on the physical lamp is not guaranteed.
    .\Start-GoveeShow.ps1 -LampId floor -Animations Equalizer `
        -SegmentCount 151 -FrameRefreshMs 10 -AnimationSeconds 5 `
        -AnimationParameters @{ Volume = 50; FullScaleRiseMs = 300 } -Once

### WaveSweep

A continuous traveling sinusoid with a dark-blue trough and icy-blue crest. The script precomputes a 1024-entry wavelength lookup table and per-position offsets, avoiding trigonometry and RGB construction in the per-frame rendering loop.

| Effect parameter   | Default                      | Accepted values                             |
| ------------------ | ---------------------------- | ------------------------------------------- |
| `BandCount`        | `4`                          | Integer wavelengths across the lamp, 1–64   |
| `FrequenciesHz`    | `@(0.5, 1.0, 2.0, 4.0, 8.0)` | Array of 1–16 frequencies, each 0.01–100 Hz |
| `StageSeconds`     | `5.0`                        | Seconds per stage, 0.25–120                 |
| `ReverseDirection` | Off                          | Switch                                      |

Frequency is measured in cycles per second at a fixed position, not in full lamp traversals per second. With `BandCount = 4`, a crest travels one quarter of the lamp height per cycle.

| Default stage | Frequency | Lamp heights/s | Time range |
| ------------- | --------- | -------------- | ---------- |
| 1             | 0.5 Hz    | 0.125          | 0–5 s      |
| 2             | 1 Hz      | 0.25           | 5–10 s     |
| 3             | 2 Hz      | 0.5            | 10–15 s    |
| 4             | 4 Hz      | 1              | 15–20 s    |
| 5             | 8 Hz      | 2              | 20–25 s    |

A complete default sweep takes 25 seconds. The frequency sequence repeats if the invocation is longer, with continuous phase across stages and sweep boundaries within that invocation. The phase restarts on a new invocation. Use `-AnimationSeconds 25` to run exactly one nominal sweep.
    .\Start-GoveeShow.ps1 -LampId floor -Animations WaveSweep `
        -SegmentCount 151 -FrameRefreshMs 5 -AnimationSeconds 25 -Once

    # Customize the spatial and temporal frequencies.
    .\Start-GoveeShow.ps1 -LampId floor -Animations WaveSweep `
        -SegmentCount 151 -FrameRefreshMs 10 -AnimationSeconds 20 `
        -AnimationParameters @{
            BandCount = 3
            FrequenciesHz = @(0.5, 1.0, 2.0, 4.0)
            StageSeconds = 5.0
            ReverseDirection = $true
        } -Once

WaveSweep reports locally submitted frames, average submission FPS, and maximum frame-start gaps within each stage. These statistics do not measure Host transmission FPS or displayed lamp FPS. Console output and periodic status checks are part of the measured client workload.

Spatial sampling requires more than two logical positions per wavelength to avoid aliasing. The script warns when `SegmentCount <= 2 * BandCount`. For four bands, eight positions are at the Nyquist limit; 64 or 151 positions are better starting points when the device supports them.

Temporal sampling has the same limitation: an 8 Hz wave requires more than 16 distinct displayed frames per second to avoid temporal aliasing, and substantially more for smooth motion. A 100 Hz input is accepted for experiments but is beyond the Nyquist limit even at the Host's theoretical 125 FPS transmission ceiling.

### WinterSnowfall

A slowly traveling blue background with four descending highlights. Each highlight uses a raised-cosine spatial envelope and fractional positioning, producing soft edges and smooth motion. The palette transitions from midnight blue through ice blue to cool white.

The background has a 24-second period. The four highlights have descent periods of 12, 17, 23, and 31 seconds, including travel outside the visible bar. Their independent phases and widths prevent an obvious synchronized reset.

Edit `$backgroundLevel`, `$backgroundVariation`, `$backgroundPeriod`, `$flakes`, and `$stops` to adjust the effect. Each flake defines a period, phase, width (radius as a fraction of lamp height), and peak intensity. Increasing the periods slows the motion.

Live output uses a shared monotonic time base, so repeated invocations approximately preserve the effect's phase. Offline preview starts at time zero for repeatable inspection.
    .\Start-GoveeShow.ps1 -LampId floor -Animations WinterSnowfall `
        -SegmentCount 151 -FrameRefreshMs 50 -Brightness 35

## Driver parameters

| Parameter              | Default                  | Description                                                                                                                    |
| ---------------------- | ------------------------ | ------------------------------------------------------------------------------------------------------------------------------ |
| `-LampId`              | Required for live output | Configured lamp ID.                                                                                                            |
| `-Animations`          | `ChristmasChase`         | Ordered array of script names without `.ps1`.                                                                                  |
| `-SegmentCount`        | `64`                     | Logical RGB positions per frame, 1–255, subject to effect, Host, and device limits.                                            |
| `-AnimationSeconds`    | `45`                     | Duration of each playlist entry, 1–3600 seconds.                                                                               |
| `-FrameRefreshMs`      | `20`                     | Requested interval between client frame starts, 5–1000 ms at the driver level. Individual effects may impose a higher minimum. |
| `-Brightness`          | Unspecified              | Optional global brightness, 1–100, set once before arming.                                                                     |
| `-Port`                | `41005`                  | Host IPv4 loopback UDP IPC port, 1024–65535.                                                                                   |
| `-AnimationParameters` | `@{}`                    | Hashtable of additional parameters forwarded to every selected effect.                                                         |
| `-ModulePath`          | Automatic                | Explicit path to the GoveeHost module manifest.                                                                                |
| `-Once`                | Off                      | Play each selected effect once, then release control.                                                                          |
| `-Preview`             | Off                      | Generate an offline textual preview.                                                                                           |

`AnimationSeconds` controls how long an effect runs, not its internal motion speed. The driver passes this value to the effect as `DurationSeconds`.

`AnimationParameters` is shared by the entire playlist. Use it with a single effect, or only with parameters supported by every selected effect. For example, `Volume` is specific to Equalizer, whereas `ReverseDirection` is accepted by Equalizer and WaveSweep. Do not duplicate the driver's common parameters in the hashtable. The driver validates script names and existence before acquiring control, but effect-specific parameter binding occurs when each script is invoked.

### Standalone effect defaults

All five effects default to 64 positions and 45 seconds when invoked directly. The driver always supplies its own segment count, duration, and refresh interval, overriding these standalone defaults.

| Effect         | Standalone refresh | Accepted refresh interval |
| -------------- | ------------------ | ------------------------- |
| Bounce         | 25 ms              | 10–1000 ms                |
| ChristmasChase | 100 ms             | 10–1000 ms                |
| Equalizer      | 10 ms              | 10–1000 ms                |
| WaveSweep      | 5 ms               | 1–1000 ms                 |
| WinterSnowfall | 50 ms              | 10–1000 ms                |

**Current validation limitation:** the driver accepts 5–9 ms, but only WaveSweep accepts those values among the supplied effects. Use 10 ms or higher for mixed playlists. WaveSweep can be invoked directly with a 1–4 ms interval for client-side experiments, but those values cannot be passed through the driver.

Direct live invocation requires an imported Host module and an already armed lamp. Individual effects do not acquire or release control. The driver is recommended for ordinary use. Direct offline invocation is also supported:
    .\Animations\Equalizer.ps1 -Volume 50 -SegmentCount 64 `
        -FullScaleRiseMs 300 -DurationSeconds 5 -Preview

## Host configuration

The Host applies two independent frame-length limits:

1. `Bridge.LogicalLedCount` limits the number of colors accepted by the IPC frame parser.
2. `Bridge.Lamps[].Capabilities.RealtimeZoneCount`, when non-null, limits the frame length accepted for that lamp by the runtime.

`SegmentCount` must not exceed either applicable limit or the protocol maximum of 255. A null per-lamp zone count removes that particular runtime restriction; it does not remove the parser or protocol limit. The lamp must also have `SupportsRealtime` enabled.

### Example for the tested H6072 floor lamp

Merge the following settings into the existing Host configuration. Substitute the actual lamp IP address and preserve other lamp definitions and capabilities. The example uses the checked-in Host timing values.
    {
      "Bridge": {
        "Diagnostic": false,
        "LogicalLedCount": 255,
        "Lamps": [
          {
            "Id": "floor",
            "Ip": "YOUR_LAMP_IP",
            "Capabilities": {
              "SupportsPower": true,
              "SupportsBrightness": true,
              "SupportsRgb": true,
              "SupportsColorTemperature": true,
              "SupportsRealtime": true,
              "RealtimeZoneCount": 151
            }
          }
        ]
      },
      "Host": {
        "FramePumpIntervalMs": 10,
        "RealtimeMinimumFrameIntervalMs": 10
      }
    }

The Host loads `appsettings.json` and optional `appsettings.local.json` relative to the running executable (`AppContext.BaseDirectory`). Restart the Host after editing its effective configuration; these files are not hot-reloaded. When overriding an existing lamp array, account for .NET configuration's index-based array merging rather than assuming entries are merged by lamp ID.

### Device-specific observations

During development, eight-position frames worked, while nine- and sixteen-position frames failed with the Host configured for eight. Increasing the configured limits allowed 32-position animations. With the global logical count set to 255, the tested H6072 floor lamp operated with up to 151 logical positions; larger frames did not produce the intended animation.

**151 is an observed working limit for that device and test setup, not a universal Govee limit or a verified physical LED count.** A device may resample logical positions, and its diffuser can blend neighboring colors. Start with a small frame on unfamiliar hardware and increase the count while verifying the output.

Index zero maps to the bottom of the tested floor lamp. Other models may use a different orientation.

## Frame pacing and performance

Three independent settings determine how quickly frames can move through the pipeline:

| Setting                               | Code/driver default | Checked-in Host configuration | Accepted range     |
| ------------------------------------- | ------------------- | ----------------------------- | ------------------ |
| `-FrameRefreshMs`                     | 20 ms               | Not applicable                | 5–1000 ms (driver) |
| `Host.FramePumpIntervalMs`            | 50 ms               | 10 ms                         | 5–1000 ms          |
| `Host.RealtimeMinimumFrameIntervalMs` | 100 ms              | 10 ms                         | 8–5000 ms          |

The Host's code defaults are fallback values in `BridgeHostDefaults`. The checked-in `appsettings.json` overrides the two scheduling intervals. Local configuration may override them again.

* **Client refresh:** how frequently the PowerShell renderer attempts to submit a complete frame. Rendering, serialization, IPC, and sleep scheduling can increase the actual interval.
* **Frame pump:** how frequently the Host checks the latest-frame mailbox. A pump iteration does not necessarily transmit a frame.
* **Realtime minimum interval:** a per-lamp transmission rate limit. The Host suppresses unchanged frames between keepalives and may discard intermediate frames when newer ones arrive.

For continuously changing output, an optimistic throughput ceiling is the minimum of the client submission rate, pump check rate, and transmission rate limit. The real throughput can be lower. In particular, the Host records the last send time after completion; a pump tick may occur before the next send becomes eligible. For example, a 5 ms pump and an 8 ms minimum interval nominally allow a send every second pump tick (about 100 FPS), rather than reliably reaching the 125 FPS limiter ceiling.

### Suggested configurations

The following are illustrative starting points, not measured device frame rates. The client column applies to the show driver and all supplied effects unless noted.

| Profile                                                                 | Pump  | Realtime minimum | Client refresh | Nominal client rate | Limiter ceiling |
| ----------------------------------------------------------------------- | ----- | ---------------- | -------------- | ------------------- | --------------- |
| Conservative                                                            | 20 ms | 100 ms           | 100 ms         | 10 FPS              | 10 FPS          |
| Ambient                                                                 | 10 ms | 50 ms            | 50 ms          | 20 FPS              | 20 FPS          |
| Driver and checked-in Host defaults                                     | 10 ms | 10 ms            | 20 ms          | 50 FPS              | 100 FPS         |
| Higher-rate experiment                                                  | 5 ms  | 10 ms            | 10 ms          | 100 FPS             | 100 FPS         |
| Fastest permitted Host limiter (WaveSweep only at this client interval) | 5 ms  | 8 ms             | 5 ms           | 200 FPS             | 125 FPS         |

A shorter pump interval can improve scheduling granularity, but also increases wakeups and processing overhead. A faster client can reduce the age of the latest frame, but submitting more frames than the Host or lamp can consume does not guarantee smoother output.

For example, to experiment with a faster pump while retaining a 10 ms transmission limit:
    {
      "Host": {
        "FramePumpIntervalMs": 5,
        "RealtimeMinimumFrameIntervalMs": 10
      }
    }

    .\Start-GoveeShow.ps1 -LampId floor -Animations WaveSweep `
        -SegmentCount 151 -FrameRefreshMs 5 -AnimationSeconds 25 -Once

This requests up to 200 client submissions per second while limiting the Host to at most 100 outgoing frames per second. It does not imply that the lamp displays 100 FPS.

### Spatial versus temporal resolution

Increasing logical positions improves the granularity of submitted geometry. Increasing the number of distinct displayed frames improves temporal resolution. Neither change guarantees a proportional improvement in the lamp's visible output.

For example, ChristmasChase at 151 positions has a 39-position moving train (37 red positions plus two white caps). Its one-second pass covers 190 position units, including entry and exit. At 20 evenly spaced displayed frames per second, it advances approximately 9.5 positions per frame; at 50 FPS, approximately 3.8. Slower travel, a wider highlight, or fractional-position edge blending can make motion appear smoother.

Bounce and WinterSnowfall use fractional spatial calculations; WaveSweep samples a continuous sinusoid. ChristmasChase and Equalizer use whole-position transitions. Most effects cache palettes and reuse frame buffers, while ChristmasChase still allocates and fills arrays per frame. Consequently, their PowerShell rendering costs differ.

The effects use monotonic elapsed time for motion and deduct rendering and IPC time from the requested sleep interval. Late frames skip intermediate states rather than slowing the animation clock or creating catch-up bursts.

### Other Host timing settings

| Setting                       | Default | Purpose                                                        |
| ----------------------------- | ------- | -------------------------------------------------------------- |
| `RealtimeArmDelayMs`          | 1200 ms | Settling delay after arming.                                   |
| `RealtimeKeepaliveIntervalMs` | 2000 ms | Periodically resend an unchanged frame.                        |
| `FrameStaleAfterMs`           | 5000 ms | Relinquish ownership when valid incoming frames stop arriving. |
| `PollWhileRealtimeArmed`      | `false` | Suspend ordinary physical status queries while armed.          |

Do not reduce the arm delay or change the keepalive and staleness policy merely to increase frame rate. These settings address separate concerns. The keepalive interval must be at least the realtime minimum frame interval.

Even during static holds, the effects continue submitting frames to keep the mailbox fresh. Host deduplication prevents unnecessary physical sends.

## Architecture and ownership

    Start-GoveeShow.ps1
        Get-GoveeHostStatus
        Resume-GoveeHostControl
        Set-GoveeHostBrightness (optional)
        Arm-GoveeHostStreaming
        |
        +-- Animation playlist (repeat unless -Once)
        |       Generate full RGB frame
        |       Send-GoveeHostFrame
        |       Pace frames and periodically check cached Host status
        |
        Release-GoveeHostControl (finally)
    
    GoveeHost module -> Loopback UDP -> Host mailbox/pump -> Lamp LAN / Razer

The driver validates the playlist, checks cached status, acquires PC Direct control, optionally sets brightness, and explicitly arms streaming once. It refuses to start when the lamp is already streaming or its ARM flag is still set. Switching effects does not re-arm or disarm the lamp. There is no crossfade between effects.

Effects check cached Host status approximately every two seconds. If the Host relinquishes ownership or is no longer armed, the effect terminates rather than reclaiming control. These checks do not directly query the physical lamp.

The driver releases control in a `finally` block on ordinary completion, errors, or Ctrl+C. Release includes a best-effort physical DISARM. Forced process termination, Host failure, or network errors can prevent cleanup. Host ownership is lamp-wide, not a process-specific exclusive lease; do not run competing producers against the same lamp.

Frame submission is unacknowledged UDP. The Host maintains a latest-frame-wins mailbox rather than a queue of obsolete animation frames. A successful `Send-GoveeHostFrame` call does not establish that the Host accepted the frame, transmitted it, or that the lamp displayed it.

## Troubleshooting and measurement

In another PowerShell window, from the repository root:
    Import-Module .\src\GoveeBridge.PowerShell.Host\GoveeHost.psd1
    Watch-GoveeHostStatus -LampId floor -IntervalSeconds 1 -Count 60

During live animation, expect `mode = PcStreaming`, `razerArmed = true`, and increasing `framesReceived`. During changing output, `framesSent` should also increase.

| Symptom                                                       | Investigation                                                                                                                                      |
| ------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| Unapproved verbs warning on import                            | Informational PowerShell warning; it does not prevent streaming.                                                                                   |
| Host arms, then returns to Manual after a few seconds         | Check both frame-length limits, the lamp ID, and the port. Rejected frames do not refresh the mailbox; test with `-SegmentCount 8`.                |
| `framesReceived` does not increase                            | Check IPC delivery, frame parsing, and runtime validation. UDP frame submission has no acknowledgment.                                             |
| `framesReceived` increases but `framesSent` does not          | Check ownership, power intent, diagnostic mode, rate limits, and Host logs. Identical frames may be intentionally deduplicated between keepalives. |
| Both counters increase, but the effect is missing or unstable | Check device-specific frame-length limits, physical LAN transmission, firmware behavior, and competing direct-LAN clients.                         |
| Parameter validation fails at 5–9 ms                          | Only WaveSweep accepts those intervals through the current driver. Use at least 10 ms for the other effects.                                       |
| Motion is jerky or appears to reverse                         | Check spatial and temporal sampling, client and Host rates, effect speed, and device behavior. WaveSweep can alias at high frequencies.            |
| Solid color works but animation does not                      | `Set-GoveeHostColor` uses the direct control path, not the RGB frame parser, streaming mailbox, or Razer output path.                              |

Measure rates using counter deltas divided by elapsed seconds, not absolute totals. `framesReceived` counts accepted IPC frames; `framesSent` counts completed local output submissions, not displayed frames or device acknowledgments. Measure during changing output (for example, WaveSweep), not during a static hold that is intentionally deduplicated. WaveSweep's own reported FPS measures client submissions and is a separate metric.

The current worker does not consume the boolean result of `ReceiveFrame()`, so runtime frame rejections can be silent. A parser rejection also does not provide a useful acknowledgment to a frame producer. A successful arm followed by a staleness release is therefore consistent with a producer submitting invalid frames.

### Recovering ownership

Stop the producer before attempting manual cleanup:
    Release-GoveeHostControl -LampId floor
    Get-GoveeHostStatus -LampId floor

If `razerArmed` remains true, retry:
    Disarm-GoveeHostStreaming -LampId floor

Use the same `-Port` override as the show, if applicable. A cleared ARM flag reflects local DISARM bookkeeping, not confirmed physical device state.

## Adding an animation

Create a script in `Animations/` and pass its filename without the extension to `-Animations`. Names must start with a letter and contain only letters, digits, or hyphens. No central registration is required.

Every effect should accept the following common parameters. The example uses the driver's defaults and supports its full refresh range; effects may impose additional restrictions when necessary.
    [CmdletBinding()]
    param(
        [string]$LampId,
        [ValidateRange(1024, 65535)][int]$Port = 41005,
        [ValidateRange(1, 255)][int]$SegmentCount = 64,
        [ValidateRange(1, 3600)][int]$DurationSeconds = 45,
        [ValidateRange(5, 1000)][int]$FrameRefreshMs = 20,
        [switch]$Preview
    )

An effect should:

* Generate exactly `SegmentCount` RGB values per frame. Use `#RRGGBB` strings or native Core `RgbColor` values.
* Compute motion from a monotonic clock and use elapsed time rather than assuming every requested frame is rendered.
* Precompute palettes and geometry where practical; reuse frame buffers to reduce allocations.
* Submit complete frames through `Send-GoveeHostFrame`, including during static holds.
* Deduct rendering and submission time from the requested frame interval and avoid catch-up bursts.
* Periodically check cached Host status and stop if streaming ownership is relinquished.
* Support offline textual preview without network activity or a loaded Core assembly.
* Return after `DurationSeconds`. Leave playlist looping, brightness, ownership, ARM, and DISARM to the driver.

Expose effect-specific controls as additional parameters when useful. The driver can forward them through `-AnimationParameters`. Keep geometry, color, and motion independent of transport so that rendering can later move to a compiled client without duplicating the Host's device-control implementation.

## Scope and verification

These scripts are development and ambient-lighting clients, not a guaranteed real-time renderer or a calibrated hardware benchmark. Prior development testing established that Host-based animation works with the tested floor lamp, that configured frame-length limits matter, and that faster frame pacing can improve visible motion. The exact maximum displayed frame rate remains unmeasured. Supported frame lengths, timing behavior, and optical appearance may vary across models and firmware versions.
