//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! A byte-stream handle bound to the J-Link OB VCOM console.
//!
//! The console is a board singleton, one VCOM bridge on one SCI channel, so
//! its sink state is module-owned rather than caller-supplied. That is what
//! lets the entry point take only a handle. Two handles bound here share these
//! bytes and therefore address the same console, which is intended.

const hal = @import("hal.zig");
const hooks = @import("hooks.zig");
const stream = @import("stream.zig");
const uart_console = @import("uart_console.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
pub const IoStream = stream.IoStream;
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;

/// PD02/PD03 reach SCI8, verified on real EK-RA8D2 v1 silicon.
pub const sci_channel: u8 = 8;

/// Sink state backing every stream handle bound to the board console.
var console_sink: stream.UartState = .{};

fn isConsoleUp() bool {
    if (hooks.get().uart_console_is_up) |cb| return cb();
    return uart_console.isUp();
}

/// Bind `out` to the board console.
///
/// Refuses with `not_initialized` until `ra8_board_uart_console_init` has run,
/// because the sink writes straight at an SCI channel that is not yet up, and
/// with `not_supported` when neither `BoardHooks.uart_stream_init` nor a linked
/// `ra8_io` sink is available.
pub fn bind(out: ?*IoStream) u16 {
    return bindThrough(hal.resolveUartStreamInit(), out);
}

/// `bind` with the sink passed in, so the absent-sink refusal is testable
/// without a second link.
pub fn bindThrough(sink: ?*const hal.UartStreamInit, out: ?*IoStream) u16 {
    const dst = out orelse return Err.null_ptr;
    const init = sink orelse return Err.not_supported;
    if (!isConsoleUp()) return Err.not_initialized;
    return init(dst, &console_sink, sci_channel);
}

test "a null out is refused" {
    installHooks();
    defer console_stream.resetHooks();
    console_up = true;
    try std.testing.expectEqual(console_stream.Err.null_ptr, console_stream.bind(null));
}

const std = @import("std");
const console_stream = @This();

var console_up: bool = true;
var bound_channel: u8 = 0;
var bind_calls: usize = 0;
var bound_state: ?*anyopaque = null;

fn fakeConsoleUp() bool {
    return console_up;
}

fn fakeUartStreamInit(s: *console_stream.IoStream, state: *anyopaque, channel: u8) u16 {
    _ = s;
    bound_state = state;
    bound_channel = channel;
    bind_calls += 1;
    return 0;
}

fn installHooks() void {
    console_stream.setHooks(.{
        .uart_console_is_up = &fakeConsoleUp,
        .uart_stream_init = @ptrCast(&fakeUartStreamInit),
    });
}

test "binding before the console is up is refused" {
    installHooks();
    defer console_stream.resetHooks();
    console_up = false;
    bind_calls = 0;
    var handle: console_stream.IoStream = .{};
    try std.testing.expectEqual(console_stream.Err.not_initialized, console_stream.bind(&handle));
    try std.testing.expectEqual(@as(usize, 0), bind_calls);
}

test "the handle binds to the VCOM channel" {
    installHooks();
    defer console_stream.resetHooks();
    console_up = true;
    var handle: console_stream.IoStream = .{};
    try std.testing.expectEqual(console_stream.Err.ok, console_stream.bind(&handle));
    try std.testing.expectEqual(@as(u8, 8), bound_channel);
    try std.testing.expectEqual(console_stream.sci_channel, bound_channel);
}

test "an app without ra8_io gets a refusal, not a link error" {
    installHooks();
    defer console_stream.resetHooks();
    console_up = true;
    bind_calls = 0;
    var handle: console_stream.IoStream = .{};
    try std.testing.expectEqual(
        console_stream.Err.not_supported,
        console_stream.bindThrough(null, &handle),
    );
    try std.testing.expectEqual(@as(usize, 0), bind_calls);
}

test "a null out is refused before the sink is even looked at" {
    installHooks();
    defer console_stream.resetHooks();
    try std.testing.expectEqual(
        console_stream.Err.null_ptr,
        console_stream.bindThrough(null, null),
    );
}

test "two handles share one module-owned sink" {
    installHooks();
    defer console_stream.resetHooks();
    console_up = true;
    var first: console_stream.IoStream = .{};
    var second: console_stream.IoStream = .{};
    _ = console_stream.bind(&first);
    const first_state = bound_state;
    _ = console_stream.bind(&second);
    try std.testing.expectEqual(first_state, bound_state);
}
