//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The console stream handle. The behaviour worth pinning is the refusal:
//! the sink writes straight at an SCI channel, so binding before the console
//! is up has to fail rather than hand back a handle onto a dead channel.

const std = @import("std");
const console_stream = @import("console_stream");

var console_up: bool = true;
var bound_channel: u8 = 0;
var bind_calls: usize = 0;
var bound_state: ?*anyopaque = null;

fn fakeConsoleUp() callconv(.c) bool {
    return console_up;
}

fn fakeUartStreamInit(s: *console_stream.IoStream, state: *anyopaque, channel: u8) callconv(.c) u16 {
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

test "a null out is refused" {
    installHooks();
    defer console_stream.resetHooks();
    console_up = true;
    try std.testing.expectEqual(console_stream.Err.null_ptr, console_stream.bind(null));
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
