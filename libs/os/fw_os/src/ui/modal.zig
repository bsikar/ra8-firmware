//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-blocking modal dialogs (alert / confirm / choice), auto-dismiss toast
//! queue, notification tray, and combined `OverlayManager` (zero heap).

const std = @import("std");
const types = @import("../types.zig");
const canvas_mod = @import("../canvas.zig");
const theme_mod = @import("theme.zig");

const Rect = types.Rect;
const RefreshMode = types.RefreshMode;
const TouchEvent = types.TouchEvent;
const ButtonEvent = types.ButtonEvent;
const IconId = types.IconId;
const Canvas = canvas_mod.Canvas;
const Theme = theme_mod.Theme;

pub const MAX_CHOICES: usize = 4;
pub const MAX_TOASTS: usize = 8;
pub const MAX_NOTIFICATIONS: usize = 16;

pub const ModalKind = enum(u8) {
    alert = 0,
    confirm = 1,
    choice = 2,
};

pub const ModalResult = union(enum) {
    none,
    ok,
    cancel,
    choice: u8,
};

pub const ModalDialog = struct {
    open: bool = false,
    kind: ModalKind = .alert,
    title_buf: [40]u8 = @splat(0),
    title_len: u8 = 0,
    body_buf: [128]u8 = @splat(0),
    body_len: u8 = 0,
    choices_buf: [MAX_CHOICES][32]u8 = @splat(@splat(0)),
    choices_len: [MAX_CHOICES]u8 = @splat(0),
    choice_count: u8 = 0,
    selected_idx: u8 = 0,

    pub fn isOpen(self: *const ModalDialog) bool {
        return self.open;
    }

    pub fn title(self: *const ModalDialog) []const u8 {
        return self.title_buf[0..self.title_len];
    }

    pub fn body(self: *const ModalDialog) []const u8 {
        return self.body_buf[0..self.body_len];
    }

    pub fn choiceLabel(self: *const ModalDialog, idx: usize) []const u8 {
        if (idx >= self.choice_count) return "";
        return self.choices_buf[idx][0..self.choices_len[idx]];
    }

    pub fn openAlert(self: *ModalDialog, title_str: []const u8, body_str: []const u8) void {
        self.* = .{ .open = true, .kind = .alert };
        self.setTitleBody(title_str, body_str);
    }

    pub fn openConfirm(self: *ModalDialog, title_str: []const u8, body_str: []const u8) void {
        self.* = .{ .open = true, .kind = .confirm };
        self.setTitleBody(title_str, body_str);
    }

    pub fn openChoice(
        self: *ModalDialog,
        title_str: []const u8,
        body_str: []const u8,
        options: []const []const u8,
    ) void {
        self.* = .{ .open = true, .kind = .choice };
        self.setTitleBody(title_str, body_str);
        const count = @min(options.len, MAX_CHOICES);
        self.choice_count = @intCast(count);
        for (options[0..count], 0..) |opt, i| {
            const n = @min(opt.len, self.choices_buf[i].len);
            @memcpy(self.choices_buf[i][0..n], opt[0..n]);
            self.choices_len[i] = @intCast(n);
        }
    }

    pub fn dismiss(self: *ModalDialog) void {
        self.open = false;
    }

    pub fn dialogRect(viewport: Rect) Rect {
        const w: u16 = @min(@as(u16, 640), viewport.w -| 40);
        const h: u16 = @min(@as(u16, 420), viewport.h -| 40);
        const x: u16 = (viewport.w -| w) / 2;
        const y: u16 = (viewport.h -| h) / 2;
        return Rect.init(x, y, w, h);
    }

    pub fn handleTouch(self: *ModalDialog, viewport: Rect, touch: TouchEvent) ModalResult {
        if (!self.open) return .none;
        if (touch.action != .tap and touch.action != .up) return .none;

        const box = dialogRect(viewport);
        if (!box.contains(touch.x, touch.y)) {
            if (self.kind != .alert) {
                self.open = false;
                return .cancel;
            }
            return .none;
        }

        switch (self.kind) {
            .alert => {
                const btn_y = (box.y +| box.h) -| 72;
                if (touch.y >= btn_y) {
                    self.open = false;
                    return .ok;
                }
            },
            .confirm => {
                const btn_y = (box.y +| box.h) -| 72;
                if (touch.y >= btn_y) {
                    self.open = false;
                    const mid = box.x +| (box.w / 2);
                    return if (touch.x < mid) .cancel else .ok;
                }
            },
            .choice => {
                if (self.choice_count == 0) return .none;
                const list_top = box.y +| 110;
                const list_h = box.h -| 130;
                const row_h: u16 = @max(@as(u16, 24), list_h / self.choice_count);
                if (touch.y >= list_top) {
                    const idx: u16 = (touch.y - list_top) / row_h;
                    if (idx < self.choice_count) {
                        self.selected_idx = @intCast(idx);
                        self.open = false;
                        return .{ .choice = @intCast(idx) };
                    }
                }
            },
        }
        return .none;
    }

    pub fn handleButton(self: *ModalDialog, btn: ButtonEvent) ModalResult {
        if (!self.open or !btn.pressed) return .none;
        switch (btn.button) {
            .back => {
                self.open = false;
                return .cancel;
            },
            .page_next, .volume_down => {
                if (self.kind == .choice and self.choice_count > 0) {
                    self.selected_idx = (self.selected_idx + 1) % self.choice_count;
                }
                return .none;
            },
            .page_prev, .volume_up => {
                if (self.kind == .choice and self.choice_count > 0) {
                    self.selected_idx = if (self.selected_idx == 0)
                        self.choice_count - 1
                    else
                        self.selected_idx - 1;
                }
                return .none;
            },
            .play_pause, .home => {
                self.open = false;
                return switch (self.kind) {
                    .alert, .confirm => .ok,
                    .choice => .{ .choice = self.selected_idx },
                };
            },
            else => return .none,
        }
    }

    pub fn render(self: *const ModalDialog, canvas: *Canvas, theme: *const Theme) RefreshMode {
        if (!self.open) return .none;
        const box = dialogRect(canvas.bounds());
        canvas.fillRect(box, theme.surface);
        canvas.strokeRect(box, 3, theme.border);
        theme.drawText(canvas, box.x +| 20, box.y +| 18, self.title(), theme.fg, 20);
        canvas.drawHLine(box.x +| 12, box.y +| 52, box.w -| 24, theme.border);
        theme.drawText(canvas, box.x +| 20, box.y +| 68, self.body(), theme.fg, 16);

        switch (self.kind) {
            .alert => {
                const btn = Rect.init(box.x +| 20, (box.y +| box.h) -| 64, box.w -| 40, 44);
                canvas.fillRect(btn, theme.highlight_bg);
                theme.drawText(canvas, btn.x +| 20, btn.y +| 12, "OK", theme.highlight_fg, 16);
            },
            .confirm => {
                const half = (box.w -| 60) / 2;
                const y = (box.y +| box.h) -| 64;
                const cancel_r = Rect.init(box.x +| 20, y, half, 44);
                const ok_r = Rect.init(box.x +| 40 +| half, y, half, 44);
                canvas.strokeRect(cancel_r, 2, theme.border);
                theme.drawText(canvas, cancel_r.x +| 14, cancel_r.y +| 12, "CANCEL", theme.fg, 16);
                canvas.fillRect(ok_r, theme.highlight_bg);
                theme.drawText(canvas, ok_r.x +| 14, ok_r.y +| 12, "CONFIRM", theme.highlight_fg, 16);
            },
            .choice => {
                if (self.choice_count > 0) {
                    const list_top = box.y +| 110;
                    const list_h = box.h -| 130;
                    const row_h: u16 = @max(@as(u16, 24), list_h / self.choice_count);
                    var i: u8 = 0;
                    while (i < self.choice_count) : (i += 1) {
                        const ry = list_top +| (@as(u16, i) *| row_h);
                        const row_r = Rect.init(box.x +| 20, ry, box.w -| 40, row_h -| 6);
                        if (i == self.selected_idx) {
                            canvas.fillRect(row_r, theme.highlight_bg);
                            theme.drawText(canvas, row_r.x + 12, row_r.y + 8, self.choiceLabel(i), theme.highlight_fg, 16);
                        } else {
                            canvas.strokeRect(row_r, 1, theme.border);
                            theme.drawText(canvas, row_r.x + 12, row_r.y + 8, self.choiceLabel(i), theme.fg, 16);
                        }
                    }
                }
            },
        }
        return .du;
    }

    fn setTitleBody(self: *ModalDialog, title_str: []const u8, body_str: []const u8) void {
        const tn = @min(title_str.len, self.title_buf.len);
        @memcpy(self.title_buf[0..tn], title_str[0..tn]);
        self.title_len = @intCast(tn);
        const bn = @min(body_str.len, self.body_buf.len);
        @memcpy(self.body_buf[0..bn], body_str[0..bn]);
        self.body_len = @intCast(bn);
    }
};

