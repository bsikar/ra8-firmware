//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public module root for `fw_os`: clean, zero-heap-in-tick pure-Zig OS
//! library for E-Ink & dual-core audio handhelds.

const std = @import("std");

pub const types = @import("types.zig");
pub const canvas_mod = @import("canvas.zig");
pub const settings_mod = @import("settings.zig");
pub const service_bus_mod = @import("service_bus.zig");
pub const services_mod = @import("services.zig");
pub const app_mod = @import("app.zig");
pub const app_manager_mod = @import("app_manager.zig");
pub const compositor_mod = @import("compositor.zig");
pub const os_mod = @import("os.zig");
pub const state_store_mod = @import("state_store.zig");
pub const power_policy_mod = @import("power_policy.zig");
pub const fwapp_mod = @import("fwapp.zig");
pub const crash_recovery_mod = @import("crash_recovery.zig");
pub const typography_mod = @import("typography.zig");
pub const ipc_transport_mod = @import("ipc_transport.zig");
pub const ota_manager_mod = @import("ota_manager.zig");
pub const fs_service_mod = @import("fs_service.zig");
pub const scheduler_mod = @import("scheduler.zig");
pub const input_buttons_mod = @import("input_buttons.zig");
pub const status_bar_mod = @import("status_bar.zig");
pub const overlay_ctrl_mod = @import("overlay_ctrl.zig");
pub const locale_mod = @import("locale.zig");
pub const ui = @import("ui/ui.zig");

// Core display / color / capacity constants
pub const DISPLAY_WIDTH = types.DISPLAY_WIDTH;
pub const DISPLAY_HEIGHT = types.DISPLAY_HEIGHT;
pub const STATUS_BAR_HEIGHT = types.STATUS_BAR_HEIGHT;
pub const MINI_PLAYER_HEIGHT = types.MINI_PLAYER_HEIGHT;
pub const MAX_APPS = types.MAX_APPS;
pub const MAX_DIRTY_RECTS = types.MAX_DIRTY_RECTS;
pub const MAX_SUBSCRIBERS = types.MAX_SUBSCRIBERS;
pub const BUS_QUEUE_CAPACITY = types.BUS_QUEUE_CAPACITY;

pub const Gray = types.Gray;
pub const BLACK = types.BLACK;
pub const DARK_GRAY = types.DARK_GRAY;
pub const MID_GRAY = types.MID_GRAY;
pub const LIGHT_GRAY = types.LIGHT_GRAY;
pub const WHITE = types.WHITE;

// Geometry, input, refresh, errors
pub const Error = types.Error;
pub const Rect = types.Rect;
pub const RefreshMode = types.RefreshMode;
pub const IconId = types.IconId;
pub const Button = types.Button;
pub const TouchAction = types.TouchAction;
pub const TouchEvent = types.TouchEvent;
pub const ButtonEvent = types.ButtonEvent;
pub const MemoryPressure = types.MemoryPressure;
pub const FrontlightPreset = types.FrontlightPreset;
pub const FrontlightState = types.FrontlightState;

// Canvas & dirty tracking
pub const PixelFormat = canvas_mod.PixelFormat;
pub const DirtyTracker = canvas_mod.DirtyTracker;
pub const Canvas = canvas_mod.Canvas;

// Event bus
pub const Topic = service_bus_mod.Topic;
pub const TopicMask = service_bus_mod.TopicMask;
pub const ServiceEvent = service_bus_mod.ServiceEvent;
pub const SubscriberFn = service_bus_mod.SubscriberFn;
pub const SubHandle = service_bus_mod.SubHandle;
pub const ServiceBus = service_bus_mod.ServiceBus;

// Settings
pub const SettingKey = settings_mod.SettingKey;
pub const SettingValue = settings_mod.SettingValue;
pub const SettingsBackend = settings_mod.SettingsBackend;
pub const SettingsStore = settings_mod.SettingsStore;

