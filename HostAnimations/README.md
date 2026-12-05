# GoveeBridge Host Animations

A collection of PowerShell lighting animations for Govee lamps controlled by`GoveeBridge.Host`. These scripts also provide a practical test client for segmented RGB output,frame pacing, streaming ownership, and device-specific capabilities.

The animations use the public `GoveeHost` PowerShell module. They do not communicate directly with the lamp, construct Razer packets, or implement a separate device transport. The Host owns those responsibilities.

## Directory structure

    HostAnimations/
    ├── Start-GoveeShow.ps1
    ├── Animations/
    │   ├── ChristmasChase.ps1
    │   └── WinterSnowfall.ps1
    └── README.md

Place `HostAnimations` in the repository root alongside `src/`. The driveralso supports placement one level deeper (for example, `scripts/HostAnimations`).

## Requirements

* PowerShell 7.6 or later, running on .NET 10 (`pwsh`, not Windows PowerShell).
* A running `GoveeBridge.Host` in real-device mode (`Bridge.Diagnostic = false`).
* A compatible build of `GoveeBridge.Core.dll` and the[GoveeHost PowerShell module](../src/GoveeBridge.PowerShell.Host/).
* A configured lamp with real-time RGB support and LAN Control enabled.
* Exclusive use of the selected lamp for the duration of the show. Stop otherframe producers and direct-LAN lighting tools before running an animation.

Use matching builds of Core and Host. The module discovers the Core assemblyin its usual build locations; alternatively, set `GOVEEBRIDGE_CORE_DLL` beforeimporting the module. Restart PowerShell after rebuilding an already loaded DLL.

## Quick start

Start the Host, turn on the lamp, and open a PowerShell session in this directory.Replace `floor` with the lamp's configured ID, not its IP address.
    cd .\HostAnimations
    # Run the default ChristmasChase animation until interrupted.
    `.\Start-GoveeShow.ps1 -LampId floor`
    # Run a cool, slow ambient animation at high spatial resolution.
   ` .\Start-GoveeShow.ps1 -LampId floor -Animations WinterSnowfall -SegmentCount 151 -Brightness 40 -AnimationSeconds 300`
    # Rotate through the entire collection, one minute per effect.
    `.\Start-GoveeShow.ps1 -LampId floor -Animations ChristmasChase,WinterSnowfall -SegmentCount 151 -AnimationSeconds 60`
    # Play each selected animation once, then release control.
    `.\Start-GoveeShow.ps1 -LampId floor ` -Animations ChristmasChase,WinterSnowfall -AnimationSeconds 30 -Once`

The 151-position examples assume the Host's configured frame limits and theselected device permit that count. If this is a new lamp, start with eightpositions and increase the count after verifying output.

Press **Ctrl+C** to stop an indefinitely repeating show. The driver attemptsto release control and disarm the lamp on exit.

## Animation collection

| Animation        | Description                                                                                                                                                                                                                                      |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `ChristmasChase` | A green background with an upward-moving red block and white caps. The block enters at the bottom and exits at the top, rather than wrapping visibly. Also useful for testing motion smoothness and color separation.                            |
| `WinterSnowfall` | A slowly evolving midnight-blue background with four soft ice-blue and white highlights descending at different speeds. Fractional positions and raised-cosine envelopes produce smooth, feathered movement. Intended for cool ambient lighting. |

### Artistic controls

Edit the constants near the top of the individual scripts. These are effect-specific settings, not driverparameters.

* **ChristmasChase:** `$holdSeconds`, `$travelSeconds`, `$redWidth`, and the green, red and cap colors control the animation. The original version holds green for three seconds and travels for 1 second, with a red core ofroughly one fourth of the logical positions and one white position on eachend. Faster one-second passes and a wider core have also been tested locally.The white caps separate red and green in the submitted frame, but opticalblending through the diffuser may still occur. At least three positions arerequired.
* **WinterSnowfall:** `$backgroundLevel`, `$backgroundVariation`, and`$backgroundPeriod` control the blue background. Each entry in `$flakes`specifies a descent period (seconds), phase (fraction of a cycle), width(radius as a fraction of the lamp's height), and peak intensity. The suppliedperiods are 12, 17, 23 and 31 seconds. Double the periods for slower motion.The script precomputes a 256-entry palette and uses native Core `RgbColor`values when available to avoid repeated hex-color parsing.

`AnimationSeconds` controls how long the driver plays an effect beforeadvancing the playlist. It does **not** control the speed of movement withinthat effect. Change the effect's own timing constants for that purpose.

## Driver parameters

| Parameter           | Default                  | Description                                                                                                                  |
| ------------------- | ------------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| `-LampId`           | Required for live output | Stable lamp ID configured in the Host.                                                                                       |
| `-Animations`       | `ChristmasChase`         | Ordered array of animation names, without `.ps1`.                                                                            |
| `-SegmentCount`     | `32`                     | Number of logical RGB positions in each frame (1–255, subject to effect, Host and device limits).                            |
| `-AnimationSeconds` | `45`                     | Duration of each playlist entry, in seconds (1–3600).                                                                        |
| `-FrameRefreshMs`   | `100`                    | Target interval between frame submissions, in milliseconds.                                                                  |
| `-Brightness`       | Unspecified              | Optional global brightness (1–100), set once before arming.                                                                  |
| `-Port`             | `41005`                  | Host IPv4 loopback UDP IPC port.                                                                                             |
| `-ModulePath`       | Automatic                | Explicit path to `GoveeHost.psd1`. The driver otherwise searches relative to its directory, then the PowerShell module path. |
| `-Once`             | Off                      | Play the playlist once instead of repeating indefinitely.                                                                    |
| `-Preview`          | Off                      | Generate textual previews without importing the Host module or sending network traffic.                                      |

The Host has its own independent timing constraints. See [Frame pacing](#frame-pacing).

### Offline preview

    .\Start-GoveeShow.ps1 -Animations ChristmasChase `
        -SegmentCount 32 -AnimationSeconds 8 -Once -Preview

