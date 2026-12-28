//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test log fixture for `fw_wifi` ABI tests: registers a pure-Zig byte sink
//! on `fw_core.log` and extracts the message field from the last formatted
//! `[ERROR] <tag>: <message>\r\n` line so rejected-pointer diagnostics can be
//! verified without link-time `export fn` interception. Test-only.

const std = @import("std");
const fw_core = @import("fw_core");

var line_buf: [160]u8 = undefined;
var line_len: usize = 0;
var last_log: [64]u8 = undefined;
var last_log_len: usize = 0;

fn sinkByte(_: ?*anyopaque, byte: u8) callconv(.c) void {
    if (byte == '\r') return;
    if (byte == '\n') {
        const line = line_buf[0..line_len];
        const msg = if (std.mem.indexOf(u8, line, ": ")) |idx|
            line[idx + 2 ..]
        else
            line;
        const n = @min(msg.len, last_log.len);
        @memcpy(last_log[0..n], msg[0..n]);
        last_log_len = n;
        line_len = 0;
        return;
    }
    if (line_len < line_buf.len) {
        line_buf[line_len] = byte;
        line_len += 1;
    }
}

/// Install the byte sink and clear the captured diagnostic.
pub fn reset() void {
    line_len = 0;
    last_log_len = 0;
    fw_core.log.setByteSink(&sinkByte, null);
}

/// The captured diagnostic message bytes (not NUL-terminated, at most 64).
pub fn last() []const u8 {
    return last_log[0..last_log_len];
}
