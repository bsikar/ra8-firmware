//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap Quick Shade / Modal Dialog / Toast Banner queue controller with
//! strict focus trapping, timeout expiry, priority preemption, and
//! `toCompositorLayers()` state export for the E-Ink Compositor.

const std = @import("std");
const types = @import("types.zig");
const canvas_mod = @import("canvas.zig");
const theme_mod = @import("ui/theme.zig");
const modal_mod = @import("ui/modal.zig");
const shade_mod = @import("ui/shade.zig");

const Rect = types.Rect;
const RefreshMode = types.RefreshMode;
const TouchEvent = types.TouchEvent;
const ButtonEvent = types.ButtonEvent;
const Canvas = canvas_mod.Canvas;
const Theme = theme_mod.Theme;
const ModalDialog = modal_mod.ModalDialog;
const ModalResult = modal_mod.ModalResult;
const QuickShade = shade_mod.QuickShade;
const ShadeSnapshot = shade_mod.ShadeSnapshot;
const ShadeAction = shade_mod.ShadeAction;

pub const MAX_MODAL_STACK: usize = 4;
pub const MAX_TOAST_BANNERS: usize = 8;
pub const MAX_COMPOSITOR_LAYERS: usize = 3;

/// Urgency level governing preemption across modals and toast banners.
pub const OverlayPriority = enum(u8) {
    low = 0,
    normal = 1,
    high = 2,
    critical = 3,

    pub fn rank(self: OverlayPriority) u8 {
        return @backingInt(self);
    }
};

/// Z-ordered overlay surface kind exported to the Compositor.
pub const OverlayKind = enum(u8) {
    none = 0,
    toast = 1,
    quick_shade = 2,
    modal = 3,
};

/// Active input focus owner. Modals and Quick Shade trap input above apps.
pub const FocusTarget = enum(u8) {
    app = 0,
    quick_shade = 1,
    modal = 2,
};

/// Active or queued toast banner entry (zero heap).
pub const ToastBanner = struct {
    id: u32 = 0,
    priority: OverlayPriority = .normal,
    msg_buf: [64]u8 = @splat(0),
    msg_len: u8 = 0,
    duration_ms: u32 = 3_000,
    remaining_ms: u32 = 3_000,
    dismissible: bool = true,

    pub fn message(self: *const ToastBanner) []const u8 {
        return self.msg_buf[0..self.msg_len];
    }
};

/// Modal entry managed by `OverlayController` with priority & optional timeout.
pub const ModalEntry = struct {
    id: u32 = 0,
    priority: OverlayPriority = .normal,
    dialog: ModalDialog = .{},
    timeout_ms: u32 = 0,
    elapsed_ms: u32 = 0,
    trap_back_button: bool = false,
};

/// Options for pushing a modal dialog onto `OverlayController`.
pub const ModalOptions = struct {
    priority: OverlayPriority = .normal,
    /// Auto-dismiss timeout in milliseconds (`0` disables auto-expiry).
    timeout_ms: u32 = 0,
    /// When true, hardware `.back` cannot dismiss this modal (e.g. critical alert).
    trap_back_button: bool = false,
};

/// Options for pushing a toast banner.
pub const ToastOptions = struct {
    priority: OverlayPriority = .normal,
    duration_ms: u32 = 3_000,
    dismissible: bool = true,
};

/// Single z-ordered overlay descriptor exported via `toCompositorLayers()`.
pub const CompositorLayer = struct {
    kind: OverlayKind = .none,
    rect: Rect = .{},
    z_order: u8 = 0,
    blocks_input: bool = false,
    refresh_hint: RefreshMode = .none,
    priority: OverlayPriority = .normal,
    active_id: u32 = 0,
};

