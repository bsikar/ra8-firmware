//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig log unit (zero `export fn`, zero `extern fn`, zero `@export`).

const std = @import("std");

const itm = @import("log_itm");
const line = @import("log_line");
const err_names = @import("log_err_names");

pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) void;

var byte_sink: ?ByteSink = null;
var byte_sink_ctx: ?*anyopaque = null;

pub const level = struct {
    pub const err: []const u8 = "ERROR";
    pub const warn: []const u8 = "WARN";
    pub const info: []const u8 = "INFO";
    pub const debug: []const u8 = "DEBUG";
};

pub fn setByteSink(sink: ?ByteSink, ctx: ?*anyopaque) void {
    byte_sink = sink;
    byte_sink_ctx = ctx;
}

pub fn init() void {}

fn ready() bool {
    if (byte_sink != null) return true;
    return itm.ready();
}

fn put(byte: u8) void {
    if (byte_sink) |sink| {
        sink(byte_sink_ctx, byte);
        return;
    }
    itm.put(byte);
}

pub fn emitSlice(level_name: []const u8, tag: []const u8, message: []const u8) void {
    if (!ready()) return;
    line.plain(put, level_name, tag, message);
}

pub fn emitUnsignedSlice(level_name: []const u8, tag: []const u8, message: []const u8, value: u32) void {
    if (!ready()) return;
    line.withUnsigned(put, level_name, tag, message, value);
}

pub fn emitSignedSlice(level_name: []const u8, tag: []const u8, message: []const u8, value: i32) void {
    if (!ready()) return;
    line.withSigned(put, level_name, tag, message, value);
}

pub fn logError(tag: []const u8, message: []const u8) void {
    emitSlice(level.err, tag, message);
}

pub fn logWarn(tag: []const u8, message: []const u8) void {
    emitSlice(level.warn, tag, message);
}

pub fn logInfo(tag: []const u8, message: []const u8) void {
    emitSlice(level.info, tag, message);
}

pub fn logDebug(tag: []const u8, message: []const u8) void {
    emitSlice(level.debug, tag, message);
}

pub fn logErrorVal(tag: []const u8, message: []const u8, value: u32) void {
    emitUnsignedSlice(level.err, tag, message, value);
}

pub fn logWarnVal(tag: []const u8, message: []const u8, value: u32) void {
    emitUnsignedSlice(level.warn, tag, message, value);
}

pub fn logInfoVal(tag: []const u8, message: []const u8, value: u32) void {
    emitUnsignedSlice(level.info, tag, message, value);
}

pub fn logDebugVal(tag: []const u8, message: []const u8, value: i32) void {
    emitSignedSlice(level.debug, tag, message, value);
}

pub fn emit(level_name: []const u8, tag: [*:0]const u8, message: [*:0]const u8) void {
    emitSlice(level_name, std.mem.span(tag), std.mem.span(message));
}

pub fn emitUnsigned(level_name: []const u8, tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    emitUnsignedSlice(level_name, std.mem.span(tag), std.mem.span(message), value);
}

pub fn emitSigned(level_name: []const u8, tag: [*:0]const u8, message: [*:0]const u8, value: i32) void {
    emitSignedSlice(level_name, std.mem.span(tag), std.mem.span(message), value);
}

pub fn errToStrSlice(err_code: i32) [:0]const u8 {
    return err_names.lookup(err_code);
}

pub fn errToStr(err_code: i32) [*:0]const u8 {
    return errToStrSlice(err_code).ptr;
}

test "unsigned formats zero as a single digit" {
    var buf: [format.limits.u32_digits]u8 = undefined;
    try std.testing.expectEqualStrings("0", format.unsigned(&buf, 0));
}

test "unsigned formats the widest value" {
    var buf: [format.limits.u32_digits]u8 = undefined;
    try std.testing.expectEqualStrings("4294967295", format.unsigned(&buf, 0xFFFF_FFFF));
}

test "unsigned keeps digits in most-significant-first order" {
    var buf: [format.limits.u32_digits]u8 = undefined;
    try std.testing.expectEqualStrings("1024", format.unsigned(&buf, 1024));
}

test "signed formats a positive value without a sign" {
    var buf: [format.limits.i32_chars]u8 = undefined;
    try std.testing.expectEqualStrings("7", format.signed(&buf, 7));
}

test "signed formats zero" {
    var buf: [format.limits.i32_chars]u8 = undefined;
    try std.testing.expectEqualStrings("0", format.signed(&buf, 0));
}

