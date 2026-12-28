//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic firmware_pipeline command-line validation.

pub const CliStatus = enum(i32) {
    ok = 0,
    usage = 2,
};

pub fn parseArgs(
    argv: ?[]const ?[]const u8,
    out_path: ?*?[]const u8,
) CliStatus {
    const args = argv orelse return .usage;
    if (args.len != 2) return .usage;
    const dst = out_path orelse return .usage;
    const arg1 = args[1] orelse return .usage;
    if (arg1.len == 0) return .usage;
    dst.* = arg1;
    return .ok;
}
