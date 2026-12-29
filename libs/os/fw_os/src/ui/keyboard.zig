//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Touch-friendly virtual keyboard overlay (lowercase, uppercase, numbers,
//! symbols, cursor navigation, backspace, input validation hook) for Wi-Fi
//! passwords, search bars, and annotations.

const std = @import("std");
const types = @import("../types.zig");
const canvas_mod = @import("../canvas.zig");
const theme_mod = @import("theme.zig");

const Rect = types.Rect;
const RefreshMode = types.RefreshMode;
const TouchEvent = types.TouchEvent;
const ButtonEvent = types.ButtonEvent;
const Canvas = canvas_mod.Canvas;
const Theme = theme_mod.Theme;

pub const MAX_INPUT_LEN: usize = 128;

pub const KeyboardLayer = enum(u8) {
    lower = 0,
    upper = 1,
    numbers = 2,
    symbols = 3,
};

pub const InputValidatorFn = *const fn (text: []const u8) bool;

pub const KeyboardEvent = union(enum) {
    none,
    changed,
    invalid_input,
    submitted,
    cancelled,
};

const ROW0_LOWER = "qwertyuiop";
const ROW1_LOWER = "asdfghjkl";
const ROW2_LOWER = "zxcvbnm";

const ROW0_UPPER = "QWERTYUIOP";
const ROW1_UPPER = "ASDFGHJKL";
const ROW2_UPPER = "ZXCVBNM";

const ROW0_NUMS = "1234567890";
const ROW1_NUMS = "-/:;()$&@";
const ROW2_NUMS = ".,?!'\"_";

const ROW0_SYMS = "[]{}#%^*+=";
const ROW1_SYMS = "_\\|~<>`^!";
const ROW2_SYMS = ".,?!'\"/";