/// Snapshot of active overlay layers ready for the E-Ink Compositor.
pub const CompositorLayerSnapshot = struct {
    layers: [MAX_COMPOSITOR_LAYERS]CompositorLayer = @splat(.{}),
    count: u8 = 0,
    focus_target: FocusTarget = .app,
    traps_input: bool = false,
    recommended_refresh: RefreshMode = .none,

    pub fn slice(self: *const CompositorLayerSnapshot) []const CompositorLayer {
        return self.layers[0..self.count];
    }

    pub fn topBlockingLayer(self: *const CompositorLayerSnapshot) ?CompositorLayer {
        var i: usize = self.count;
        while (i > 0) {
            i -= 1;
            if (self.layers[i].blocks_input) return self.layers[i];
        }
        return null;
    }

    pub fn unionDirtyRect(self: *const CompositorLayerSnapshot) Rect {
        var acc = Rect{};
        for (self.slice()) |layer| {
            acc = acc.unionWith(layer.rect);
        }
        return acc;
    }
};

/// Result of routing input or advancing timers through `OverlayController`.
pub const OverlayAction = union(enum) {
    /// No blocking overlay trapped the input; caller should forward to active app.
    pass_to_app,
    /// Input was trapped and handled internally by an overlay.
    consumed,
    /// Quick Shade emitted a settings/control action.
    shade_action: ShadeAction,
    /// Active modal produced a terminal user result and closed.
    modal_result: struct {
        id: u32,
        result: ModalResult,
    },
    /// Active modal expired via its `timeout_ms`.
    modal_timed_out: u32,
    /// Toast banner was explicitly dismissed by tap.
    toast_dismissed: u32,
};

/// Summary returned by `OverlayController.tick(dt_ms)`.
pub const OverlayTickResult = struct {
    dirty: bool = false,
    shade_timed_out: bool = false,
    expired_toast_count: u8 = 0,
    timed_out_modal_id: ?u32 = null,
};

/// Controller configuration.
pub const OverlayConfig = struct {
    /// Auto-close Quick Shade after inactivity (`0` disables auto-close).
    shade_inactivity_timeout_ms: u32 = 15_000,
    /// Close Quick Shade automatically when a `high` or `critical` modal arrives.
    preempt_shade_on_urgent_modal: bool = true,
};

