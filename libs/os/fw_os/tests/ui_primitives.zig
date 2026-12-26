//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "ui.Theme light/dark tokens and pluggable FontRenderer with 5x7 fallback" {
    const light = os.ui.Theme.light();
    const dark = os.ui.Theme.dark();
    try testing.expectEqual(os.WHITE, light.bg);
    try testing.expectEqual(os.BLACK, light.fg);
    try testing.expectEqual(os.BLACK, dark.bg);
    try testing.expectEqual(os.WHITE, dark.fg);
    try testing.expectEqual(os.ui.ThemeMode.dark, os.ui.ThemeMode.light.toggled());

    // Fallback measurement without external FontRenderer.
    const m = light.measureText("HELLO", 16);
    try testing.expect(m.width > 0);
    try testing.expect(m.height > 0);

    // Pluggable FontRenderer vtable intercepts measureText and drawText.
    const MockFont = struct {
        draws: u32 = 0,
        last_size: u16 = 0,

        fn draw(
            raw: *anyopaque,
            canvas: *os.Canvas,
            x: u16,
            y: u16,
            text: []const u8,
            color: os.Gray,
            size_px: u16,
        ) void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.draws += 1;
            self.last_size = size_px;
            canvas.fillRect(os.Rect.init(x, y, @intCast(@min(text.len * 8, 200)), size_px), color);
        }

        fn measure(_: *anyopaque, text: []const u8, size_px: u16) os.ui.TextMetrics {
            return .{ .width = @intCast(text.len * 10), .height = size_px, .ascent = size_px };
        }
    };

    var mock = MockFont{};
    const themed = light.withFont(.{
        .ptr = @ptrCast(&mock),
        .drawText = MockFont.draw,
        .measureText = MockFont.measure,
    });
    try testing.expectEqual(@as(u16, 40), themed.measureText("TEST", 24).width);

    var dirty = os.DirtyTracker.init(200, 200, 8);
    var canvas = os.Canvas{ .viewport = os.Rect.init(0, 0, 200, 200), .dirty = &dirty };
    themed.drawText(&canvas, 10, 10, "TEST", os.BLACK, 24);
    try testing.expectEqual(@as(u32, 1), mock.draws);
    try testing.expectEqual(@as(u16, 24), mock.last_size);
    try testing.expect(dirty.isDirty());
}

test "ui.ModalDialog alert, confirm, and choice touch and button flows" {
    const vp = os.Rect.init(0, 0, 1072, 1408);
    const box = os.ui.ModalDialog.dialogRect(vp);
    var dlg = os.ui.ModalDialog{};

    // Alert ignores tap outside, dismisses on OK button tap.
    dlg.openAlert("Notice", "Battery low");
    try testing.expect(dlg.isOpen());
    try testing.expectEqual(os.ui.ModalResult.none, dlg.handleTouch(vp, .{ .action = .tap, .x = 5, .y = 5 }));
    try testing.expect(dlg.isOpen());
    try testing.expectEqual(os.ui.ModalResult.ok, dlg.handleTouch(vp, .{
        .action = .tap,
        .x = box.x + box.w / 2,
        .y = box.y + box.h - 20,
    }));
    try testing.expect(!dlg.isOpen());

    // Confirm left half cancels, right half confirms, tap outside cancels.
    dlg.openConfirm("Reset", "Factory reset device?");
    try testing.expectEqual(os.ui.ModalResult.cancel, dlg.handleTouch(vp, .{
        .action = .tap,
        .x = box.x + 40,
        .y = box.y + box.h - 20,
    }));
    dlg.openConfirm("Reset", "Factory reset device?");
    try testing.expectEqual(os.ui.ModalResult.ok, dlg.handleTouch(vp, .{
        .action = .tap,
        .x = box.x + box.w - 40,
        .y = box.y + box.h - 20,
    }));

    // Choice dialog supports hardware button selection + commit.
    const opts = [_][]const u8{ "A2", "DU", "GC16" };
    dlg.openChoice("Refresh", "Choose mode", &opts);
    try testing.expectEqual(os.ui.ModalResult.none, dlg.handleButton(.{ .button = .page_next, .pressed = true }));
    try testing.expectEqual(os.ui.ModalResult.none, dlg.handleButton(.{ .button = .page_next, .pressed = true }));
    try testing.expectEqual(os.ui.ModalResult{ .choice = 2 }, dlg.handleButton(.{ .button = .play_pause, .pressed = true }));
    try testing.expect(!dlg.isOpen());
}