No lamp ID, running Host, compiled Core DLL or network connection is required.The preview uses characters to represent logical positions from bottom to top(left to right). `ChristmasChase` uses `G`, `R`, and `W`; the other effectsuse brightness glyphs. Preview is not a color-accurate or real-time simulation of the physical lamp. Most effects sample their requested frame interva.

## Host configuration

The Host applies two independent frame-length limits:

1. `Bridge.LogicalLedCount` limits the number of colors accepted by the IPCframe parser.
2. `Bridge.Lamps[].Capabilities.RealtimeZoneCount`, when non-null, limits the number accepted for that individual lamp by the runtime.

The submitted `SegmentCount` must not exceed either limit, and cannot exceed 255. A null per-lamp zone count removes that specific restriction, not the parser or protocol limit. `SupportsRealtime` must also be enabled.

### Example for the tested H6072 floor lamp

Merge the relevant values into the existing Host configuration. Preserve theactual lamp IP, any other configured lamps and their individual capabilities.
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
        "FramePumpIntervalMs": 20,
        "RealtimeMinimumFrameIntervalMs": 50
      }
    }

This is an illustrative local override, not a replacement for all settings.The Host loads `appsettings.json` and optional `appsettings.local.json` relativeto the running executable (`AppContext.BaseDirectory`). Restart the Host afterediting the effective configuration; these files are not hot-reloaded.

### Empirical device findings

During development, the lamp accepted eight-position frames but nine and sixteen timed out while the Host was configured for eight. Increasing the Host's limits allowed 32-position animations. After further experiments with the global logical count set to 255, the tested lamp operated with **151 logical positions**; larger frames did not produce the intended animation.

151 is the observed working upper limit for this device and test setup, not a universal Govee limit or proof of the lamp's physical LED count. The device may resample logical positions, and the diffuser can blend neighboring colors. Record the tested limit per device rather than imposing it globally.

Index 0 is the bottom of the tested floor lamp and the final index is the top. Other models may map logical positions differently.

## Frame pacing

Three separate settings influence animation smoothness:

| Setting                               | Purpose                                                       | Original default |
| ------------------------------------- | ------------------------------------------------------------- | ---------------- |
| `-FrameRefreshMs`                     | Client frame-generation and submission interval.              | 100 ms           |
| `Host.FramePumpIntervalMs`            | How often the Host samples its latest-frame mailbox.          | 50 ms            |
| `Host.RealtimeMinimumFrameIntervalMs` | Minimum spacing between physical real-time frame submissions. | 100 ms           |

The Host coalesces incoming frames instead of queuing outdated frames. It throttles physical sends, suppresses identical frames, and periodically resends the current frame as a keepalive. Thus, sending faster from PowerShell alone does not guarantee faster device updates.

