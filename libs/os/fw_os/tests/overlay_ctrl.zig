//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os.overlay_ctrl`: Quick Shade / Modal Dialog / Toast
//! Banner focus trapping, timeout expiry, priority preemption, and
//! `toCompositorLayers()` z-ordered export.

const std = @import("std");
const os = @import("fw_os");

const OverlayController = os.OverlayController;
const OverlayPriority = os.OverlayPriority;
const OverlayKind = os.OverlayKind;
const FocusTarget = os.FocusTarget;
const ShadeSnapshot = os.ui.ShadeSnapshot;
const Theme = os.ui.Theme;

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