test "ui.ToastQueue auto-dismiss and ui.NotificationTray bounded eviction" {
    var mgr = os.ui.OverlayManager{};
    try testing.expect(mgr.toasts.push("Saved", 1000));
    try testing.expect(mgr.toasts.push("Synced", 500));
    try testing.expectEqualStrings("Saved", mgr.toasts.current().?.message());

    try testing.expect(!mgr.tick(600));
    try testing.expectEqualStrings("Saved", mgr.toasts.current().?.message());
    try testing.expect(mgr.tick(400));
    try testing.expectEqualStrings("Synced", mgr.toasts.current().?.message());
    try testing.expect(mgr.tick(500));
    try testing.expect(mgr.toasts.current() == null);

    // Push past NotificationTray capacity and verify oldest is evicted cleanly.
    var i: u32 = 0;
    while (i < os.ui.modal.MAX_NOTIFICATIONS + 3) : (i += 1) {
        _ = mgr.notifications.push(.settings, "Alert", "Body", i * 100);
    }
    try testing.expectEqual(os.ui.modal.MAX_NOTIFICATIONS, mgr.notifications.items().len);
    try testing.expectEqual(os.ui.modal.MAX_NOTIFICATIONS, mgr.notifications.unreadCount());
    const first_id = mgr.notifications.items()[0].id;
    try testing.expect(mgr.notifications.markRead(first_id));
    try testing.expectEqual(os.ui.modal.MAX_NOTIFICATIONS - 1, mgr.notifications.unreadCount());

    var dirty = os.DirtyTracker.init(1072, 1408, 16);
    var canvas = os.Canvas{ .viewport = os.Rect.init(0, 0, 1072, 1408), .dirty = &dirty };
    const theme = os.ui.Theme.light();
    _ = mgr.notifications.render(&canvas, os.Rect.init(40, 40, 400, 300), &theme);
    try testing.expect(dirty.isDirty());
}

fn wifiPasswordValidator(text: []const u8) bool {
    return text.len >= 8;
}

test "ui.VirtualKeyboard layers, cursor editing, backspace, and input validation" {
    const vp = os.Rect.init(0, 0, 1000, 1400);
    const r = os.ui.VirtualKeyboard.overlayRect(vp);
    const header_h = r.h / 5;
    const keys_y = r.y + header_h;
    const row_h = (r.h - header_h) / 4;

    var kb = os.ui.VirtualKeyboard{};
    kb.openFor("Wi-Fi Password", "abc", .{
        .password_mask = true,
        .validator = wifiPasswordValidator,
    });
    try testing.expect(kb.isOpen());
    try testing.expectEqualStrings("abc", kb.text());

    // Tap Shift (row 2 col 0), then tap 'q' (row 0 col 0) -> inserts 'Q' and auto-unshifts!
    try testing.expectEqual(os.ui.KeyboardEvent.changed, kb.handleTouch(vp, .{
        .action = .tap,
        .x = 10,
        .y = keys_y + row_h * 2 + 10,
    }));
    try testing.expectEqual(os.ui.KeyboardLayer.upper, kb.layer);
    try testing.expectEqual(os.ui.KeyboardEvent.changed, kb.handleTouch(vp, .{
        .action = .tap,
        .x = 10,
        .y = keys_y + 10,
    }));
    try testing.expectEqual(os.ui.KeyboardLayer.lower, kb.layer);
    try testing.expectEqualStrings("abcQ", kb.text());

    // Move cursor left twice, insert 'Z', verify mid-string insertion.
    kb.moveCursorLeft();
    kb.moveCursorLeft();
    try testing.expect(kb.insertChar('Z'));
    try testing.expectEqualStrings("abZcQ", kb.text());

    // Backspace deletes 'Z'.
    try testing.expect(kb.backspace());
    try testing.expectEqualStrings("abcQ", kb.text());

    // Submitting 4 chars fails Wi-Fi validator (>= 8 chars) and keeps keyboard open.
    try testing.expectEqual(os.ui.KeyboardEvent.invalid_input, kb.submit());
    try testing.expect(kb.validation_failed);
    try testing.expect(kb.isOpen());

    // Switch to numbers layer via bottom row band 0, type digits, then submit passes.
    try testing.expectEqual(os.ui.KeyboardEvent.changed, kb.handleTouch(vp, .{
        .action = .tap,
        .x = 20,
        .y = keys_y + row_h * 3 + 10,
    }));
    try testing.expectEqual(os.ui.KeyboardLayer.numbers, kb.layer);
    try testing.expect(kb.insertChar('1'));
    try testing.expect(kb.insertChar('2'));
    try testing.expect(kb.insertChar('3'));
    try testing.expect(kb.insertChar('4'));
    try testing.expectEqual(os.ui.KeyboardEvent.submitted, kb.submit());
    try testing.expect(!kb.isOpen());
    try testing.expectEqual(@as(usize, 8), kb.text().len);

    // Render smoke test.
    kb.openFor("Search", "dune", .{});
    var dirty = os.DirtyTracker.init(1000, 1400, 16);
    var canvas = os.Canvas{ .viewport = vp, .dirty = &dirty };
    const theme = os.ui.Theme.dark();
    try testing.expectEqual(os.RefreshMode.du, kb.render(&canvas, &theme));
    try testing.expect(dirty.isDirty());
}