/// Unified zero-heap controller for Quick Shade, priority Modal stack, and
/// priority-preempting Toast banner queue.
pub const OverlayController = struct {
    config: OverlayConfig = .{},
    next_id: u32 = 1,

    shade: QuickShade = .{},
    shade_idle_ms: u32 = 0,

    // Modals stored in descending priority order; index 0 is the active modal.
    modals: [MAX_MODAL_STACK]ModalEntry = @splat(.{}),
    modal_count: usize = 0,

    // Toasts stored in descending priority order; index 0 is the visible banner.
    toasts: [MAX_TOAST_BANNERS]ToastBanner = @splat(.{}),
    toast_count: usize = 0,

    dirty: bool = false,

    pub fn init(cfg: OverlayConfig) OverlayController {
        return .{ .config = cfg };
    }

    pub fn focusTarget(self: *const OverlayController) FocusTarget {
        if (self.modal_count > 0 and self.modals[0].dialog.isOpen()) return .modal;
        if (self.shade.isOpen()) return .quick_shade;
        return .app;
    }

    pub fn trapsInput(self: *const OverlayController) bool {
        return self.focusTarget() != .app;
    }

    pub fn isDirty(self: *const OverlayController) bool {
        return self.dirty;
    }

    pub fn clearDirty(self: *OverlayController) void {
        self.dirty = false;
    }

    pub fn activeModal(self: *const OverlayController) ?*const ModalEntry {
        if (self.modal_count == 0 or !self.modals[0].dialog.isOpen()) return null;
        return &self.modals[0];
    }

    pub fn activeToast(self: *const OverlayController) ?*const ToastBanner {
        if (self.toast_count == 0) return null;
        return &self.toasts[0];
    }

    pub fn modalCount(self: *const OverlayController) usize {
        return self.modal_count;
    }

    pub fn toastCount(self: *const OverlayController) usize {
        return self.toast_count;
    }

    // -----------------------------------------------------------------------
    // Quick Shade Controls
    // -----------------------------------------------------------------------

    /// Open Quick Shade unless blocked by a `high`/`critical` modal.
    pub fn openShade(self: *OverlayController) bool {
        if (self.modal_count > 0 and
            self.modals[0].priority.rank() >= OverlayPriority.high.rank())
        {
            return false;
        }
        if (!self.shade.isOpen()) {
            self.shade.openShade();
            self.dirty = true;
        }
        self.shade_idle_ms = 0;
        return true;
    }

    pub fn closeShade(self: *OverlayController) void {
        if (self.shade.isOpen()) {
            self.shade.closeShade();
            self.shade_idle_ms = 0;
            self.dirty = true;
        }
    }

    // -----------------------------------------------------------------------
    // Priority Modal Stack
    // -----------------------------------------------------------------------

    pub fn pushAlert(
        self: *OverlayController,
        title: []const u8,
        body: []const u8,
        opts: ModalOptions,
    ) ?u32 {
        var dlg = ModalDialog{};
        dlg.openAlert(title, body);
        return self.insertModal(dlg, opts);
    }

    pub fn pushConfirm(
        self: *OverlayController,
        title: []const u8,
        body: []const u8,
        opts: ModalOptions,
    ) ?u32 {
        var dlg = ModalDialog{};
        dlg.openConfirm(title, body);
        return self.insertModal(dlg, opts);
    }

    pub fn pushChoice(
        self: *OverlayController,
        title: []const u8,
        body: []const u8,
        choices: []const []const u8,
        opts: ModalOptions,
    ) ?u32 {
        var dlg = ModalDialog{};
        dlg.openChoice(title, body, choices);
        return self.insertModal(dlg, opts);
    }

    /// Dismiss the currently active modal (or a specific modal by `id`).
    pub fn dismissModal(self: *OverlayController, id: ?u32) bool {
        if (self.modal_count == 0) return false;
        const target_idx: usize = if (id) |wanted| blk: {
            var found: ?usize = null;
            for (0..self.modal_count) |i| {
                if (self.modals[i].id == wanted) {
                    found = i;
                    break;
                }
            }
            break :blk found orelse return false;
        } else 0;

        self.removeModalAt(target_idx);
        self.dirty = true;
        return true;
    }

    fn insertModal(self: *OverlayController, dialog: ModalDialog, opts: ModalOptions) ?u32 {
        const id = self.allocId();
        const entry = ModalEntry{
            .id = id,
            .priority = opts.priority,
            .dialog = dialog,
            .timeout_ms = opts.timeout_ms,
            .elapsed_ms = 0,
            .trap_back_button = opts.trap_back_button,
        };

        // Find insertion slot: strictly higher priority preempts existing modals;
        // equal priority queues behind existing modals of the same priority (FIFO).
        var insert_at: usize = self.modal_count;
        for (0..self.modal_count) |i| {
            if (entry.priority.rank() > self.modals[i].priority.rank()) {
                insert_at = i;
                break;
            }
        }

        if (self.modal_count >= MAX_MODAL_STACK) {
            // Queue full: drop lowest-priority entry only if new entry outranks it.
            if (insert_at >= MAX_MODAL_STACK) return null;
            self.modal_count = MAX_MODAL_STACK - 1;
        }

        // Shift tail right by 1 to preserve order.
        var j: usize = self.modal_count;
        while (j > insert_at) : (j -= 1) {
            self.modals[j] = self.modals[j - 1];
        }
        self.modals[insert_at] = entry;
        self.modal_count += 1;

        if (self.config.preempt_shade_on_urgent_modal and
            opts.priority.rank() >= OverlayPriority.high.rank() and
            self.shade.isOpen())
        {
            self.shade.closeShade();
            self.shade_idle_ms = 0;
        }

        self.dirty = true;
        return id;
    }

    fn removeModalAt(self: *OverlayController, idx: usize) void {
        if (idx >= self.modal_count) return;
        var i: usize = idx;
        while (i + 1 < self.modal_count) : (i += 1) {
            self.modals[i] = self.modals[i + 1];
        }
        self.modal_count -= 1;
        self.modals[self.modal_count] = .{};
    }

    // -----------------------------------------------------------------------
    // Priority-Preempting Toast Banner Queue
    // -----------------------------------------------------------------------

    /// Enqueue a toast banner. Higher-priority toasts immediately preempt
    /// lower-priority banners, which resume with their remaining duration once
    /// the urgent banner expires or is dismissed.
    pub fn pushToast(self: *OverlayController, msg: []const u8, opts: ToastOptions) ?u32 {
        const id = self.allocId();
        const dur = @max(@as(u32, 250), opts.duration_ms);
        var t = ToastBanner{
            .id = id,
            .priority = opts.priority,
            .duration_ms = dur,
            .remaining_ms = dur,
            .dismissible = opts.dismissible,
        };
        const n: usize = @min(msg.len, t.msg_buf.len);
        @memcpy(t.msg_buf[0..n], msg[0..n]);
        t.msg_len = @intCast(n);

        var insert_at: usize = self.toast_count;
        for (0..self.toast_count) |i| {
            if (t.priority.rank() > self.toasts[i].priority.rank()) {
                insert_at = i;
                break;
            }
        }

        if (self.toast_count >= MAX_TOAST_BANNERS) {
            if (insert_at >= MAX_TOAST_BANNERS) return null;
            self.toast_count = MAX_TOAST_BANNERS - 1;
        }

        var j: usize = self.toast_count;
        while (j > insert_at) : (j -= 1) {
            self.toasts[j] = self.toasts[j - 1];
        }
        self.toasts[insert_at] = t;
        self.toast_count += 1;
        if (insert_at == 0) self.dirty = true;
        return id;
    }

    pub fn dismissActiveToast(self: *OverlayController) ?u32 {
        if (self.toast_count == 0) return null;
        const id = self.toasts[0].id;
        self.removeToastAt(0);
        self.dirty = true;
        return id;
    }

    fn removeToastAt(self: *OverlayController, idx: usize) void {
        if (idx >= self.toast_count) return;
        var i: usize = idx;
        while (i + 1 < self.toast_count) : (i += 1) {
            self.toasts[i] = self.toasts[i + 1];
        }
        self.toast_count -= 1;
        self.toasts[self.toast_count] = .{};
    }

    // -----------------------------------------------------------------------
    // Input Routing with Strict Focus Trapping
    // -----------------------------------------------------------------------

    /// Route a viewport-local touch event. Modals trap all touches; Quick Shade
    /// traps all touches when open; dismissible toast banners absorb taps inside
    /// their banner rect while letting all other touches pass through to apps.
    pub fn handleTouch(
        self: *OverlayController,
        viewport: Rect,
        touch: TouchEvent,
        shade_snap: ShadeSnapshot,
    ) OverlayAction {
        // 1. Active modal has unconditional focus trap.
        if (self.modal_count > 0 and self.modals[0].dialog.isOpen()) {
            const active_id = self.modals[0].id;
            const res = self.modals[0].dialog.handleTouch(viewport, touch);
            if (res != .none) {
                self.removeModalAt(0);
                self.dirty = true;
                return .{ .modal_result = .{ .id = active_id, .result = res } };
            }
            return .consumed;
        }

        // 2. Quick Shade traps all touch input while open.
        if (self.shade.isOpen()) {
            self.shade_idle_ms = 0;
            const act = self.shade.handleTouch(viewport, touch, shade_snap);
            if (act != .none) {
                self.dirty = true;
                return .{ .shade_action = act };
            }
            return .consumed;
        }

        // 3. Non-blocking toast banner: only absorbs taps directly on the toast rect.
        if (self.toast_count > 0 and self.toasts[0].dismissible) {
            const tr = toastRect(viewport);
            if (tr.contains(touch.x, touch.y) and (touch.action == .tap or touch.action == .up)) {
                if (self.dismissActiveToast()) |dismissed_id| {
                    return .{ .toast_dismissed = dismissed_id };
                }
            }
        }

        return .pass_to_app;
    }

    /// Route a hardware button event with strict focus trapping for Modal and Quick Shade.
    pub fn handleButton(self: *OverlayController, btn: ButtonEvent) OverlayAction {
        // 1. Active modal traps all hardware buttons.
        if (self.modal_count > 0 and self.modals[0].dialog.isOpen()) {
            if (btn.pressed and btn.button == .back and self.modals[0].trap_back_button) {
                return .consumed;
            }
            const active_id = self.modals[0].id;
            const res = self.modals[0].dialog.handleButton(btn);
            if (res != .none) {
                self.removeModalAt(0);
                self.dirty = true;
                return .{ .modal_result = .{ .id = active_id, .result = res } };
            }
            return .consumed;
        }

        // 2. Quick Shade traps buttons; `.back` or `.home` dismisses it cleanly.
        if (self.shade.isOpen()) {
            self.shade_idle_ms = 0;
            if (btn.pressed and (btn.button == .back or btn.button == .home)) {
                self.shade.closeShade();
                self.dirty = true;
                return .{ .shade_action = .dismissed };
            }
            return .consumed;
        }

        return .pass_to_app;
    }

    // -----------------------------------------------------------------------
    // Timeout Expiry & Tick
    // -----------------------------------------------------------------------

    /// Advance active modal timeout, Quick Shade inactivity timer, and active
    /// toast banner TTL by `dt_ms` milliseconds.
    pub fn tick(self: *OverlayController, dt_ms: u32) OverlayTickResult {
        var res = OverlayTickResult{};

        // 1. Active modal timeout expiry.
        if (self.modal_count > 0 and self.modals[0].timeout_ms > 0) {
            self.modals[0].elapsed_ms = self.modals[0].elapsed_ms +| dt_ms;
            if (self.modals[0].elapsed_ms >= self.modals[0].timeout_ms) {
                res.timed_out_modal_id = self.modals[0].id;
                self.removeModalAt(0);
                self.dirty = true;
                res.dirty = true;
            }
        }

        // 2. Quick Shade inactivity timeout (only when shade is top focus owner).
        if (self.shade.isOpen() and
            self.modal_count == 0 and
            self.config.shade_inactivity_timeout_ms > 0)
        {
            self.shade_idle_ms = self.shade_idle_ms +| dt_ms;
            if (self.shade_idle_ms >= self.config.shade_inactivity_timeout_ms) {
                self.shade.closeShade();
                self.shade_idle_ms = 0;
                self.dirty = true;
                res.dirty = true;
                res.shade_timed_out = true;
            }
        }

        // 3. Active toast banner TTL expiry (draining elapsed time across queued toasts).
        var rem_dt = dt_ms;
        while (self.toast_count > 0 and rem_dt > 0) {
            if (self.toasts[0].remaining_ms <= rem_dt) {
                rem_dt -= self.toasts[0].remaining_ms;
                self.removeToastAt(0);
                res.expired_toast_count +|= 1;
                self.dirty = true;
                res.dirty = true;
            } else {
                self.toasts[0].remaining_ms -= rem_dt;
                rem_dt = 0;
            }
        }

        return res;
    }

    // -----------------------------------------------------------------------
    // Compositor Layer Export & Canvas Rendering
    // -----------------------------------------------------------------------

    /// Export active overlays in bottom-to-top z-order (`toast` -> `quick_shade` -> `modal`)
    /// with bounding rects, focus trap flags, and recommended E-Ink refresh mode.
    pub fn toCompositorLayers(self: *const OverlayController, viewport: Rect) CompositorLayerSnapshot {
        var snap = CompositorLayerSnapshot{
            .focus_target = self.focusTarget(),
            .traps_input = self.trapsInput(),
        };

        if (self.toast_count > 0) {
            const tr = toastRect(viewport);
            snap.layers[snap.count] = .{
                .kind = .toast,
                .rect = tr,
                .z_order = 10,
                .blocks_input = false,
                .refresh_hint = .du,
                .priority = self.toasts[0].priority,
                .active_id = self.toasts[0].id,
            };
            snap.count += 1;
            snap.recommended_refresh = RefreshMode.merge(snap.recommended_refresh, .du);
        }

        if (self.shade.isOpen()) {
            const sr = QuickShade.panelRect(viewport);
            snap.layers[snap.count] = .{
                .kind = .quick_shade,
                .rect = sr,
                .z_order = 20,
                .blocks_input = true,
                .refresh_hint = .du,
                .priority = .normal,
                .active_id = 0,
            };
            snap.count += 1;
            snap.recommended_refresh = RefreshMode.merge(snap.recommended_refresh, .du);
        }

        if (self.modal_count > 0 and self.modals[0].dialog.isOpen()) {
            const mr = ModalDialog.dialogRect(viewport);
            const hint: RefreshMode = if (self.modals[0].priority == .critical) .gc16 else .du;
            snap.layers[snap.count] = .{
                .kind = .modal,
                .rect = mr,
                .z_order = 30,
                .blocks_input = true,
                .refresh_hint = hint,
                .priority = self.modals[0].priority,
                .active_id = self.modals[0].id,
            };
            snap.count += 1;
            snap.recommended_refresh = RefreshMode.merge(snap.recommended_refresh, hint);
        }

        return snap;
    }

    /// Render all active overlays in strict z-order (`toast` -> `quick_shade` -> `modal`).
    pub fn render(
        self: *const OverlayController,
        canvas: *Canvas,
        theme: *const Theme,
        shade_snap: ShadeSnapshot,
    ) RefreshMode {
        var mode: RefreshMode = .none;

        if (self.toast_count > 0) {
            mode = RefreshMode.merge(mode, renderToastBanner(&self.toasts[0], canvas, theme));
        }
        if (self.shade.isOpen()) {
            mode = RefreshMode.merge(mode, self.shade.render(canvas, theme, shade_snap));
        }
        if (self.modal_count > 0 and self.modals[0].dialog.isOpen()) {
            const m_mode = self.modals[0].dialog.render(canvas, theme);
            const boosted: RefreshMode = if (self.modals[0].priority == .critical) .gc16 else m_mode;
            mode = RefreshMode.merge(mode, boosted);
        }

        return mode;
    }

    pub fn toastRect(viewport: Rect) Rect {
        if (viewport.w < 64 or viewport.h < 48) return .{};
        const margin: u16 = 24;
        const w: u16 = @min(viewport.w -| (margin * 2), 680);
        const h: u16 = 48;
        const x: u16 = (viewport.w - w) / 2;
        const y: u16 = if (viewport.h > h + 20) viewport.h - h - 20 else 0;
        return Rect.init(x, y, w, h);
    }

    fn allocId(self: *OverlayController) u32 {
        const id = self.next_id;
        self.next_id = if (self.next_id == std.math.maxInt(u32)) 1 else self.next_id + 1;
        return id;
    }
};

