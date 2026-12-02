/// Support level for a specific runtime branding capability on the current platform.
enum BrandCapabilitySupport {
  /// Natively supported by the platform APIs.
  supported,

  /// Supported only under specific OS/compositor/shortcut conditions.
  conditional,

  /// Blocked or unavailable due to OS, browser, or sandbox restrictions.
  unsupported,

  /// Cannot be determined reliably at runtime.
  unknown;

  static BrandCapabilitySupport fromString(String? value) {
    return switch (value) {
      'supported' => BrandCapabilitySupport.supported,
      'conditional' => BrandCapabilitySupport.conditional,
      'unsupported' => BrandCapabilitySupport.unsupported,
      _ => BrandCapabilitySupport.unknown,
    };
  }
}

/// Outcome of a runtime icon switch or initialization call.
enum BrandSwitchStatus {
  /// Native API succeeded and the icon change was applied immediately.
  applied,

  /// Switch was validated and queued (e.g. Android deferred until task removal).
  pending,

  /// Requested icon was already active; no native change was needed.
  unchanged,

  /// Runtime switching is not supported on this platform/environment.
  unsupported,

  /// Operation failed; see [BrandSwitchResult.message] for details.
  failed;

  static BrandSwitchStatus fromString(String? value) {
    return switch (value) {
      'applied' => BrandSwitchStatus.applied,
      'pending' => BrandSwitchStatus.pending,
      'unchanged' => BrandSwitchStatus.unchanged,
      'unsupported' => BrandSwitchStatus.unsupported,
      'failed' => BrandSwitchStatus.failed,
      _ => BrandSwitchStatus.failed,
    };
  }
}

/// Granular capability report for the active platform and environment.
class BrandCapabilities {
  const BrandCapabilities({
    required this.platform,
    this.launcherIcon = BrandCapabilitySupport.unsupported,
    this.dockIcon = BrandCapabilitySupport.unsupported,
    this.windowIcon = BrandCapabilitySupport.unsupported,
    this.taskbarIcon = BrandCapabilitySupport.unsupported,
    this.browserFavicon = BrandCapabilitySupport.unsupported,
    this.installedPwaIcon = BrandCapabilitySupport.unsupported,
    this.shortcutIcon = BrandCapabilitySupport.unsupported,
    this.immediateSwitch = BrandCapabilitySupport.unsupported,
    this.deferredSwitch = BrandCapabilitySupport.unsupported,
    this.requiresRestart = false,
    this.supportsPersistence = false,
    this.notes,
  });

  /// Platform identifier (`android`, `ios`, `web`, `macos`, `windows`, `linux`, `unknown`).
  final String platform;

  /// Home screen / app drawer launcher icon switching.
  final BrandCapabilitySupport launcherIcon;

  /// macOS Dock / Cmd+Tab switcher icon switching.
  final BrandCapabilitySupport dockIcon;

  /// Desktop window titlebar / Alt+Tab icon switching.
  final BrandCapabilitySupport windowIcon;

  /// Desktop taskbar / panel icon switching.
  final BrandCapabilitySupport taskbarIcon;

  /// Web browser tab `<link rel="icon">` switching.
  final BrandCapabilitySupport browserFavicon;

  /// Installed PWA Home Screen / Taskbar icon switching.
  final BrandCapabilitySupport installedPwaIcon;

  /// User-owned shortcut (`.lnk` / `.desktop`) icon switching.
  final BrandCapabilitySupport shortcutIcon;

  /// Whether the icon updates immediately while the app remains running.
  final BrandCapabilitySupport immediateSwitch;

  /// Whether the icon update can be deferred (e.g. Android `onTaskRemoved`).
  final BrandCapabilitySupport deferredSwitch;

  /// Whether switching/closing may restart or terminate the process.
  final bool requiresRestart;

  /// Whether the selected icon persists across app launches.
  final bool supportsPersistence;

  /// Human-readable platform notes and OS restrictions.
  final String? notes;

  /// True if at least one user-visible system icon target is supported or conditional.
  bool get hasAnyRuntimeSupport =>
      _isUsable(launcherIcon) ||
      _isUsable(dockIcon) ||
      _isUsable(windowIcon) ||
      _isUsable(taskbarIcon) ||
      _isUsable(browserFavicon);

  static bool _isUsable(BrandCapabilitySupport s) =>
      s == BrandCapabilitySupport.supported ||
      s == BrandCapabilitySupport.conditional;

  factory BrandCapabilities.fromMap(Map<Object?, Object?> map) {
    return BrandCapabilities(
      platform: (map['platform'] as String?) ?? 'unknown',
      launcherIcon:
          BrandCapabilitySupport.fromString(map['launcherIcon'] as String?),
      dockIcon: BrandCapabilitySupport.fromString(map['dockIcon'] as String?),
      windowIcon:
          BrandCapabilitySupport.fromString(map['windowIcon'] as String?),
      taskbarIcon:
          BrandCapabilitySupport.fromString(map['taskbarIcon'] as String?),
      browserFavicon:
          BrandCapabilitySupport.fromString(map['browserFavicon'] as String?),
      installedPwaIcon:
          BrandCapabilitySupport.fromString(map['installedPwaIcon'] as String?),
      shortcutIcon:
          BrandCapabilitySupport.fromString(map['shortcutIcon'] as String?),
      immediateSwitch:
          BrandCapabilitySupport.fromString(map['immediateSwitch'] as String?),
      deferredSwitch:
          BrandCapabilitySupport.fromString(map['deferredSwitch'] as String?),
      requiresRestart: (map['requiresRestart'] as bool?) ?? false,
      supportsPersistence: (map['supportsPersistence'] as bool?) ?? false,
      notes: map['notes'] as String?,
    );
  }
}

/// Detailed result of a runtime icon switch or initialization operation.
class BrandSwitchResult {
  const BrandSwitchResult({
    required this.status,
    this.requestedIcon,
    this.appliedIcon,
    this.pendingIcon,
    this.persistedIcon,
    this.osVerified = false,
    this.message,
  });

  final BrandSwitchStatus status;
  final String? requestedIcon;
  final String? appliedIcon;
  final String? pendingIcon;
  final String? persistedIcon;

  /// True only when the platform API directly confirms the OS-visible change.
  final bool osVerified;

  final String? message;

  bool get isSuccess =>
      status == BrandSwitchStatus.applied ||
      status == BrandSwitchStatus.pending ||
      status == BrandSwitchStatus.unchanged;

  factory BrandSwitchResult.fromMap(
    Map<Object?, Object?> map, {
    String? requestedIcon,
  }) {
    return BrandSwitchResult(
      status: BrandSwitchStatus.fromString(map['status'] as String?),
      requestedIcon: (map['requestedIcon'] as String?) ?? requestedIcon,
      appliedIcon: map['appliedIcon'] as String?,
      pendingIcon: map['pendingIcon'] as String?,
      persistedIcon: map['persistedIcon'] as String?,
      osVerified: (map['osVerified'] as bool?) ?? false,
      message: map['message'] as String?,
    );
  }
}