test "ui.QuickShade sliders, toggles, dismissal, and applyToOs wiring" {
    const vp = os.Rect.init(0, 0, 1072, 1408);
    var shade = os.ui.QuickShade{};
    shade.openShade();
    try testing.expect(shade.isOpen());

    var runtime = os.Os.init(.{});
    defer runtime.deinit();
    var mode: os.ui.ThemeMode = .light;

    const snap = os.ui.ShadeSnapshot{ .warm = 0, .cool = 0, .theme_mode = mode };

    // Drag warm slider to midpoint -> ~127.
    const warm_r = os.ui.QuickShade.warmSliderRect(vp);
    const a_warm = shade.handleTouch(vp, .{
        .action = .move,
        .x = warm_r.x + warm_r.w / 2,
        .y = warm_r.y + warm_r.h / 2,
    }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_warm);
    try testing.expect(runtime.compositor.frontlight.warm >= 125 and runtime.compositor.frontlight.warm <= 129);

    // Tap toggle tiles: Dark mode, Wi-Fi, BT, Audio Route, GC16.
    const row = os.ui.QuickShade.toggleRowRect(vp);
    const tile_w = row.w / 5;
    const ty = row.y + row.h / 2;

    const a_dark = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w / 2, .y = ty }, snap);
    try testing.expectEqual(os.ui.ShadeAction.toggle_dark_mode, a_dark);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_dark);
    try testing.expectEqual(os.ui.ThemeMode.dark, mode);

    const a_wifi = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w + tile_w / 2, .y = ty }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_wifi);
    try testing.expect(runtime.wifi_connected);
    try testing.expectEqual(@as(u8, 0), runtime.wifi_rssi_bars);

    const a_bt = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w * 2 + tile_w / 2, .y = ty }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_bt);
    try testing.expect(runtime.bt_connected);

    const a_route = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w * 3 + tile_w / 2, .y = ty }, snap);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_route);
    try testing.expectEqual(os.OutputRoute.bal_4_4mm, runtime.services.audio.status().route);

    const a_gc16 = shade.handleTouch(vp, .{ .action = .tap, .x = row.x + tile_w * 4 + tile_w / 2, .y = ty }, snap);
    try testing.expectEqual(os.ui.ShadeAction.force_gc16, a_gc16);
    os.ui.QuickShade.applyToOs(&runtime, &mode, a_gc16);
    try testing.expect(runtime.compositor.force_full_refresh);

    // Render shade onto canvas.
    var canvas = runtime.compositor.beginAppCanvas();
    const theme = os.ui.Theme.forMode(mode);
    try testing.expectEqual(os.RefreshMode.du, shade.render(&canvas, &theme, snap));

    // Swipe up dismisses shade.
    try testing.expectEqual(os.ui.ShadeAction.dismissed, shade.handleTouch(vp, .{
        .action = .swipe_up,
        .x = 500,
        .y = 200,
    }, snap));
    try testing.expect(!shade.isOpen());
}