fn renderToastBanner(toast: *const ToastBanner, canvas: *Canvas, theme: *const Theme) RefreshMode {
    const rect = OverlayController.toastRect(canvas.bounds());
    if (rect.isEmpty()) return .none;

    const inverted = toast.priority.rank() >= OverlayPriority.high.rank();
    const bg = if (inverted) theme.highlight_bg else theme.surface;
    const fg = if (inverted) theme.highlight_fg else theme.fg;

    canvas.fillRect(rect, bg);
    canvas.strokeRect(rect, 2, theme.border);
    const size_px: u16 = 16;
    const m = theme.measureText(toast.message(), size_px);
    const tx: u16 = rect.x +| 12;
    const ty: u16 = rect.y +| (rect.h -| m.height) / 2;
    theme.drawText(canvas, tx, ty, toast.message(), fg, size_px);
    canvas.requestRefresh(rect, .du);
    return .du;
}

test "OverlayController toastRect tiny viewport and toast tap dismissal" {
    try std.testing.expect(OverlayController.toastRect(Rect.init(0, 0, 32, 32)).isEmpty());
    var ctrl = OverlayController.init(.{});
    const vp = Rect.init(0, 0, 800, 600);
    const id = ctrl.pushToast("Saved", .{ .dismissible = true }) orelse return error.TestUnexpectedResult;
    const tr = OverlayController.toastRect(vp);
    const act = ctrl.handleTouch(vp, .{ .action = .tap, .x = tr.x + 4, .y = tr.y + 4 }, .{});
    try std.testing.expectEqual(OverlayAction{ .toast_dismissed = id }, act);
}