// Services
pub const PowerStatus = services_mod.PowerStatus;
pub const PowerBackend = services_mod.PowerBackend;
pub const PowerService = services_mod.PowerService;
pub const ThermalState = services_mod.ThermalState;
pub const ThermalStatus = services_mod.ThermalStatus;
pub const ThermalBackend = services_mod.ThermalBackend;
pub const ThermalService = services_mod.ThermalService;
pub const StorageStatus = services_mod.StorageStatus;
pub const StorageBackend = services_mod.StorageBackend;
pub const StorageService = services_mod.StorageService;
pub const PlaybackState = services_mod.PlaybackState;
pub const OutputRoute = services_mod.OutputRoute;
pub const AmpMode = services_mod.AmpMode;
pub const DesktopLockout = services_mod.DesktopLockout;
pub const EqPreset = services_mod.EqPreset;
pub const RepeatMode = services_mod.RepeatMode;
pub const AudioStatus = services_mod.AudioStatus;
pub const AudioBackend = services_mod.AudioBackend;
pub const AudioService = services_mod.AudioService;
pub const SyncState = services_mod.SyncState;
pub const SyncStatus = services_mod.SyncStatus;
pub const SyncBackend = services_mod.SyncBackend;
pub const SyncService = services_mod.SyncService;
pub const OtaState = services_mod.OtaState;
pub const OtaStatus = services_mod.OtaStatus;
pub const OtaBackend = services_mod.OtaBackend;
pub const OtaService = services_mod.OtaService;
pub const ServicesConfig = services_mod.ServicesConfig;
pub const Services = services_mod.Services;

// Apps & AppManager
pub const Event = app_mod.Event;
pub const AppKind = app_mod.AppKind;
pub const AppState = app_mod.AppState;
pub const AppSummary = app_mod.AppSummary;
pub const FwappCapabilities = app_mod.FwappCapabilities;
pub const FwappSlotInfo = app_mod.FwappSlotInfo;
pub const HostOps = app_mod.HostOps;
pub const AppContext = app_mod.AppContext;
pub const AppVTable = app_mod.AppVTable;
pub const AppDescriptor = app_mod.AppDescriptor;
pub const App = app_mod.App;
pub const AppHandle = app_manager_mod.AppHandle;
pub const AppManagerConfig = app_manager_mod.AppManagerConfig;
pub const AppManager = app_manager_mod.AppManager;

// Compositor
pub const StatusBarState = compositor_mod.StatusBarState;
pub const FrameFlush = compositor_mod.FrameFlush;
pub const DisplaySink = compositor_mod.DisplaySink;
pub const FrontlightSink = compositor_mod.FrontlightSink;
pub const CompositorConfig = compositor_mod.CompositorConfig;
pub const CompositorAction = compositor_mod.CompositorAction;
pub const Compositor = compositor_mod.Compositor;

// Top-level OS runtime
pub const OsConfig = os_mod.OsConfig;
pub const TickResult = os_mod.TickResult;
pub const Os = os_mod.Os;

// Atomic KV state store
pub const SlotId = state_store_mod.SlotId;
pub const StateKey = state_store_mod.StateKey;
pub const SlotStorage = state_store_mod.SlotStorage;
pub const MemorySlotStorage = state_store_mod.MemorySlotStorage;
pub const MountReport = state_store_mod.MountReport;
pub const StateStore = state_store_mod.StateStore;

// Power & thermal UX policy
pub const PowerMode = power_policy_mod.PowerMode;
pub const WakeSource = power_policy_mod.WakeSource;
pub const WakeMask = power_policy_mod.WakeMask;
pub const BatteryNag = power_policy_mod.BatteryNag;
pub const PowerPolicyConfig = power_policy_mod.PowerPolicyConfig;
pub const EffectiveFrontlight = power_policy_mod.EffectiveFrontlight;
pub const PowerDecision = power_policy_mod.PowerDecision;
pub const PowerPolicy = power_policy_mod.PowerPolicy;

// .fwapp manifest, capability policy & Cortex-M85 PMSAv8 MPU builder
pub const FwappError = fwapp_mod.FwappError;
pub const FwappManifest = fwapp_mod.FwappManifest;
pub const SignatureVerifier = fwapp_mod.SignatureVerifier;
pub const CapabilityPolicy = fwapp_mod.CapabilityPolicy;
pub const MpuAccess = fwapp_mod.MpuAccess;
pub const MpuShareability = fwapp_mod.MpuShareability;
pub const MpuRegionKind = fwapp_mod.MpuRegionKind;
pub const MpuRegion = fwapp_mod.MpuRegion;
pub const MpuArenaLayout = fwapp_mod.MpuArenaLayout;
pub const MpuPlan = fwapp_mod.MpuPlan;
pub const fwapp = fwapp_mod;

