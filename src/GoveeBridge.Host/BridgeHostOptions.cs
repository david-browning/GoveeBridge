using Microsoft.VisualBasic;

namespace GoveeBridge.Host;

/// <summary>Default Host scheduling and remote-observation policies.</summary>
public static class BridgeHostDefaults
{
   public const int FramePumpIntervalMs = 50;
   public const int FrameStaleAfterMs = 5000;
   public const int ColorMismatchGraceMs = 1500;
   public const int StaticVerificationGraceMs = 750;
   public const int StaticColorRetryLimit = 1;
   public const int ColorMismatchRequiredPolls = 2;
   public const int RealtimeMinimumFrameIntervalMs = 100;
   public const int RealtimeKeepaliveIntervalMs = 2000;
   public const int RealtimeArmDelayMs = 1200;
   public const int RemotePowerOffGraceMs = 1200;

   public const int CommandQueueCapacity = 64;
   public const int MaximumIpcDatagramBytes = 8192;
   public const int DiagnosticLogIntervalMs = 1000;
   public const int PowerCommandSettleDelayMs = 30;
}

/// <summary>Application-level bounds for Host options, not device capability limits.</summary>
public static class BridgeHostConstraints
{
   /// <summary>
   /// This is the lower configuration bound for how frequently BridgeWorker 
   /// wakes up and calls PumpFrameAsync().
   /// A pump iteration does not necessarily transmit anything.It can
   /// determine that the frame hasn't changed, that insufficient time has
   /// elapsed since the last transmission, or that the lamp isn't currently 
   /// streaming.
   /// A faster pump primarily improves responsiveness and scheduling 
   /// granularity.
   /// </summary>
   public const int MinimumFramePumpIntervalMs = 5;
   public const int MaximumFramePumpIntervalMs = 1000;
   public const int MinimumFrameStaleAfterMs = 500;
   public const int MaximumFrameStaleAfterMs = 60000;
   public const int MinimumColorMismatchGraceMs = 0;
   public const int MinimumStaticVerificationGraceMs = 0;
   public const int MaximumStaticVerificationGraceMs = 5000;
   public const int MinimumStaticColorRetryLimit = 0;
   public const int MaximumStaticColorRetryLimit = 2;
   public const int MaximumColorMismatchGraceMs = 30000;
   public const int MinimumColorMismatchRequiredPolls = 2;
   public const int MaximumColorMismatchRequiredPolls = 10;
   /// <summary>
   /// This is the lower configuration bound for the minimum elapsed time 
   /// between outgoing realtime frame transmissions.
   /// It's effectively a per-lamp transmission rate limiter.
   /// Even if PowerShell submits 1,000 frames per second, the Host will 
   /// transmit at most 100 FPS with a 10 ms minimum interval.The mailbox
   /// prevents obsolete frames from accumulating.
   /// </summary>
   public const int MinimumRealtimeFrameIntervalMs = 8;
   public const int MaximumRealtimeFrameIntervalMs = 5000;
   public const int MinimumRealtimeKeepaliveMs = 250;
   public const int MaximumRealtimeKeepaliveMs = 30000;
   public const int MinimumRealtimeArmDelayMs = 0;
   public const int MaximumRealtimeArmDelayMs = 5000;
   public const int MinimumRemotePowerOffGraceMs = 0;
   public const int MaximumRemotePowerOffGraceMs = 10000;
}

/// <summary>
/// Host scheduling, monitoring, and arbitration behavior. These settings do not
/// describe the capabilities or physical LED count of a Govee device.
/// </summary>
public sealed class BridgeHostOptions
{
   /// <summary>Poll physical status even while Manual owns the lamp.</summary>
   public bool EnableLampMonitoring { get; set; } = true;

   /// <summary>Log changed observed states; do not log every successful poll.</summary>
   public bool LogLampStatusChanges { get; set; } = true;

   public int FramePumpIntervalMs { get; set; } = BridgeHostDefaults.FramePumpIntervalMs;
   public int FrameStaleAfterMs { get; set; } = BridgeHostDefaults.FrameStaleAfterMs;

   /// <summary>
   /// Experimental; only applicable in static mode. Govee does not report who
   /// changed the color and may report an obsolete color during native scenes.
   /// </summary>
   public bool AutoReleaseOnColorMismatch { get; set; } = false;

   public int ColorMismatchGraceMs { get; set; } = BridgeHostDefaults.ColorMismatchGraceMs;

   /// <summary>
   /// Minimum delay from a static RGB send to a usable verification response.
   /// This is a processing/grace interval, not an additional status poll.
   /// </summary>
   public int StaticVerificationGraceMs { get; set; } =
      BridgeHostDefaults.StaticVerificationGraceMs;

