# fw_os

Standalone, pure-Zig OS library modeled on mobile SystemUI + System Services +
Apps. Zero heap allocations are required in the steady-state `runTick()` loop,
and hardware boundaries arrive as optional vtables so the same OS and apps run
identically on host tests and bare-metal targets.

## Write an App in ~30 Lines

```zig
const os = @import("fw_os");

const CounterApp = struct {
    count: u32 = 0,
    dirty: bool = true,

    pub fn onEvent(self: *CounterApp, ctx: *os.AppContext, ev: os.Event) bool {
        switch (ev) {
            .touch => |t| if (t.action == .tap) {
                self.count += 1;
                self.dirty = true;
                return true;
            },
            .button => |b| if (b.pressed and b.button == .back) {
                ctx.goHome() catch {};
                return true;
            },
            else => {},
        }
        return false;
    }

    pub fn onFrame(self: *CounterApp, _: *os.AppContext, c: *os.Canvas) os.RefreshMode {
        if (!self.dirty) return .none;
        self.dirty = false;
        c.clear(os.WHITE);
        c.drawText(24, 24, "TAP TO COUNT", os.BLACK, 2);
        c.fillRect(os.Rect.init(24, 80, @intCast(@min(self.count * 20, 400)), 24), os.DARK_GRAY);
        return .du;
    }
};

// Wire into the OS:
// var runtime = os.Os.init(.{});
// var app = CounterApp{};
// _ = try runtime.registerApp(os.App.from(CounterApp, &app, .{ .id = "counter", .title = "Counter" }));
// try runtime.launchApp("counter");
// _ = runtime.runTick(16);
```

## Architecture

- **`os.App` & `os.AppContext`:** Comptime `os.App.from(T, &state, desc)` wraps
  plain Zig structs into a lightweight vtable (`init`, `onEvent`, `onFrame`,
  `onSuspend`, `onResume`, `deinit`). Any unused hook can be omitted.
- **`os.AppManager`:** Fixed-capacity registry for first-party apps plus a
  dedicated `.fwapp` MPU-sandboxed third-party app slot (`mountFwapp` /
  `unmountFwapp` / `reportFwappFault`). Tracks MRU history for the App Switcher
  and enforces an SRAM budget by suspending LRU background apps while keeping
  foreground and `cpu1` background audio untouched.
- **`os.Compositor`:** 1072x1448 16-gray E-Ink compositor with:
  - Persistent top status bar (app title, battery %, charging, PD desktop icon,
    Wi-Fi/BT badges, clock, thermal badge).
  - Persistent optional mini-player bar whenever audio is playing or paused
    behind non-DAP apps, with direct touch hit-routing for Prev / Play-Pause /
    Next and jump-to-DAP.
  - Coalescing dirty-rect tracker and smart refresh policy (`a2` / `du` / `gc4`
    plus automatic full-screen `gc16` ghosting cleanup at a configurable cadence).
  - Cool/warm frontlight control and presets.
- **`os.ServiceBus` & `os.Services`:** Typed zero-heap pub/sub ring queue plus
  `PowerService`, `ThermalService`, `StorageService`, `AudioService` (abstract
  hook for `libs/os/fw_os_audio` with defense-in-depth desktop-amp lockouts),
  `SyncService`, `OtaService`, and CRC32-verified `SettingsStore`.
- **`os.Os`:** Single entry point (`Os.init` -> `registerApp` -> `launchApp` ->
  `pushTouch`/`pushButton` -> `runTick`).
- **`os.ui`:** Zero-heap E-Ink UI primitives (`Theme` light/dark tokens +
  pluggable `FontRenderer`, `ModalDialog`/`ToastQueue`/`NotificationTray`,
  `VirtualKeyboard` with layers & validation, `QuickShade` pull-down toggles,
  and page-turn `ListView`/`GridView` layouts with hit-testing & scrollbars).
- **`os.StateStore`, `os.PowerPolicy`, `os.fwapp`:** CRC-32 double-buffered
  A/B atomic KV store with torn-write recovery; inactivity dim -> screensaver ->
  sleep -> deep-sleep wake routing with low-battery nag & thermal auto-dim; and
  `.fwapp` manifest/signature/capability validation + Cortex-M85 PMSAv8 (32B
  aligned, strict W^X) MPU region descriptor builder.
- **`os.CrashRecovery`, `os.typography`, `os.ipc_transport`:** 256-byte CRC-32
  NOINIT SRAM boot-loop guard & safe-mode recovery shell trigger; zero-heap
  glyph metrics cache, kerning, soft-hyphen word wrap & RTL bidirectional runs;
  and cacheline-separated lock-free M85 <-> M33 typed SPSC ring transport.
- **`os.OtaManager`, `os.FsService`, `os.Scheduler`:** A/B signed firmware OTA
  staging/verification/trial-boot & automatic `CrashRecovery`-coupled rollback;
  VFS namespace & `.fwapp` sandbox path guard with safe SD hot-eject; and
  coalescing cooperative timer wheel & tickless sleep planner.
- **`os.input_buttons` & `os.status_bar`:** Zero-heap hardware button
  debouncer, repeat-rate key-hold, left/right-hand page-turn remap, and
  multi-button chords (`power+vol_down` screenshot, `shutter_half` AF-lock,
  long-power shutdown, 10s force-reset); plus unified top status-bar model
  & Light/Dark E-Ink `Canvas` renderer (`HH:MM`, 2S battery/charging/PD,
  Wi-Fi RSSI, BT codec, audio route/mute, frontlight %, sync/thermal).
- **`os.overlay_ctrl` & `os.locale`:** Zero-heap Quick Shade / Modal /
  Toast Banner queue controller with focus trapping, timeout expiry,
  priority preemption, and `toCompositorLayers()` z-order export; plus
  locale/unit/number/duration formatting, RTL direction metadata, and
  high-contrast/font-scale preference invariants.

## Building & Testing

```sh
zig build test
zig build check-m85
zig fmt --check src tests build.zig
```