test "signed formats a negative value" {
    var buf: [format.limits.i32_chars]u8 = undefined;
    try std.testing.expectEqualStrings("-42", format.signed(&buf, -42));
}

test "signed formats the most negative value, which cannot be negated in place" {
    var buf: [format.limits.i32_chars]u8 = undefined;
    try std.testing.expectEqualStrings("-2147483648", format.signed(&buf, std.math.minInt(i32)));
}

test "i32_chars is wide enough for the longest signed rendering" {
    var buf: [format.limits.i32_chars]u8 = undefined;
    try std.testing.expectEqual(
        format.limits.i32_chars,
        format.signed(&buf, std.math.minInt(i32)).len,
    );
}

// ---- line framing -------------------------------------------------------

var captured: [256]u8 = undefined;
var captured_len: usize = 0;

fn capture(byte: u8) void {
    captured[captured_len] = byte;
    captured_len += 1;
}

fn captureReset() void {
    captured_len = 0;
}

fn captured_line() []const u8 {
    return captured[0..captured_len];
}

test "plain frames tag, level and message" {
    captureReset();
    line.plain(capture, "INFO", "ra8_log", "ready");
    try std.testing.expectEqualStrings("[ra8_log] INFO: ready\r\n", captured_line());
}

test "withUnsigned appends the value after an equals sign" {
    captureReset();
    line.withUnsigned(capture, "ERROR", "ra8_dfu", "bad state", 17);
    try std.testing.expectEqualStrings("[ra8_dfu] ERROR: bad state=17\r\n", captured_line());
}

test "withSigned carries the sign into the line" {
    captureReset();
    line.withSigned(capture, "DEBUG", "ra8_time", "drift", -3);
    try std.testing.expectEqualStrings("[ra8_time] DEBUG: drift=-3\r\n", captured_line());
}

test "an empty tag and message still frame" {
    captureReset();
    line.plain(capture, "WARN", "", "");
    try std.testing.expectEqualStrings("[] WARN: \r\n", captured_line());
}

// ---- error names --------------------------------------------------------

test "lookup finds ok at zero" {
    try std.testing.expectEqualStrings("ok", err_names.lookup(0));
}

test "lookup finds a code from each err group" {
    try std.testing.expectEqualStrings("invalid_arg", err_names.lookup(0x103));
    try std.testing.expectEqualStrings("out_of_range", err_names.lookup(0x208));
    try std.testing.expectEqualStrings("rtos_mutex", err_names.lookup(0x304));
    try std.testing.expectEqualStrings("crc_mismatch", err_names.lookup(0x405));
    try std.testing.expectEqualStrings("null_ptr", err_names.lookup(0x504));
}

test "lookup finds the last row" {
    try std.testing.expectEqualStrings("decomp_iterations", err_names.lookup(0x509));
}

test "an unnamed code reports unknown" {
    try std.testing.expectEqualStrings("unknown", err_names.lookup(0x7FFF));
}

test "every name is NUL-terminated so the C caller can read it" {
    for (err_names.table) |entry| {
        try std.testing.expectEqual(@as(u8, 0), entry.name.ptr[entry.name.len]);
    }
}

test "no code appears twice, which would make the first row shadow the second" {
    for (err_names.table, 0..) |entry, index| {
        for (err_names.table[index + 1 ..]) |later| {
            try std.testing.expect(entry.code != later.code);
        }
    }
}

fn captureSink(_: ?*anyopaque, byte: u8) void {
    capture(byte);
}

test "log unit slice-native helpers frame non-NUL sub-slices through byte sink" {
    setByteSink(captureSink, null);
    defer setByteSink(null, null);

    const backing = [_]u8{ 'I', '2', 'C', 'n', 'a', 'c', 'k', '!' };
    const tag = backing[0..3];
    const msg = backing[3..7];

    captureReset();
    logError(tag, msg);
    try std.testing.expectEqualStrings("[I2C] ERROR: nack\r\n", captured_line());

    captureReset();
    logWarnVal(tag, msg, 7);
    try std.testing.expectEqualStrings("[I2C] WARN: nack=7\r\n", captured_line());

    captureReset();
    logDebugVal(tag, msg, -9);
    try std.testing.expectEqualStrings("[I2C] DEBUG: nack=-9\r\n", captured_line());

    try std.testing.expectEqualStrings("nack", errToStrSlice(0x407));
}

const format = @import("log_format");