pub const Toast = struct {
    msg_buf: [64]u8 = @splat(0),
    msg_len: u8 = 0,
    duration_ms: u32 = 2500,
    elapsed_ms: u32 = 0,

    pub fn message(self: *const Toast) []const u8 {
        return self.msg_buf[0..self.msg_len];
    }
};

/// Bounded FIFO auto-dismiss toast queue.
pub const ToastQueue = struct {
    items: [MAX_TOASTS]Toast = @splat(.{}),
    head: usize = 0,
    tail: usize = 0,
    count: usize = 0,

    pub fn push(self: *ToastQueue, msg: []const u8, duration_ms: u32) bool {
        if (self.count >= self.items.len) return false;
        var t = Toast{ .duration_ms = @max(@as(u32, 200), duration_ms) };
        const n = @min(msg.len, t.msg_buf.len);
        @memcpy(t.msg_buf[0..n], msg[0..n]);
        t.msg_len = @intCast(n);
        self.items[self.tail] = t;
        self.tail = (self.tail + 1) % self.items.len;
        self.count += 1;
        return true;
    }

    pub fn current(self: *const ToastQueue) ?*const Toast {
        if (self.count == 0) return null;
        return &self.items[self.head];
    }

    pub fn dismissCurrent(self: *ToastQueue) void {
        if (self.count == 0) return;
        self.head = (self.head + 1) % self.items.len;
        self.count -= 1;
    }

    /// Advance active toast timer; returns `true` when the displayed toast changes.
    pub fn tick(self: *ToastQueue, dt_ms: u32) bool {
        if (self.count == 0) return false;
        const active = &self.items[self.head];
        active.elapsed_ms +|= dt_ms;
        if (active.elapsed_ms >= active.duration_ms) {
            self.dismissCurrent();
            return true;
        }
        return false;
    }

    pub fn render(self: *const ToastQueue, canvas: *Canvas, theme: *const Theme) RefreshMode {
        const toast = self.current() orelse return .none;
        const b = canvas.bounds();
        const w: u16 = @min(@as(u16, 560), b.w -| 32);
        const h: u16 = 48;
        const r = Rect.init((b.w -| w) / 2, b.h -| (h + 24), w, h);
        canvas.fillRect(r, theme.highlight_bg);
        canvas.strokeRect(r, 2, theme.border);
        theme.drawText(canvas, r.x + 16, r.y + 14, toast.message(), theme.highlight_fg, 16);
        return .du;
    }
};