pub const VirtualKeyboard = struct {
    open: bool = false,
    layer: KeyboardLayer = .lower,
    caps_lock: bool = false,
    password_mask: bool = false,
    buf: [MAX_INPUT_LEN]u8 = @splat(0),
    len: usize = 0,
    cursor: usize = 0,
    max_len: usize = MAX_INPUT_LEN,
    prompt_buf: [32]u8 = @splat(0),
    prompt_len: u8 = 0,
    validator: ?InputValidatorFn = null,
    validation_failed: bool = false,

    pub fn openFor(
        self: *VirtualKeyboard,
        prompt_str: []const u8,
        initial: []const u8,
        opts: struct {
            max_len: usize = MAX_INPUT_LEN,
            password_mask: bool = false,
            validator: ?InputValidatorFn = null,
        },
    ) void {
        self.* = .{
            .open = true,
            .layer = .lower,
            .password_mask = opts.password_mask,
            .max_len = @min(opts.max_len, MAX_INPUT_LEN),
            .validator = opts.validator,
        };
        const pn = @min(prompt_str.len, self.prompt_buf.len);
        @memcpy(self.prompt_buf[0..pn], prompt_str[0..pn]);
        self.prompt_len = @intCast(pn);

        const init_n = @min(initial.len, self.max_len);
        @memcpy(self.buf[0..init_n], initial[0..init_n]);
        self.len = init_n;
        self.cursor = init_n;
    }

    pub fn close(self: *VirtualKeyboard) void {
        self.open = false;
    }

    pub fn isOpen(self: *const VirtualKeyboard) bool {
        return self.open;
    }

    pub fn text(self: *const VirtualKeyboard) []const u8 {
        return self.buf[0..self.len];
    }

    pub fn prompt(self: *const VirtualKeyboard) []const u8 {
        return self.prompt_buf[0..self.prompt_len];
    }

    pub fn overlayRect(viewport: Rect) Rect {
        const h: u16 = @intCast(@min(@as(u32, 420), (@as(u32, viewport.h) * 2) / 3));
        return Rect.init(0, viewport.h -| h, viewport.w, h);
    }

    pub fn insertChar(self: *VirtualKeyboard, ch: u8) bool {
        const limit = @min(self.max_len, MAX_INPUT_LEN);
        if (self.len >= limit) return false;
        if (self.cursor > self.len) self.cursor = self.len;
        var i = self.len;
        while (i > self.cursor) : (i -= 1) {
            self.buf[i] = self.buf[i - 1];
        }
        self.buf[self.cursor] = ch;
        self.len += 1;
        self.cursor += 1;
        self.validation_failed = false;
        if (self.layer == .upper and !self.caps_lock) {
            self.layer = .lower;
        }
        return true;
    }

    pub fn backspace(self: *VirtualKeyboard) bool {
        if (self.cursor == 0 or self.len == 0) return false;
        var i = self.cursor - 1;
        while (i + 1 < self.len) : (i += 1) {
            self.buf[i] = self.buf[i + 1];
        }
        self.len -= 1;
        self.cursor -= 1;
        self.validation_failed = false;
        return true;
    }

    pub fn moveCursorLeft(self: *VirtualKeyboard) void {
        if (self.cursor > 0) self.cursor -= 1;
    }

    pub fn moveCursorRight(self: *VirtualKeyboard) void {
        if (self.cursor < self.len) self.cursor += 1;
    }

    pub fn clear(self: *VirtualKeyboard) void {
        self.len = 0;
        self.cursor = 0;
        self.validation_failed = false;
    }

    pub fn submit(self: *VirtualKeyboard) KeyboardEvent {
        if (self.validator) |validate| {
            if (!validate(self.text())) {
                self.validation_failed = true;
                return .invalid_input;
            }
        }
        self.validation_failed = false;
        self.open = false;
        return .submitted;
    }

    pub fn handleButton(self: *VirtualKeyboard, btn: ButtonEvent) KeyboardEvent {
        if (!self.open or !btn.pressed) return .none;
        return switch (btn.button) {
            .back => blk: {
                self.open = false;
                break :blk .cancelled;
            },
            .page_prev => blk: {
                self.moveCursorLeft();
                break :blk .changed;
            },
            .page_next => blk: {
                self.moveCursorRight();
                break :blk .changed;
            },
            else => .none,
        };
    }

    /// Touch hit-testing across the 5 keyboard bands (header + 4 key rows).
    pub fn handleTouch(self: *VirtualKeyboard, viewport: Rect, touch: TouchEvent) KeyboardEvent {
        if (!self.open) return .none;
        if (touch.action != .tap and touch.action != .up) return .none;

        const r = overlayRect(viewport);
        if (!r.contains(touch.x, touch.y)) return .none;

        const header_h: u16 = r.h / 5;
        if (touch.y < r.y + header_h) {
            // Header right corner clears text.
            if (@as(u32, touch.x) >= @as(u32, r.x) + (@as(u32, r.w) * 4) / 5) {
                self.clear();
                return .changed;
            }
            return .none;
        }

        const keys_y = r.y + header_h;
        const row_h: u16 = @max(@as(u16, 1), (r.h -| header_h) / 4);
        const row_idx: usize = @min(@as(usize, 3), @as(usize, (touch.y - keys_y) / row_h));
        const rel_x = touch.x - r.x;

        switch (row_idx) {
            0 => {
                const chars = self.row0();
                const col = keyCol(rel_x, r.w, chars.len);
                _ = self.insertChar(chars[col]);
                return .changed;
            },
            1 => {
                const chars = self.row1();
                const col = keyCol(rel_x, r.w, chars.len);
                _ = self.insertChar(chars[col]);
                return .changed;
            },
            2 => {
                // [SHIFT/SYM] + 7 chars + [BKSP] = 9 slots.
                const chars = self.row2();
                const slots = chars.len + 2;
                const col = keyCol(rel_x, r.w, slots);
                if (col == 0) {
                    self.toggleShiftOrSymbols();
                    return .changed;
                }
                if (col == slots - 1) {
                    _ = self.backspace();
                    return .changed;
                }
                _ = self.insertChar(chars[col - 1]);
                return .changed;
            },
            else => {
                // Bottom action row: [123/ABC] [<] [SPACE (2x)] [>] [CANCEL] [DONE] -> 7 equal bands.
                const band = keyCol(rel_x, r.w, 7);
                return switch (band) {
                    0 => blk: {
                        self.layer = if (self.layer == .numbers or self.layer == .symbols) .lower else .numbers;
                        break :blk .changed;
                    },
                    1 => blk: {
                        self.moveCursorLeft();
                        break :blk .changed;
                    },
                    2, 3 => blk: {
                        _ = self.insertChar(' ');
                        break :blk .changed;
                    },
                    4 => blk: {
                        self.moveCursorRight();
                        break :blk .changed;
                    },
                    5 => blk: {
                        self.open = false;
                        break :blk .cancelled;
                    },
                    else => self.submit(),
                };
            },
        }
    }

    pub fn render(self: *const VirtualKeyboard, canvas: *Canvas, theme: *const Theme) RefreshMode {
        if (!self.open) return .none;
        const r = overlayRect(canvas.bounds());
        canvas.fillRect(r, theme.surface);
        canvas.drawHLine(r.x, r.y, r.w, theme.border);

        const header_h: u16 = r.h / 5;
        // Input box header
        const input_box = Rect.init(r.x + 12, r.y + 8, r.w -| 24, header_h -| 16);
        canvas.fillRect(input_box, theme.bg);
        canvas.strokeRect(input_box, 2, theme.border);

        var preview_buf: [MAX_INPUT_LEN + 2]u8 = undefined;
        const preview = self.formatPreview(&preview_buf);
        theme.drawText(canvas, input_box.x + 10, input_box.y + 10, preview, theme.fg, 16);
        if (self.validation_failed) {
            theme.drawText(canvas, input_box.x + input_box.w -| 120, input_box.y + 10, "INVALID", theme.fg, 14);
        }

        const keys_y = r.y + header_h;
        const row_h: u16 = @max(@as(u16, 1), (r.h -| header_h) / 4);
        self.renderCharRow(canvas, theme, r.x, keys_y, r.w, row_h, self.row0());
        self.renderCharRow(canvas, theme, r.x, keys_y + row_h, r.w, row_h, self.row1());

        // Row 2: shift + row2 + backspace
        const r2 = self.row2();
        const slots = r2.len + 2;
        const cell_w: u16 = @max(@as(u16, 8), r.w / @as(u16, @intCast(slots)));
        const y2 = keys_y + row_h * 2;
        drawKeyBox(canvas, theme, Rect.init(r.x + 2, y2 + 2, cell_w -| 4, row_h -| 4), "SHF", false);
        for (r2, 0..) |ch, i| {
            var ch_arr = [1]u8{ch};
            const kx = r.x +| (@as(u16, @intCast(i + 1)) *| cell_w);
            drawKeyBox(canvas, theme, Rect.init(kx +| 2, y2 +| 2, cell_w -| 4, row_h -| 4), &ch_arr, false);
        }
        drawKeyBox(
            canvas,
            theme,
            Rect.init(r.x +| (@as(u16, @intCast(slots - 1)) *| cell_w) +| 2, y2 +| 2, cell_w -| 4, row_h -| 4),
            "DEL",
            false,
        );

        // Row 3: bottom control row
        const y3 = keys_y + row_h * 3;
        const bw: u16 = @max(@as(u16, 8), r.w / 7);
        drawKeyBox(canvas, theme, Rect.init(r.x + 2, y3 + 2, bw -| 4, row_h -| 4), "123", false);
        drawKeyBox(canvas, theme, Rect.init(r.x + bw + 2, y3 + 2, bw -| 4, row_h -| 4), "<", false);
        drawKeyBox(canvas, theme, Rect.init(r.x + bw * 2 + 2, y3 + 2, bw * 2 -| 4, row_h -| 4), "SPACE", false);
        drawKeyBox(canvas, theme, Rect.init(r.x + bw * 4 + 2, y3 + 2, bw -| 4, row_h -| 4), ">", false);
        drawKeyBox(canvas, theme, Rect.init(r.x + bw * 5 + 2, y3 + 2, bw -| 4, row_h -| 4), "ESC", false);
        drawKeyBox(canvas, theme, Rect.init(r.x + bw * 6 + 2, y3 + 2, bw -| 4, row_h -| 4), "OK", true);

        return .du;
    }

    fn toggleShiftOrSymbols(self: *VirtualKeyboard) void {
        switch (self.layer) {
            .lower => self.layer = .upper,
            .upper => {
                if (!self.caps_lock) {
                    self.caps_lock = true;
                } else {
                    self.caps_lock = false;
                    self.layer = .lower;
                }
            },
            .numbers => self.layer = .symbols,
            .symbols => self.layer = .numbers,
        }
    }

    fn row0(self: *const VirtualKeyboard) []const u8 {
        return switch (self.layer) {
            .lower => ROW0_LOWER,
            .upper => ROW0_UPPER,
            .numbers => ROW0_NUMS,
            .symbols => ROW0_SYMS,
        };
    }

    fn row1(self: *const VirtualKeyboard) []const u8 {
        return switch (self.layer) {
            .lower => ROW1_LOWER,
            .upper => ROW1_UPPER,
            .numbers => ROW1_NUMS,
            .symbols => ROW1_SYMS,
        };
    }

    fn row2(self: *const VirtualKeyboard) []const u8 {
        return switch (self.layer) {
            .lower => ROW2_LOWER,
            .upper => ROW2_UPPER,
            .numbers => ROW2_NUMS,
            .symbols => ROW2_SYMS,
        };
    }

    fn formatPreview(self: *const VirtualKeyboard, out: []u8) []const u8 {
        var pos: usize = 0;
        var i: usize = 0;
        while (i <= self.len and pos < out.len) : (i += 1) {
            if (i == self.cursor) {
                out[pos] = '|';
                pos += 1;
            }
            if (i < self.len and pos < out.len) {
                out[pos] = if (self.password_mask) '*' else self.buf[i];
                pos += 1;
            }
        }
        return out[0..pos];
    }

    fn renderCharRow(
        _: *const VirtualKeyboard,
        canvas: *Canvas,
        theme: *const Theme,
        x0: u16,
        y: u16,
        w: u16,
        h: u16,
        chars: []const u8,
    ) void {
        if (chars.len == 0) return;
        const cw: u16 = @max(@as(u16, 8), w / @as(u16, @intCast(chars.len)));
        for (chars, 0..) |ch, i| {
            var ch_arr = [1]u8{ch};
            const kx = x0 +| (@as(u16, @intCast(i)) *| cw);
            drawKeyBox(canvas, theme, Rect.init(kx +| 2, y +| 2, cw -| 4, h -| 4), &ch_arr, false);
        }
    }
};

