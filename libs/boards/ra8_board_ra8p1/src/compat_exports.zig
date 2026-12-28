//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! COMPAT(W5C): temporary C-ABI export wrappers (`exports`) and zero-import
//! `@extern` bridge (`bridge`) for `ra8_board_ra8p1`.
//!
//! - `exports` is pulled into `libra8_board_ra8p1.a` by `src/root.zig` (with
//!   `-Dabi-prefix=ra8_` or `-Dabi-prefix=ra8p1_test_`).
//! - `bridge` lets `src/zig_api.zig` compile with `&.{}` imports under
//!   `build/workspace/ra8_pkgs.zig` until W5C wires `ra8_hal` directly onto
//!   the `ra8_board_ra8p1` module and deletes this file.

const hooks = @import("internal/hooks.zig");

pub const BoardInfo = extern struct {
    name: [*:0]const u8,
    doc_rev: [*:0]const u8,
    mcu: [*:0]const u8,
};

pub const bridge = struct {
    fn sym(comptime T: type, comptime name: []const u8) *const T {
        return @extern(*const T, .{ .name = name });
    }

    pub fn ra8_board_get_info(out: ?*BoardInfo) u16 {
        return sym(fn (?*BoardInfo) callconv(.c) u16, "ra8_board_get_info")(out);
    }
    pub fn ra8_board_led_pin(led: u8, out_pin: ?*u16) u16 {
        return sym(fn (u8, ?*u16) callconv(.c) u16, "ra8_board_led_pin")(led, out_pin);
    }
    pub fn ra8_board_led_init(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_init")(led);
    }
    pub fn ra8_board_led_on(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_on")(led);
    }
    pub fn ra8_board_led_off(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_off")(led);
    }
    pub fn ra8_board_led_toggle(led: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_led_toggle")(led);
    }
    pub fn ra8_board_sw_pin(sw: u8, out_pin: ?*u16) u16 {
        return sym(fn (u8, ?*u16) callconv(.c) u16, "ra8_board_sw_pin")(sw, out_pin);
    }
    pub fn ra8_board_sw_init(sw: u8) u16 {
        return sym(fn (u8) callconv(.c) u16, "ra8_board_sw_init")(sw);
    }
    pub fn ra8_board_sw_read(sw: u8, out_pressed: ?*u8) u16 {
        return sym(fn (u8, ?*u8) callconv(.c) u16, "ra8_board_sw_read")(sw, out_pressed);
    }
    pub fn ra8_board_sw_attach_irq(sw: u8, cb: hooks.IsrHandler, ctx: ?*anyopaque) u16 {
        return sym(fn (u8, hooks.IsrHandler, ?*anyopaque) callconv(.c) u16, "ra8_board_sw_attach_irq")(sw, cb, ctx);
    }
    pub fn ra8_board_uart_console_init(baud: u32) u16 {
        return sym(fn (u32) callconv(.c) u16, "ra8_board_uart_console_init")(baud);
    }
    pub fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
        return sym(fn (?[*]const u8, usize) callconv(.c) u16, "ra8_board_uart_console_write")(data, len);
    }
    pub fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) u16 {
        return sym(fn (?[*]u8, usize, ?*usize) callconv(.c) u16, "ra8_board_uart_console_read")(out, cap, out_len);
    }
    pub fn ra8_board_uart_console_flush() u16 {
        return sym(fn () callconv(.c) u16, "ra8_board_uart_console_flush")();
    }
    pub fn ra8_board_set_hooks(next: ?*const hooks.BoardHooks) void {
        sym(fn (?*const anyopaque) callconv(.c) void, "ra8_board_set_hooks")(next);
    }
    pub fn ra8_board_get_hooks(out: ?*hooks.BoardHooks) void {
        sym(fn (?*anyopaque) callconv(.c) void, "ra8_board_get_hooks")(out);
    }
};

