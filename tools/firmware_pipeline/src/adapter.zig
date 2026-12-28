//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig validation and analysis adapter for the firmware pipeline.

pub const abi = @import("abi_types");
pub const provider = @import("provider.zig");

const max_image_size: usize = 16 * 1024 * 1024;
const zig_stage_marker: u8 = 0x5a;

fn xor8(data: []const u8) u8 {
    var result: u8 = 0;
    for (data) |byte| result ^= byte;
    return result;
}

pub fn analyze(
    config: ?*const abi.Config,
    data: ?[*]const u8,
    size: usize,
    out_result: ?*abi.Result,
) abi.Status {
    const cfg = config orelse return .invalid_argument;
    const raw = data orelse return .invalid_argument;
    const dst = out_result orelse return .invalid_argument;
    if (cfg.abi_version != abi.abi_version or cfg.reserved0 != 0) {
        return .invalid_argument;
    }
    if (size > max_image_size) return .invalid_size;

    const image = raw[0..size];
    const summary = provider.analyze(image) orelse return .empty_image;

    dst.* = .{
        .byte_count = summary.byte_count,
        .zero_count = summary.zero_count,
        .erased_count = summary.erased_count,
        .fnv1a64 = summary.fnv1a64,
        .zig_xor8 = xor8(image),
        .zig_stage_marker = zig_stage_marker,
    };
    return .ok;
}