The original Host constraints require at least 20 ms for the pump interval and50 ms for the real-time minimum interval. Development testing relaxed thesebounds in `src/GoveeBridge.Host/BridgeHostOptions.cs` to:
    `public const int MinimumFramePumpIntervalMs = 5;
   public const int MinimumRealtimeFrameIntervalMs = 10;`

The changes permit higher-rate experiments and require rebuilding and restartingthe Host. They do not change the actual configured intervals or establish a 100 FPS hardware capability. The following are suggested starting points,not measured device frame rates:

| Target submission rate | Pump interval | Real-time minimum interval | Client refresh interval |
| ---------------------- | ------------- | -------------------------- | ----------------------- |
| Conservative (10 FPS)  | 20 ms         | 100 ms                     | 100 ms                  |
| Faster (20 FPS)        | 20 ms         | 50 ms                      | 50 ms                   |
| Experimental (40 FPS)  | 5 ms          | 25 ms                      | 25 ms                   |
| Experimental (~60 FPS) | 5 ms          | 16 ms                      | 16 ms                   |

For example, with the relaxed Host and PowerShell validation ranges:
    {
      "Host": {
        "FramePumpIntervalMs": 5,
        "RealtimeMinimumFrameIntervalMs": 25
      }
    }
    .\Start-GoveeShow.ps1 -LampId floor -Animations WinterSnowfall `
        -SegmentCount 151 -FrameRefreshMs 25 -AnimationSeconds 300

Actual timing depends on PowerShell rendering, allocation and serialization costs, IPC latency, timer scheduling, Host processing and firmware behavior. The Host pump can miss a send opportunity if the minimum interval has not yet elapsed, particularly because it records the last send time after completion. Keep the pump interval substantially shorter than the physical send interval when experimenting. The rates above are ceilings/targets, not guarantees.

The scripts use elapsed monotonic time to calculate motion and deduct framerendering and submission time from the requested sleep interval. A late frame therefore changes sampling rather than slowing the underlying animation clock.

More logical positions improve spatial resolution; more distinct displayed frames improve temporal resolution. For a one-second pass across 151 positions, a 20 FPS stream advances roughly 7.6 positions per frame (more when entry and exit are included). A slower pass, a wider moving highlight, or fractional positioning with smoothly blended edges can reduce visible stepping. The WinterSnowfall effect uses this latter approach; ChristmasChase still uses integer positions and discrete color blocks in its supplied implementation.

Other relevant Host settings (original defaults):

* `RealtimeArmDelayMs = 1200`: settling delay after arming.
* `RealtimeKeepaliveIntervalMs = 2000`: resend interval for unchanged frames.
* `FrameStaleAfterMs = 5000`: relinquish ownership if valid frames stop arriving.
* `PollWhileRealtimeArmed = false`: suspend ordinary physical status queriesduring real-time streaming.

Avoid lowering the arm delay or changing keep alive and staleness policy simply to increase frame rate. These settings address separate concerns.

## Architecture and ownership

    Start-GoveeShow.ps1
        Resume-GoveeHostControl
        Set-GoveeHostBrightness (optional)
        Arm-GoveeHostStreaming
        |
        +-- Animation playlist (repeat until stopped, unless -Once)
        |       Generate full RGB frame
        |       Send-GoveeHostFrame
        |       Pace frames; periodically check cached Host status
        |
        Release-GoveeHostControl (finally)
    
    GoveeHost module -> Loopback UDP -> GoveeBridge.Host -> Lamp LAN / Razer

The driver validates the playlist, checks the lamp's cached Host status, resumes PC Direct ownership, optionally sets brightness, and explicitly arms streaming once. It refuses to start if the lamp is already streaming or has unresolved ARM bookkeeping.

Each animation submits full ordered RGB frames. Switching effects does not re-arm or disarm the lamp. There is currently no crossfade between different effects. WinterSnowfall uses a shared monotonic time base so consecutive invocations of the same effect remain approximately phase-continuous; other effects may restart their pattern at playlist boundaries.

Effects check cached Host status approximately every two seconds. If the Host returns to Manual or stops streaming, the script terminates instead of reclaiming control automatically. Cached status does not directly query the lamp.

The driver releases ownership in a `finally` block on ordinary completion, errors or Ctrl+C. The Host attempts physical DISARM as part of release. A forced process termination, Host failure or network error can prevent cleanup. The Host's ownership is lamp-wide, not an exclusive lease tied to the PowerShell process. Do not run competing clients against the same lamp.

## Troubleshooting

In another PowerShell window, from the repository root:
`    Import-Module .\src\GoveeBridge.PowerShell.Host\GoveeHost.psd1
    Watch-GoveeHostStatus -LampId floor -IntervalSeconds 1 -Count 60`

During live animation, expect `Mode = PcStreaming`, `RazerArmed = True`, and increasing `FramesReceived` and `FramesSent` counters.

| Symptom                                                       | Investigation                                                                                                                                                      |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Unapproved verbs warning on import                            | Informational PowerShell warning; it does not prevent streaming.                                                                                                   |
| Host arms, then returns to Manual after a few seconds         | Check both frame-length limits. Rejected frames never refresh the mailbox; the Host can release when `FrameStaleAfterMs` expires. Test with `-SegmentCount 8`.     |
| `FramesReceived` does not increase                            | Check lamp ID, port, IPC parsing and both logical count limits. A frame submission has no acknowledgment.                                                          |
| `FramesReceived` increases but `FramesSent` stays fixed       | Check ownership, power intent, real-device configuration, output rate limits and Host logs. Identical frames may be intentionally deduplicated between keepalives. |
| Both counters increase, but the effect is missing or unstable | Investigate device-specific logical position limits, physical LAN transmission, firmware pacing and competing direct-LAN clients.                                  |
| Motion is jerky                                               | Measure actual send rate during the moving portion, compare client and Host timing, try slower travel or feathered edges, and profile PowerShell if necessary.     |
| Solid color works but animation does not                      | `Set-GoveeHostColor` uses the direct control path, not the RGB frame parser, streaming mailbox or Razer output path.                                               |

The counters record accepted IPC frames and completed local output submissions, not acknowledgments or displayed frames. Counter deltas are more useful than absolute totals. Measure during changing output: static holds intentionally produce fewer physical sends due to deduplication.

The current frame path can silently discard frames rejected by runtime validation, since the worker does not consume the boolean result of`ReceiveFrame()`. A parser rejection also has no useful frame acknowledgment. Improved rejection diagnostics and release-reason logging would make these failures easier to isolate without introducing frame acknowledgments into the real-time transport.

### Recovering ownership

Stop the producer before attempting manual cleanup:
    `Release-GoveeHostControl -LampId floor`
    `Get-GoveeHostStatus -LampId floor`

If `razerArmed` remains true, retry:
    `Disarm-GoveeHostStreaming -LampId floor`

Use the same `-Port` override as the show, if applicable. A cleared ARM flag indicates successful local DISARM bookkeeping, not confirmed device state.

## Adding an animation

Create a new script in `Animations/` and pass its filename without the extension to `-Animations`. The driver discovers scripts by name; no driver changes or central registration are necessary. Use the existing effects as implementation templates.

Every effect accepts the following parameter contract:
    `[CmdletBinding()]
    param(
        [string]$LampId,
        [int]$Port = 41005,
        [int]$SegmentCount = 32,
        [int]$DurationSeconds = 45,
        [int]$FrameRefreshMs = 100,
        [switch]$Preview
    )`

An effect should:

* Generate exactly `SegmentCount` RGB values for every frame. Use `#RRGGBB`strings, native Core `RgbColor` values, or another supported color format.
* Compute animation state from a monotonic clock rather than assuming every requested frame is rendered on schedule.
* Submit complete frames with the public `Send-GoveeHostFrame` command.
* Deduct rendering and IPC time from its sleep interval; skip catch-up bursts.
* Periodically check cached Host status and terminate if streaming ownership is relinquished.
* Support offline textual preview without any network activity.
* Return after `DurationSeconds`. Leave playlist looping, brightness changes,ownership, arming and disarming to the driver.

Prefer keeping geometry, color palettes and motion parameters independent oftransport. This allows the renderer to be moved to a compiled client later without duplicating the Host's device-control implementation.

## Scope and verification

These are development and ambient-lighting scripts, not a hardware benchmark or a guaranteed real-time rendering engine. Live testing established that the Host-based animations work with the floor lamp, that the frame-length limits matter, and that higher-rate configuration makes the moving chase smoother. The exact maximum displayed frame rate remains unmeasured. WinterSnowfall's physical appearance and all combinations of settings have not been independently verified. Device behavior and supported frame lengths can vary across models and firmware versions.