// NOINIT crash recovery & safe-mode shell
pub const ResetReason = crash_recovery_mod.ResetReason;
pub const BootMode = crash_recovery_mod.BootMode;
pub const SafeModeReason = crash_recovery_mod.SafeModeReason;
pub const RecoveryShellAction = crash_recovery_mod.RecoveryShellAction;
pub const NoinitCrashBlock = crash_recovery_mod.NoinitCrashBlock;
pub const FaultRecord = crash_recovery_mod.FaultRecord;
pub const BootPolicy = crash_recovery_mod.BootPolicy;
pub const BootDecision = crash_recovery_mod.BootDecision;
pub const CrashRecovery = crash_recovery_mod.CrashRecovery;

// Typography: glyph cache, kerning, soft-hyphen wrap, RTL bidi runs
pub const GlyphMetrics = typography_mod.GlyphMetrics;
pub const GlyphMetricsProvider = typography_mod.GlyphMetricsProvider;
pub const GlyphMetricsCache = typography_mod.GlyphMetricsCache;
pub const WrappedLine = typography_mod.WrappedLine;
pub const TextDir = typography_mod.TextDir;
pub const CharClass = typography_mod.CharClass;
pub const TextRun = typography_mod.TextRun;
pub const typography = typography_mod;

// Lock-free Cortex-M85 <-> Cortex-M33 typed SPSC ring transport
pub const IpcError = ipc_transport_mod.IpcError;
pub const Doorbell = ipc_transport_mod.Doorbell;
pub const SharedRingHeader = ipc_transport_mod.SharedRingHeader;
pub const FrameMeta = ipc_transport_mod.FrameMeta;
pub const SpscByteRing = ipc_transport_mod.SpscByteRing;
pub const TypedChannel = ipc_transport_mod.TypedChannel;
pub const DualCoreChannelStorage = ipc_transport_mod.DualCoreChannelStorage;
pub const ipc_transport = ipc_transport_mod;

// A/B signed OTA state machine
pub const OtaManagerError = ota_manager_mod.OtaManagerError;
pub const OtaSlot = ota_manager_mod.OtaSlot;
pub const SemVer = ota_manager_mod.SemVer;
pub const OtaImageHeader = ota_manager_mod.OtaImageHeader;
pub const OtaBootMeta = ota_manager_mod.OtaBootMeta;
pub const OtaFlashOps = ota_manager_mod.OtaFlashOps;
pub const OtaSignatureVerifier = ota_manager_mod.OtaSignatureVerifier;
pub const MemoryOtaFlash = ota_manager_mod.MemoryOtaFlash;
pub const StageState = ota_manager_mod.StageState;
pub const BootAuditResult = ota_manager_mod.BootAuditResult;
pub const OtaManager = ota_manager_mod.OtaManager;

// VFS namespace & .fwapp sandbox path guard
pub const FsError = fs_service_mod.FsError;
pub const MountKind = fs_service_mod.MountKind;
pub const OpenMode = fs_service_mod.OpenMode;
pub const CallerPrincipal = fs_service_mod.CallerPrincipal;
pub const ResolvedPath = fs_service_mod.ResolvedPath;
pub const FsService = fs_service_mod.FsService;
pub const fs_service = fs_service_mod;

// Cooperative timer wheel & tickless sleep planner
pub const SchedulerError = scheduler_mod.SchedulerError;
pub const TimerCallback = scheduler_mod.TimerCallback;
pub const TaskHandle = scheduler_mod.TaskHandle;
pub const TaskKind = scheduler_mod.TaskKind;
pub const SleepKind = scheduler_mod.SleepKind;
pub const SleepPlan = scheduler_mod.SleepPlan;
pub const StepStats = scheduler_mod.StepStats;
pub const Scheduler = scheduler_mod.Scheduler;
pub const scheduler = scheduler_mod;