const os = @import("fw_os.zig");
const VIEWPORT = os.Rect.init(0, 0, 1072, 1408);

test "focus trapping blocks app input while Quick Shade or Modal is open" {
    var ctrl = OverlayController.init(.{ .shade_inactivity_timeout_ms = 10_000 });
    const snap = ShadeSnapshot{};

    // Idle state passes touch & button through to app.
    try std.testing.expectEqual(FocusTarget.app, ctrl.focusTarget());
    try std.testing.expect(!ctrl.trapsInput());
    const pass_touch = ctrl.handleTouch(VIEWPORT, .{ .action = .tap, .x = 500, .y = 700 }, snap);
    try std.testing.expect(pass_touch == .pass_to_app);
    const pass_b = ctrl.handleButton(.{ .button = .page_next, .pressed = true });
    try std.testing.expect(pass_b == .pass_to_app);

    // Open Quick Shade -> traps focus; page button consumed, back dismisses shade.
    try std.testing.expect(ctrl.openShade());
    try std.testing.expectEqual(FocusTarget.quick_shade, ctrl.focusTarget());
    try std.testing.expect(ctrl.trapsInput());
    try std.testing.expect(ctrl.handleButton(.{ .button = .page_next, .pressed = true }) == .consumed);

    const back_act = ctrl.handleButton(.{ .button = .back, .pressed = true });
    try std.testing.expect(back_act == .shade_action and back_act.shade_action == .dismissed);
    try std.testing.expectEqual(FocusTarget.app, ctrl.focusTarget());

    // Push critical modal with trap_back_button -> back button is blocked!
    const m_id = ctrl.pushAlert("Thermal Critical", "Cooling down", .{
        .priority = .critical,
        .trap_back_button = true,
    }).?;
    try std.testing.expectEqual(FocusTarget.modal, ctrl.focusTarget());
    try std.testing.expect(ctrl.handleButton(.{ .button = .back, .pressed = true }) == .consumed);
    try std.testing.expectEqual(@as(usize, 1), ctrl.modalCount());

    // Opening Quick Shade while critical modal is active is refused.
    try std.testing.expect(!ctrl.openShade());

    // Confirming via home/ok button or dismissModal clears focus trap.
    try std.testing.expect(ctrl.dismissModal(m_id));
    try std.testing.expectEqual(FocusTarget.app, ctrl.focusTarget());
}