   /// <summary>
   /// Number of additional static RGB writes allowed when a later devStatus
   /// still reports the same color/mode as before the original send.
   /// Never resend indefinitely; scene mode is not reported by devStatus.
   /// </summary>
   public int StaticColorRetryLimit { get; set; } =
      BridgeHostDefaults.StaticColorRetryLimit;
   public int ColorMismatchRequiredPolls { get; set; } = BridgeHostDefaults.ColorMismatchRequiredPolls;

   /// <summary>Fastest allowed outgoing Razer frame interval, even if inputs arrive faster.</summary>
   public int RealtimeMinimumFrameIntervalMs { get; set; } = BridgeHostDefaults.RealtimeMinimumFrameIntervalMs;

   /// <summary>
   /// Resend an unchanged Razer frame periodically as an experimental keepalive.
   /// This is intentionally different from deduplicating official static commands.
   /// </summary>
   public int RealtimeKeepaliveIntervalMs { get; set; } = BridgeHostDefaults.RealtimeKeepaliveIntervalMs;

   /// <summary>Delay after arming before sending the first multizone frame.</summary>
   public int RealtimeArmDelayMs { get; set; } = BridgeHostDefaults.RealtimeArmDelayMs;

   /// <summary>Suppress initial stale power-off responses after a local power-on request.</summary>
   public int RemotePowerOffGraceMs { get; set; } = BridgeHostDefaults.RemotePowerOffGraceMs;

   /// <summary>
   /// Default false: standard devStatus can stall or fail while Razer mode is armed.
   /// When false, cached status becomes stale during streaming; remote-off detection
   /// is necessarily best effort until streaming ends.
   /// </summary>
   public bool PollWhileRealtimeArmed { get; set; } = false;

   /// <summary>Validate scheduling bounds before starting the Host.</summary>
   public void Validate()
   {
      ValidateRange(FramePumpIntervalMs, nameof(FramePumpIntervalMs),
         BridgeHostConstraints.MinimumFramePumpIntervalMs, BridgeHostConstraints.MaximumFramePumpIntervalMs);
      ValidateRange(FrameStaleAfterMs, nameof(FrameStaleAfterMs),
         BridgeHostConstraints.MinimumFrameStaleAfterMs, BridgeHostConstraints.MaximumFrameStaleAfterMs);
      ValidateRange(ColorMismatchGraceMs, nameof(ColorMismatchGraceMs),
         BridgeHostConstraints.MinimumColorMismatchGraceMs, BridgeHostConstraints.MaximumColorMismatchGraceMs);
      ValidateRange(StaticVerificationGraceMs, nameof(StaticVerificationGraceMs),
         BridgeHostConstraints.MinimumStaticVerificationGraceMs, BridgeHostConstraints.MaximumStaticVerificationGraceMs);
      ValidateRange(StaticColorRetryLimit, nameof(StaticColorRetryLimit),
         BridgeHostConstraints.MinimumStaticColorRetryLimit, BridgeHostConstraints.MaximumStaticColorRetryLimit);
      ValidateRange(ColorMismatchRequiredPolls, nameof(ColorMismatchRequiredPolls),
         BridgeHostConstraints.MinimumColorMismatchRequiredPolls, BridgeHostConstraints.MaximumColorMismatchRequiredPolls);
      ValidateRange(RealtimeMinimumFrameIntervalMs, nameof(RealtimeMinimumFrameIntervalMs),
         BridgeHostConstraints.MinimumRealtimeFrameIntervalMs, BridgeHostConstraints.MaximumRealtimeFrameIntervalMs);
      ValidateRange(RealtimeKeepaliveIntervalMs, nameof(RealtimeKeepaliveIntervalMs),
         BridgeHostConstraints.MinimumRealtimeKeepaliveMs, BridgeHostConstraints.MaximumRealtimeKeepaliveMs);
      ValidateRange(RealtimeArmDelayMs, nameof(RealtimeArmDelayMs),
         BridgeHostConstraints.MinimumRealtimeArmDelayMs, BridgeHostConstraints.MaximumRealtimeArmDelayMs);
      ValidateRange(RemotePowerOffGraceMs, nameof(RemotePowerOffGraceMs),
         BridgeHostConstraints.MinimumRemotePowerOffGraceMs, BridgeHostConstraints.MaximumRemotePowerOffGraceMs);

      if (RealtimeKeepaliveIntervalMs < RealtimeMinimumFrameIntervalMs)
      {
         throw new ArgumentException(
            "RealtimeKeepaliveIntervalMs cannot be shorter than RealtimeMinimumFrameIntervalMs.",
            nameof(RealtimeKeepaliveIntervalMs));
      }
   }

   private static void ValidateRange(int value, string name, int minimum, int maximum)
   {
      if (value < minimum || value > maximum)
      {
         throw new ArgumentOutOfRangeException(name, value,
            $"Expected a value from {minimum} through {maximum}.");
      }
   }
}