pub const exports = struct {
    const options = @import("build_config");
    const impl = @import("ra8_board_ra8p1.zig");
    const ErrCode = impl.ErrCode;

    comptime {
        @export(&impl.board_name, .{ .name = options.abi_prefix ++ "board_name", .linkage = .strong });
        @export(&impl.board_doc_rev, .{ .name = options.abi_prefix ++ "board_doc_rev", .linkage = .strong });
        @export(&impl.board_mcu, .{ .name = options.abi_prefix ++ "board_mcu", .linkage = .strong });

        const entries = .{
            .{ "board_get_info", &getInfo },
            .{ "board_led_pin", &ledPin },
            .{ "board_led_init", &ledInit },
            .{ "board_led_on", &ledOn },
            .{ "board_led_off", &ledOff },
            .{ "board_led_toggle", &ledToggle },
            .{ "board_sw_pin", &swPin },
            .{ "board_sw_init", &swInit },
            .{ "board_sw_read", &swRead },
            .{ "board_sw_attach_irq", &swAttachIrq },
            .{ "board_uart_console_init", &consoleInit },
            .{ "board_uart_console_write", &consoleWrite },
            .{ "board_uart_console_read", &consoleRead },
            .{ "board_uart_console_flush", &consoleFlush },
            .{ "board_set_hooks", &setHooksAbi },
            .{ "board_get_hooks", &getHooksAbi },
        };
        for (entries) |entry| {
            @export(entry[1], .{ .name = options.abi_prefix ++ entry[0], .linkage = .strong });
        }
    }

    fn getInfo(out: ?*impl.BoardInfo) callconv(.c) ErrCode {
        return impl.getInfo(out);
    }
    fn ledPin(led: u8, out_pin: ?*u16) callconv(.c) ErrCode {
        return impl.ledPin(led, out_pin);
    }
    fn ledInit(led: u8) callconv(.c) ErrCode {
        return impl.ledInit(led);
    }
    fn ledOn(led: u8) callconv(.c) ErrCode {
        return impl.ledOn(led);
    }
    fn ledOff(led: u8) callconv(.c) ErrCode {
        return impl.ledOff(led);
    }
    fn ledToggle(led: u8) callconv(.c) ErrCode {
        return impl.ledToggle(led);
    }
    fn swPin(sw: u8, out_pin: ?*u16) callconv(.c) ErrCode {
        return impl.swPin(sw, out_pin);
    }
    fn swInit(sw: u8) callconv(.c) ErrCode {
        return impl.swInit(sw);
    }
    fn swRead(sw: u8, out_pressed: ?*u8) callconv(.c) ErrCode {
        return impl.swRead(sw, out_pressed);
    }
    fn swAttachIrq(sw: u8, cb: hooks.IsrHandler, ctx: ?*anyopaque) callconv(.c) ErrCode {
        return impl.swAttachIrq(sw, cb, ctx);
    }
    fn consoleInit(baud: u32) callconv(.c) ErrCode {
        return impl.consoleInit(baud);
    }
    fn consoleWrite(data: ?[*]const u8, len: usize) callconv(.c) ErrCode {
        return impl.consoleWrite(data, len);
    }
    fn consoleRead(out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ErrCode {
        return impl.consoleRead(out, cap, out_len);
    }
    fn consoleFlush() callconv(.c) ErrCode {
        return impl.consoleFlush();
    }
    fn setHooksAbi(next: ?*const anyopaque) callconv(.c) void {
        if (next) |ptr| {
            const typed: *const hooks.BoardHooks = @ptrCast(@alignCast(ptr));
            hooks.set(typed.*);
        } else {
            hooks.reset();
        }
    }
    fn getHooksAbi(out: ?*anyopaque) callconv(.c) void {
        const ptr = out orelse return;
        const dst: *hooks.BoardHooks = @ptrCast(@alignCast(ptr));
        dst.* = hooks.get();
    }
};
