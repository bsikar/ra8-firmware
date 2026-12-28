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

pub fn emit(level_name: []const u8, tag: [*:0]const u8, message: [*:0]const u8) void {
    if (!ready()) return;
    line.plain(put, level_name, std.mem.span(tag), std.mem.span(message));
}

pub fn emitUnsigned(level_name: []const u8, tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    if (!ready()) return;
    line.withUnsigned(put, level_name, std.mem.span(tag), std.mem.span(message), value);
}

pub fn emitSigned(level_name: []const u8, tag: [*:0]const u8, message: [*:0]const u8, value: i32) void {
    if (!ready()) return;
    line.withSigned(put, level_name, std.mem.span(tag), std.mem.span(message), value);
}

pub fn errToStr(err_code: i32) [*:0]const u8 {
    return err_names.lookup(err_code).ptr;
}