test "priority preemption for modals and toasts resumes preempted lower items" {
    var ctrl = OverlayController.init(.{});

    // Open Quick Shade + normal modal + normal toast.
    try std.testing.expect(ctrl.openShade());
    const m_norm = ctrl.pushConfirm("Delete Book?", "Remove from SD?", .{ .priority = .normal }).?;
    const t_norm = ctrl.pushToast("Sync started", .{ .priority = .normal, .duration_ms = 4_000 }).?;
    try std.testing.expectEqual(m_norm, ctrl.activeModal().?.id);
    try std.testing.expectEqual(t_norm, ctrl.activeToast().?.id);
    try std.testing.expect(ctrl.shade.isOpen());

    // Push critical modal -> preempts normal modal AND closes Quick Shade!
    const m_crit = ctrl.pushAlert("Low Battery", "Plug in charger", .{ .priority = .critical }).?;
    try std.testing.expectEqual(m_crit, ctrl.activeModal().?.id);
    try std.testing.expectEqual(@as(usize, 2), ctrl.modalCount());
    try std.testing.expect(!ctrl.shade.isOpen());

    // Dismiss critical modal -> suspended normal modal resumes cleanly!
    try std.testing.expect(ctrl.dismissModal(null));
    try std.testing.expectEqual(m_norm, ctrl.activeModal().?.id);

    // Tick toast 1s, then preempt with high-priority toast.
    _ = ctrl.tick(1_000);
    try std.testing.expectEqual(@as(u32, 3_000), ctrl.activeToast().?.remaining_ms);
    const t_high = ctrl.pushToast("Thermal Foldback", .{ .priority = .high, .duration_ms = 2_000 }).?;
    try std.testing.expectEqual(t_high, ctrl.activeToast().?.id);
    try std.testing.expectEqual(@as(usize, 2), ctrl.toastCount());

    // Expire high-priority toast -> normal toast resumes with its preserved 3s TTL!
    const tr = ctrl.tick(2_000);
    try std.testing.expectEqual(@as(u8, 1), tr.expired_toast_count);
    try std.testing.expectEqual(t_norm, ctrl.activeToast().?.id);
    try std.testing.expectEqual(@as(u32, 3_000), ctrl.activeToast().?.remaining_ms);
}