pub const Notification = struct {
    id: u32 = 0,
    icon: IconId = .none,
    title_buf: [32]u8 = @splat(0),
    title_len: u8 = 0,
    body_buf: [80]u8 = @splat(0),
    body_len: u8 = 0,
    timestamp_ms: u64 = 0,
    unread: bool = true,

    pub fn title(self: *const Notification) []const u8 {
        return self.title_buf[0..self.title_len];
    }

    pub fn body(self: *const Notification) []const u8 {
        return self.body_buf[0..self.body_len];
    }
};

/// Bounded notification tray (drops oldest entry when full).
pub const NotificationTray = struct {
    entries: [MAX_NOTIFICATIONS]Notification = @splat(.{}),
    count: usize = 0,
    next_id: u32 = 1,

    pub fn push(
        self: *NotificationTray,
        icon: IconId,
        title_str: []const u8,
        body_str: []const u8,
        timestamp_ms: u64,
    ) u32 {
        if (self.count == self.entries.len) {
            var i: usize = 1;
            while (i < self.count) : (i += 1) {
                self.entries[i - 1] = self.entries[i];
            }
            self.count -= 1;
        }
        var n = Notification{
            .id = self.next_id,
            .icon = icon,
            .timestamp_ms = timestamp_ms,
            .unread = true,
        };
        self.next_id += 1;
        const tn = @min(title_str.len, n.title_buf.len);
        @memcpy(n.title_buf[0..tn], title_str[0..tn]);
        n.title_len = @intCast(tn);
        const bn = @min(body_str.len, n.body_buf.len);
        @memcpy(n.body_buf[0..bn], body_str[0..bn]);
        n.body_len = @intCast(bn);

        self.entries[self.count] = n;
        self.count += 1;
        return n.id;
    }

    pub fn items(self: *const NotificationTray) []const Notification {
        return self.entries[0..self.count];
    }

    pub fn unreadCount(self: *const NotificationTray) usize {
        var c: usize = 0;
        for (self.entries[0..self.count]) |n| {
            if (n.unread) c += 1;
        }
        return c;
    }

    pub fn markRead(self: *NotificationTray, id: u32) bool {
        for (self.entries[0..self.count]) |*n| {
            if (n.id == id) {
                n.unread = false;
                return true;
            }
        }
        return false;
    }

    pub fn markAllRead(self: *NotificationTray) void {
        for (self.entries[0..self.count]) |*n| {
            n.unread = false;
        }
    }

    pub fn clearAll(self: *NotificationTray) void {
        self.count = 0;
    }

    pub fn render(self: *const NotificationTray, canvas: *Canvas, rect: Rect, theme: *const Theme) RefreshMode {
        if (rect.isEmpty()) return .none;
        canvas.fillRect(rect, theme.surface);
        canvas.strokeRect(rect, 2, theme.border);
        theme.drawText(canvas, rect.x + 12, rect.y + 10, "NOTIFICATIONS", theme.fg, 16);
        if (self.count == 0) {
            theme.drawText(canvas, rect.x + 12, rect.y + 42, "NO NEW ALERTS", theme.muted, 14);
            return .du;
        }
        var y: u16 = rect.y + 40;
        var idx = self.count;
        while (idx > 0 and y + 40 <= rect.y + rect.h) {
            idx -= 1;
            const n = &self.entries[idx];
            theme.drawText(canvas, rect.x + 12, y, n.title(), if (n.unread) theme.fg else theme.muted, 14);
            theme.drawText(canvas, rect.x + 12, y + 18, n.body(), theme.muted, 12);
            y += 42;
        }
        return .du;
    }
};