// Hardware button debouncer, repeat-rate key-hold, handedness remap & chords
pub const PhysButton = input_buttons_mod.PhysButton;
pub const Handedness = input_buttons_mod.Handedness;
pub const SystemChord = input_buttons_mod.SystemChord;
pub const InputAction = input_buttons_mod.InputAction;
pub const DebounceConfig = input_buttons_mod.DebounceConfig;
pub const ButtonInputProcessor = input_buttons_mod.ButtonInputProcessor;
pub const input_buttons = input_buttons_mod;

// Unified top status-bar model & Light/Dark E-Ink renderer
pub const BtCodec = status_bar_mod.BtCodec;
pub const WifiState = status_bar_mod.WifiState;
pub const Battery2S = status_bar_mod.Battery2S;
pub const StatusBarModel = status_bar_mod.StatusBarModel;
pub const StatusBarHitZone = status_bar_mod.StatusBarHitZone;
pub const StatusBarLayout = status_bar_mod.StatusBarLayout;
pub const StatusBarOptions = status_bar_mod.StatusBarOptions;
pub const StatusBarRenderer = status_bar_mod.StatusBarRenderer;
pub const StatusBarController = status_bar_mod.StatusBarController;
pub const status_bar = status_bar_mod;

// Unified Quick Shade / Modal / Toast overlay controller & compositor layer export
pub const OverlayPriority = overlay_ctrl_mod.OverlayPriority;
pub const OverlayKind = overlay_ctrl_mod.OverlayKind;
pub const FocusTarget = overlay_ctrl_mod.FocusTarget;
pub const ToastBanner = overlay_ctrl_mod.ToastBanner;
pub const ModalEntry = overlay_ctrl_mod.ModalEntry;
pub const ModalOptions = overlay_ctrl_mod.ModalOptions;
pub const ToastOptions = overlay_ctrl_mod.ToastOptions;
pub const CompositorLayer = overlay_ctrl_mod.CompositorLayer;
pub const CompositorLayerSnapshot = overlay_ctrl_mod.CompositorLayerSnapshot;
pub const OverlayAction = overlay_ctrl_mod.OverlayAction;
pub const OverlayTickResult = overlay_ctrl_mod.OverlayTickResult;
pub const OverlayConfig = overlay_ctrl_mod.OverlayConfig;
pub const OverlayController = overlay_ctrl_mod.OverlayController;
pub const overlay_ctrl = overlay_ctrl_mod;

// Locale formatting, RTL metadata & high-contrast/font-scale preference invariants
pub const UnitSystem = locale_mod.UnitSystem;
pub const DurationStyle = locale_mod.DurationStyle;
pub const LocaleId = locale_mod.LocaleId;
pub const LocaleInfo = locale_mod.LocaleInfo;
pub const DisplayPrefs = locale_mod.DisplayPrefs;
pub const locale = locale_mod;

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(types);
    std.testing.refAllDecls(canvas_mod);
    std.testing.refAllDecls(settings_mod);
    std.testing.refAllDecls(service_bus_mod);
    std.testing.refAllDecls(services_mod);
    std.testing.refAllDecls(app_mod);
    std.testing.refAllDecls(app_manager_mod);
    std.testing.refAllDecls(compositor_mod);
    std.testing.refAllDecls(os_mod);
    std.testing.refAllDecls(state_store_mod);
    std.testing.refAllDecls(power_policy_mod);
    std.testing.refAllDecls(fwapp_mod);
    std.testing.refAllDecls(crash_recovery_mod);
    std.testing.refAllDecls(typography_mod);
    std.testing.refAllDecls(ipc_transport_mod);
    std.testing.refAllDecls(ota_manager_mod);
    std.testing.refAllDecls(fs_service_mod);
    std.testing.refAllDecls(scheduler_mod);
    std.testing.refAllDecls(input_buttons_mod);
    std.testing.refAllDecls(status_bar_mod);
    std.testing.refAllDecls(overlay_ctrl_mod);
    std.testing.refAllDecls(locale_mod);
    std.testing.refAllDecls(ui);
}
