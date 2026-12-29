//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig fatal error handler unit (zero `export fn`, zero `extern fn`).

const fatal = @import("error_fatal");

pub const LogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
pub const LogValFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;

pub var log_error_hook: ?LogFn = null;
pub var log_error_val_hook: ?LogValFn = null;

const err_label: [*:0]const u8 = "err=";

pub fn fatalError(tag: [*:0]const u8, message: [*:0]const u8, code: u32) noreturn {
    fatal.maskInterrupts();
    if (log_error_hook) |cb| cb(tag, message);
    if (log_error_val_hook) |cb| cb(tag, err_label, code);
    fatal.breakpoint();
    fatal.park();
}

test "host builds are not on target" {
    try std.testing.expect(!fatal.on_target);
}

test "masking interrupts is a no-op off target rather than an illegal instruction" {
    fatal.maskInterrupts();
    fatal.maskInterrupts();
}

test "the breakpoint is a no-op off target rather than an illegal instruction" {
    fatal.breakpoint();
    fatal.breakpoint();
}

test "park never returns" {
    try std.testing.expectEqual(noreturn, @typeInfo(@TypeOf(fatal.park)).@"fn".return_type.?);
}

// ---- sink: the substitution policy --------------------------------------

test "a caller tag is passed through untouched" {
    const given: [*:0]const u8 = "I2C";
    try std.testing.expectEqual(given, sink.tagOr(given));
}

test "a null tag becomes the house tag" {
    try std.testing.expectEqualStrings(
        std.mem.span(sink.substitute.tag),
        std.mem.span(sink.tagOr(null)),
    );
}

test "a caller message is passed through untouched" {
    const given: [*:0]const u8 = "crc mismatch";
    try std.testing.expectEqual(given, sink.messageOr(given));
}

test "a null message becomes the house message" {
    try std.testing.expectEqualStrings(
        std.mem.span(sink.substitute.message),
        std.mem.span(sink.messageOr(null)),
    );
}

test "the substitutes are the strings the C suite asserts on the wire" {
    try std.testing.expectEqualStrings("ERR_SINK", std.mem.span(sink.substitute.tag));
    try std.testing.expectEqualStrings("(no message)", std.mem.span(sink.substitute.message));
}

test "an empty string is a caller value, not an omission" {
    const empty: [*:0]const u8 = "";
    try std.testing.expectEqual(empty, sink.tagOr(empty));
    try std.testing.expectEqual(empty, sink.messageOr(empty));
    try std.testing.expectEqual(@as(usize, 0), std.mem.span(sink.tagOr(empty)).len);
}

const std = @import("std");
const sink = @import("error_sink");