/// Unified overlay coordinator combining modals, toasts, and notifications.
pub const OverlayManager = struct {
    modal: ModalDialog = .{},
    toasts: ToastQueue = .{},
    notifications: NotificationTray = .{},

    pub fn hasBlockingModal(self: *const OverlayManager) bool {
        return self.modal.isOpen();
    }

    pub fn tick(self: *OverlayManager, dt_ms: u32) bool {
        return self.toasts.tick(dt_ms);
    }

    pub fn render(self: *const OverlayManager, canvas: *Canvas, theme: *const Theme) RefreshMode {
        var mode: RefreshMode = .none;
        if (self.toasts.current() != null) {
            mode = RefreshMode.merge(mode, self.toasts.render(canvas, theme));
        }
        if (self.modal.isOpen()) {
            mode = RefreshMode.merge(mode, self.modal.render(canvas, theme));
        }
        return mode;
    }
};

test "ModalDialog handleTouch handles large u16 viewports cleanly" {
    var dlg = ModalDialog{};
    dlg.openConfirm("Confirm", "Proceed?");
    const vp = Rect.init(0, 0, 65_500, 65_500);
    const box = ModalDialog.dialogRect(vp);
    const res = dlg.handleTouch(vp, .{ .action = .tap, .x = box.x + 10, .y = box.y + box.h - 10 });
    try std.testing.expectEqual(ModalResult.cancel, res);
}

const testing = std.testing;
const os = @import("../fw_os.zig");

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