test "timeout expiry closes Quick Shade, expires modal, and drains toasts" {
    var ctrl = OverlayController.init(.{ .shade_inactivity_timeout_ms = 5_000 });

    const m_id = ctrl.pushAlert("Pairing PIN", "123456", .{
        .priority = .normal,
        .timeout_ms = 3_000,
    }).?;
    _ = ctrl.pushToast("Toast 1", .{ .duration_ms = 1_000 });
    _ = ctrl.pushToast("Toast 2", .{ .duration_ms = 1_500 });

    // Advance 2500ms -> both toasts expire; modal still alive (500ms left).
    const t1 = ctrl.tick(2_500);
    try std.testing.expect(t1.dirty);
    try std.testing.expectEqual(@as(u8, 2), t1.expired_toast_count);
    try std.testing.expectEqual(@as(?u32, null), t1.timed_out_modal_id);
    try std.testing.expectEqual(@as(usize, 0), ctrl.toastCount());

    // Advance 500ms -> modal times out.
    const t2 = ctrl.tick(500);
    try std.testing.expectEqual(@as(?u32, m_id), t2.timed_out_modal_id);
    try std.testing.expectEqual(@as(usize, 0), ctrl.modalCount());

    // Open Quick Shade and let it sit idle 5s -> auto-closes.
    try std.testing.expect(ctrl.openShade());
    const t3 = ctrl.tick(4_999);
    try std.testing.expect(!t3.shade_timed_out);
    try std.testing.expect(ctrl.shade.isOpen());
    const t4 = ctrl.tick(1);
    try std.testing.expect(t4.shade_timed_out);
    try std.testing.expect(!ctrl.shade.isOpen());
}

