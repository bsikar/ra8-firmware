//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sample `.fwapp` #1: Calculator (`RA8FW-1807`).
//! Freestanding, zero-heap 4-function integer calculator with touch keypad,
//! negation, backspace, clear, overflow protection, and divide-by-zero guard.

const std = @import("std");
const manifest_mod = @import("../manifest.zig");
const sys = @import("../syscall.zig");
const gfx = @import("../gfx.zig");
const input = @import("../input.zig");

pub const manifest: manifest_mod.AppManifest = .{
    .app_id = "com.ra8.sdk.calculator",
    .display_name = "Calculator",
    .version_major = 1,
    .version_minor = 0,
    .version_patch = 0,
    .capabilities = manifest_mod.Cap.display,
    .stack_size = 4096,
    .ram_cap_bytes = 16 * 1024,
    .flash_cap_bytes = 32 * 1024,
};

comptime {
    manifest.validateComptime();
}

pub const Op = enum(u8) { none, add, sub, mul, div };

pub const Key = enum(u8) {
    c,
    bs,
    neg,
    div,
    d7,
    d8,
    d9,
    mul,
    d4,
    d5,
    d6,
    sub,
    d1,
    d2,
    d3,
    add,
    d0,
    eq,
};

const ButtonDef = struct {
    key: Key,
    label: []const u8,
    col: u16,
    row: u16,
    col_span: u16 = 1,
    accent: bool = false,
};

const buttons = [_]ButtonDef{
    .{ .key = .c, .label = "C", .col = 0, .row = 0 },
    .{ .key = .bs, .label = "<", .col = 1, .row = 0 },
    .{ .key = .neg, .label = "+/-", .col = 2, .row = 0 },
    .{ .key = .div, .label = "/", .col = 3, .row = 0, .accent = true },
    .{ .key = .d7, .label = "7", .col = 0, .row = 1 },
    .{ .key = .d8, .label = "8", .col = 1, .row = 1 },
    .{ .key = .d9, .label = "9", .col = 2, .row = 1 },
    .{ .key = .mul, .label = "*", .col = 3, .row = 1, .accent = true },
    .{ .key = .d4, .label = "4", .col = 0, .row = 2 },
    .{ .key = .d5, .label = "5", .col = 1, .row = 2 },
    .{ .key = .d6, .label = "6", .col = 2, .row = 2 },
    .{ .key = .sub, .label = "-", .col = 3, .row = 2, .accent = true },
    .{ .key = .d1, .label = "1", .col = 0, .row = 3 },
    .{ .key = .d2, .label = "2", .col = 1, .row = 3 },
    .{ .key = .d3, .label = "3", .col = 2, .row = 3 },
    .{ .key = .add, .label = "+", .col = 3, .row = 3, .accent = true },
    .{ .key = .d0, .label = "0", .col = 0, .row = 4, .col_span = 2 },
    .{ .key = .eq, .label = "=", .col = 2, .row = 4, .col_span = 2, .accent = true },
};

