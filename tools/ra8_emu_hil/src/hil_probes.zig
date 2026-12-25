//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HIL probe output evaluators: UART/RTT banner matching, J-Link mem-dump ASCII extraction,
//! and C6 coprocessor presence verdict classification.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const schema = @import("hil_schema.zig");

pub const c6_fault_markers = [_][]const u8{
    "J-Link error",
    "J-Link flash completion marker missing",
    "HardFault",
    "side-band pin init failed",
    "spi pin routing failed",
    "serial device not found",
    "ELF not found",
    "objcopy not found",
    "unknown argument",
};

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (haystack.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn containsAnyPipeTokenCaseInsensitive(haystack: []const u8, pipe_expr: []const u8) bool {
    if (pipe_expr.len == 0) return false;
    var it = std.mem.splitScalar(u8, pipe_expr, '|');
    while (it.next()) |raw_tok| {
        const tok = fs_util.trimWhitespace(raw_tok);
        if (tok.len == 0) continue;
        if (containsIgnoreCase(haystack, tok)) return true;
    }
    return false;
}

/// Evaluate captured C6 UART probe output and return exit code (0=PRESENT, 77=ABSENT, 1=ERROR).
pub fn classifyC6ProbeLog(uart_rc: i64, log_text: []const u8, absent_pattern: []const u8) u8 {
    if (uart_rc == 0) return schema.exit_pass;
    for (c6_fault_markers) |marker| {
        if (std.mem.indexOf(u8, log_text, marker) != null) return schema.exit_fail;
    }
    if (absent_pattern.len > 0 and std.mem.indexOf(u8, log_text, absent_pattern) != null) {
        return schema.exit_skip_probe;
    }
    return schema.exit_fail;
}

/// Evaluate a scraped UART/RTT buffer against `--expect` (exact) and `--expect-negative` (`a|b`).
pub fn evaluateBannerLog(log_text: []const u8, expect: []const u8, expect_negative: []const u8) bool {
    if (containsAnyPipeTokenCaseInsensitive(log_text, expect_negative)) return false;
    return std.mem.indexOf(u8, log_text, expect) != null;
}

/// Extract printable ASCII suffix columns from J-Link `ADDR = <hex>  <ascii>` lines, stripping NULs.
pub fn extractRttAscii(allocator: std.mem.Allocator, jlink_log: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var lines = std.mem.splitScalar(u8, jlink_log, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        const eq_idx = std.mem.indexOf(u8, line, " = ") orelse continue;
        const addr = line[0..eq_idx];
        if (addr.len == 0) continue;
        var all_hex = true;
        for (addr) |c| {
            if (!std.ascii.isHex(c)) {
                all_hex = false;
                break;
            }
        }
        if (!all_hex) continue;
        const last_sep = std.mem.lastIndexOf(u8, line, "  ") orelse continue;
        if (last_sep <= eq_idx) continue;
        for (line[last_sep + 2 ..]) |c| {
            if (c != 0) try out.append(allocator, c);
        }
    }
    return out.toOwnedSlice(allocator);
}

test "hil_probes classifies C6 probe logs and banner negative patterns" {
    const testing = std.testing;
    try testing.expectEqual(schema.exit_pass, classifyC6ProbeLog(0, "ready", "ABSENT"));
    try testing.expectEqual(schema.exit_fail, classifyC6ProbeLog(1, "HardFault during probe", "ABSENT"));
    try testing.expectEqual(schema.exit_skip_probe, classifyC6ProbeLog(1, "probe: ABSENT", "ABSENT"));
    try testing.expect(evaluateBannerLog("BOOT OK", "BOOT OK", "FAIL|PANIC"));
    try testing.expect(!evaluateBannerLog("BOOT OK panic", "BOOT OK", "FAIL|PANIC"));
}
