//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_board_ra8p1` (zero `export fn`, zero
//! `extern fn`). Mirrors the board namespaces exposed by `ra8_board_ek_ra8d2`
//! so firmware apps importing `@import("ra8_board")` stay board-portable.
//! Routes through `compat_exports.bridge` while `build/workspace/ra8_pkgs.zig`
//! keeps `&.{}` imports until W5C wires `ra8_hal` directly.

const impl = @import("ra8_board_ra8p1.zig");
const hooks_mod = @import("internal/hooks.zig");

pub const BoardHooks = hooks_mod.BoardHooks;
pub const identity = @import("internal/identity.zig");
pub const pins = @import("internal/pins.zig");
pub const vocab = @import("internal/vocab.zig");
pub const workloads = @import("internal/workloads.zig");

pub const BoardInfo = impl.BoardInfo;

pub const abi = struct {
    pub const ra8_board_get_info = impl.getInfo;
    pub const ra8_board_led_pin = impl.ledPin;
    pub const ra8_board_led_init = impl.ledInit;
    pub const ra8_board_led_on = impl.ledOn;
    pub const ra8_board_led_off = impl.ledOff;
    pub const ra8_board_led_toggle = impl.ledToggle;
    pub const ra8_board_sw_pin = impl.swPin;
    pub const ra8_board_sw_init = impl.swInit;
    pub const ra8_board_sw_read = impl.swRead;
    pub const ra8_board_sw_attach_irq = impl.swAttachIrq;
    pub const ra8_board_uart_console_init = impl.consoleInit;
    pub const ra8_board_uart_console_write = impl.consoleWrite;
    pub const ra8_board_uart_console_read = impl.consoleRead;
    pub const ra8_board_uart_console_flush = impl.consoleFlush;
    pub fn ra8_board_set_hooks(next: ?*const BoardHooks) void {
        if (next) |ptr| hooks_mod.set(ptr.*) else hooks_mod.reset();
    }
    pub fn ra8_board_get_hooks(out: ?*BoardHooks) void {
        if (out) |ptr| ptr.* = hooks_mod.get();
    }
};

pub const hooks = struct {
    pub fn set(next: BoardHooks) void {
        abi.ra8_board_set_hooks(&next);
    }
    pub fn get() BoardHooks {
        var out: BoardHooks = .{};
        abi.ra8_board_get_hooks(&out);
        return out;
    }
    pub fn reset() void {
        abi.ra8_board_set_hooks(null);
    }
};

pub const info = struct {
    pub const Info = BoardInfo;
    pub fn get(out: *BoardInfo) u16 {
        return abi.ra8_board_get_info(out);
    }
};

pub const leds = struct {
    pub const led1: u8 = 0;
    pub const led2: u8 = 1;
    pub const led3: u8 = 2;
    pub const count: u8 = 3;

    pub fn pin(led: u8, out_pin: *u16) u16 {
        return abi.ra8_board_led_pin(led, out_pin);
    }
    pub fn init(led: u8) u16 {
        return abi.ra8_board_led_init(led);
    }
    pub fn on(led: u8) u16 {
        return abi.ra8_board_led_on(led);
    }
    pub fn off(led: u8) u16 {
        return abi.ra8_board_led_off(led);
    }
    pub fn toggle(led: u8) u16 {
        return abi.ra8_board_led_toggle(led);
    }
};

pub const switches = struct {
    pub const sw1: u8 = 0;
    pub const sw2: u8 = 1;
    pub const count: u8 = 2;

    pub fn pin(sw: u8, out_pin: *u16) u16 {
        return abi.ra8_board_sw_pin(sw, out_pin);
    }
    pub fn init(sw: u8) u16 {
        return abi.ra8_board_sw_init(sw);
    }
    pub fn read(sw: u8, out_pressed: *u8) u16 {
        return abi.ra8_board_sw_read(sw, out_pressed);
    }
    pub fn attachIrq(sw: u8, cb: hooks_mod.IsrHandler, ctx: ?*anyopaque) u16 {
        return abi.ra8_board_sw_attach_irq(sw, cb, ctx);
    }
};

pub const console = struct {
    pub fn init(baud: u32) u16 {
        return abi.ra8_board_uart_console_init(baud);
    }
    pub fn write(data: []const u8) u16 {
        return abi.ra8_board_uart_console_write(data.ptr, data.len);
    }
    pub fn read(out: []u8, out_len: *usize) u16 {
        return abi.ra8_board_uart_console_read(out.ptr, out.len, out_len);
    }
    pub fn flush() u16 {
        return abi.ra8_board_uart_console_flush();
    }
};

test "ra8_board_ra8p1 exposes board namespaces and BoardHooks" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(leds, "init"));
    try std.testing.expect(@hasDecl(switches, "read"));
    try std.testing.expect(@hasDecl(console, "write"));
    try std.testing.expect(@hasDecl(hooks, "set"));
}