/// Pure freestanding Calculator state machine + renderer.
pub const Calculator = struct {
    accumulator: i64 = 0,
    entry: i64 = 0,
    pending_op: Op = .none,
    entering: bool = false,
    err_flag: bool = false,
    gestures: input.GestureDetector = .{},
    dirty: bool = true,

    pub fn reset(self: *Calculator) void {
        self.accumulator = 0;
        self.entry = 0;
        self.pending_op = .none;
        self.entering = false;
        self.err_flag = false;
        self.dirty = true;
    }

    pub fn displayValue(self: *const Calculator) i64 {
        return if (self.entering) self.entry else self.accumulator;
    }

    pub fn pressKey(self: *Calculator, key: Key) void {
        self.dirty = true;
        if (key == .c) {
            self.reset();
            return;
        }
        if (self.err_flag) return;

        switch (key) {
            .d0, .d1, .d2, .d3, .d4, .d5, .d6, .d7, .d8, .d9 => {
                const digit: i64 = switch (key) {
                    .d0 => 0,
                    .d1 => 1,
                    .d2 => 2,
                    .d3 => 3,
                    .d4 => 4,
                    .d5 => 5,
                    .d6 => 6,
                    .d7 => 7,
                    .d8 => 8,
                    .d9 => 9,
                    else => unreachable,
                };
                if (!self.entering) {
                    self.entry = digit;
                    self.entering = true;
                } else {
                    const scaled = std.math.mul(i64, self.entry, 10) catch {
                        self.err_flag = true;
                        return;
                    };
                    self.entry = if (scaled < 0)
                        std.math.sub(i64, scaled, digit) catch {
                            self.err_flag = true;
                            return;
                        }
                    else
                        std.math.add(i64, scaled, digit) catch {
                            self.err_flag = true;
                            return;
                        };
                }
            },
            .bs => {
                if (self.entering) self.entry = @divTrunc(self.entry, 10);
            },
            .neg => {
                if (self.entering) {
                    self.entry = std.math.negate(self.entry) catch {
                        self.err_flag = true;
                        return;
                    };
                } else {
                    self.accumulator = std.math.negate(self.accumulator) catch {
                        self.err_flag = true;
                        return;
                    };
                }
            },
            .add => self.applyPending(.add),
            .sub => self.applyPending(.sub),
            .mul => self.applyPending(.mul),
            .div => self.applyPending(.div),
            .eq => self.applyPending(.none),
            .c => unreachable,
        }
    }

    fn applyPending(self: *Calculator, next_op: Op) void {
        if (self.entering) {
            if (self.pending_op == .none) {
                self.accumulator = self.entry;
            } else {
                self.accumulator = compute(self.accumulator, self.entry, self.pending_op) orelse {
                    self.err_flag = true;
                    self.entering = false;
                    self.pending_op = .none;
                    return;
                };
            }
            self.entry = 0;
            self.entering = false;
        }
        self.pending_op = next_op;
    }

    fn compute(lhs: i64, rhs: i64, op: Op) ?i64 {
        return switch (op) {
            .none => rhs,
            .add => std.math.add(i64, lhs, rhs) catch null,
            .sub => std.math.sub(i64, lhs, rhs) catch null,
            .mul => std.math.mul(i64, lhs, rhs) catch null,
            .div => if (rhs == 0 or (lhs == std.math.minInt(i64) and rhs == -1)) null else @divTrunc(lhs, rhs),
        };
    }

    pub fn buttonRect(width: u16, height: u16, def: ButtonDef) sys.Rect {
        const display_h: u16 = height / 4;
        const grid_h: u16 = height -| display_h;
        const cell_w: u16 = @max(1, width / 4);
        const cell_h: u16 = @max(1, grid_h / 5);
        return .{
            .x = def.col * cell_w + 2,
            .y = display_h + def.row * cell_h + 2,
            .w = def.col_span * cell_w -| 4,
            .h = cell_h -| 4,
        };
    }

    pub fn handleTouch(self: *Calculator, width: u16, height: u16, ev: sys.TouchEvent) void {
        const g = self.gestures.feed(ev) orelse return;
        switch (g) {
            .tap => |pt| {
                for (buttons) |def| {
                    if (input.hitTest(buttonRect(width, height, def), pt.x, pt.y)) {
                        self.pressKey(def.key);
                        break;
                    }
                }
            },
            else => {},
        }
    }

    pub fn render(self: *Calculator, comptime Host: type) sys.Error!void {
        const canvas = try gfx.Canvas(Host).query();
        try canvas.clear(gfx.Color.bg_dark);

        const display_h: u16 = canvas.height / 4;
        try canvas.fillRect(.{ .x = 4, .y = 4, .w = canvas.width -| 8, .h = display_h -| 8 }, gfx.Color.panel);
        try canvas.drawBorder(.{ .x = 4, .y = 4, .w = canvas.width -| 8, .h = display_h -| 8 }, 1, gfx.Color.border);

        var num_buf: [24]u8 = undefined;
        const text = if (self.err_flag)
            "ERR"
        else
            std.fmt.bufPrint(&num_buf, "{d}", .{self.displayValue()}) catch "ERR";
        try canvas.drawText(12, 12, text, 2, gfx.Color.white);

        for (buttons) |def| {
            const rect = buttonRect(canvas.width, canvas.height, def);
            const bg = if (def.accent) gfx.Color.accent else gfx.Color.panel;
            try canvas.drawButton(rect, def.label, bg, gfx.Color.white, 2);
        }
        self.dirty = false;
    }

    pub fn step(self: *Calculator, comptime Host: type) sys.Error!void {
        const info = try Host.screenInfo();
        while (try Host.touchEvent()) |ev| {
            self.handleTouch(info.width, info.height, ev);
        }
        if (self.dirty) try self.render(Host);
    }
};

test "Calculator evaluates arithmetic, negation, backspace, and divide-by-zero" {
    var calc: Calculator = .{};
    calc.pressKey(.d1);
    calc.pressKey(.d2);
    calc.pressKey(.add);
    calc.pressKey(.d3);
    calc.pressKey(.d4);
    calc.pressKey(.bs);
    calc.pressKey(.eq);
    try std.testing.expectEqual(@as(i64, 15), calc.displayValue());

    calc.pressKey(.neg);
    try std.testing.expectEqual(@as(i64, -15), calc.displayValue());

    calc.pressKey(.div);
    calc.pressKey(.d0);
    calc.pressKey(.eq);
    try std.testing.expect(calc.err_flag);

    calc.pressKey(.c);
    try std.testing.expect(!calc.err_flag);
    try std.testing.expectEqual(@as(i64, 0), calc.displayValue());
}