fn keyCol(rel_x: u16, total_w: u16, count: usize) usize {
    if (count <= 1 or total_w == 0) return 0;
    const idx = (@as(usize, rel_x) * count) / @as(usize, total_w);
    return @min(idx, count - 1);
}

fn drawKeyBox(canvas: *Canvas, theme: *const Theme, rect: Rect, label: []const u8, accent: bool) void {
    canvas.fillRect(rect, if (accent) theme.highlight_bg else theme.bg);
    canvas.strokeRect(rect, 1, theme.border);
    theme.drawText(
        canvas,
        rect.x + 6,
        rect.y + (rect.h / 3),
        label,
        if (accent) theme.highlight_fg else theme.fg,
        14,
    );
}

test "VirtualKeyboard overlayRect and handleTouch handle huge u16 viewports without overflow" {
    const vp = Rect.init(0, 0, 50_000, 50_000);
    const r = VirtualKeyboard.overlayRect(vp);
    try std.testing.expectEqual(@as(u16, 420), r.h);
    var kb = VirtualKeyboard{};
    kb.openFor("Test", "abc", .{ .max_len = 64 });
    const ev = kb.handleTouch(vp, .{ .action = .tap, .x = 45_000, .y = r.y + 10 });
    try std.testing.expectEqual(KeyboardEvent.changed, ev);
    try std.testing.expectEqualStrings("", kb.text());
}

const testing = std.testing;
const os = @import("../fw_os.zig");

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