test "toCompositorLayers exports strict z-order and renders overlays onto Canvas" {
    var ctrl = OverlayController.init(.{ .preempt_shade_on_urgent_modal = false });

    const tid = ctrl.pushToast("Saved Bookmark", .{ .priority = .normal, .duration_ms = 3_000 }).?;
    try std.testing.expect(ctrl.openShade());
    const mid = ctrl.pushAlert("Safe Mode", "Crash loop detected", .{ .priority = .critical }).?;

    const layers = ctrl.toCompositorLayers(VIEWPORT);
    try std.testing.expectEqual(@as(u8, 3), layers.count);
    try std.testing.expectEqual(FocusTarget.modal, layers.focus_target);
    try std.testing.expect(layers.traps_input);
    try std.testing.expectEqual(os.RefreshMode.gc16, layers.recommended_refresh);

    // Strict z-order: toast(10) < quick_shade(20) < modal(30).
    const s = layers.slice();
    try std.testing.expectEqual(OverlayKind.toast, s[0].kind);
    try std.testing.expectEqual(tid, s[0].active_id);
    try std.testing.expect(!s[0].blocks_input);
    try std.testing.expectEqual(OverlayKind.quick_shade, s[1].kind);
    try std.testing.expect(s[1].blocks_input);
    try std.testing.expectEqual(OverlayKind.modal, s[2].kind);
    try std.testing.expectEqual(mid, s[2].active_id);
    try std.testing.expect(s[0].z_order < s[1].z_order and s[1].z_order < s[2].z_order);

    try std.testing.expectEqual(OverlayKind.modal, layers.topBlockingLayer().?.kind);
    try std.testing.expect(!layers.unionDirtyRect().isEmpty());

    // Render onto a small host canvas without panics.
    const w: u16 = 320;
    const h: u16 = 240;
    var fb: [@as(usize, w) * @as(usize, h)]u8 = @splat(os.WHITE);
    var dirty = os.DirtyTracker.init(w, h, 8);
    var canvas = os.Canvas{
        .pixels = &fb,
        .fb_width = w,
        .fb_height = h,
        .format = .gray8,
        .viewport = os.Rect.init(0, 0, w, h),
        .dirty = &dirty,
    };
    const theme = Theme.light();
    const mode = ctrl.render(&canvas, &theme, .{});
    try std.testing.expectEqual(os.RefreshMode.gc16, mode);
    try std.testing.expect(dirty.isDirty());
}
