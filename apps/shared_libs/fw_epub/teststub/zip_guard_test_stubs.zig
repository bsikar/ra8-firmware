//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test-only stand-ins for the symbols the zip-guard port links against:
//! miniz (`fw_zip_reader_get_num_files`), decompression-limits policy, and
//! error logging. Referenced only by `build.zig`'s test step.

const ra8_err_t = u16;

const ra8_decomp_limits_t = extern struct {
    max_output_bytes: u64,
    max_ratio: u32,
    ratio_grace_bytes: u32,
    max_entries: u32,
    max_iterations: u32,
    max_depth: u8,
};

export var teststub_num_files: c_uint = 0;

export fn fw_zip_reader_get_num_files(zip: ?*anyopaque) callconv(.c) c_uint {
    _ = zip;
    return teststub_num_files;
}

export fn ra8_decomp_limits_default() callconv(.c) ra8_decomp_limits_t {
    return .{
        .max_output_bytes = 0,
        .max_ratio = 0,
        .ratio_grace_bytes = 0,
        .max_entries = 4,
        .max_iterations = 0,
        .max_depth = 0,
    };
}

export fn ra8_decomp_check_declared(limits: ?*const ra8_decomp_limits_t, comp_size: u64, out_size: u64) callconv(.c) ra8_err_t {
    _ = limits;
    _ = comp_size;
    return if (out_size == 0) 0 else 0x505;
}

export fn ra8_log_emit_error(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) void {
    _ = tag;
    _ = message;
}
