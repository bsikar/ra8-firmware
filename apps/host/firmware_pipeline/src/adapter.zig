//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig validation, analysis, and C ABI adapter for the firmware pipeline.

const std = @import("std");
pub const c = @import("abi_types");
pub const provider = @import("provider.zig");

const max_image_size: usize = 16 * 1024 * 1024;
const zig_stage_marker: u8 = 0x5a;

fn xor8(data: []const u8) u8 {
    var result: u8 = 0;
    for (data) |byte| result ^= byte;
    return result;
}

pub export fn firmware_pipeline_analyze(
    config: ?*const c.firmware_pipeline_config_t,
    data: ?[*]const u8,
    size: usize,
    out_result: ?*c.firmware_pipeline_result_t,
) callconv(.c) c.firmware_pipeline_status_t {
    const cfg = config orelse return c.k_firmware_pipeline_invalid_argument;
    const raw = data orelse return c.k_firmware_pipeline_invalid_argument;
    const dst = out_result orelse return c.k_firmware_pipeline_invalid_argument;
    if (cfg.abi_version != c.k_firmware_pipeline_abi_version or cfg.reserved0 != 0) {
        return c.k_firmware_pipeline_invalid_argument;
    }
    if (size > max_image_size) return c.k_firmware_pipeline_invalid_size;

    const image = raw[0..size];
    const summary = provider.analyze(image) orelse return c.k_firmware_pipeline_empty_image;

    var combined = std.mem.zeroes(c.firmware_pipeline_result_t);
    combined.byte_count = summary.byte_count;
    combined.zero_count = summary.zero_count;
    combined.erased_count = summary.erased_count;
    combined.fnv1a64 = summary.fnv1a64;
    combined.zig_xor8 = xor8(image);
    combined.zig_stage_marker = zig_stage_marker;
    dst.* = combined;
    return c.k_firmware_pipeline_ok;
}
