//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for the bounded freestanding printf-subset formatter.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");
const core = @import("esp_hosted_fmt_core.zig");

pub fn fmtUtoa(
    buf_opt: ?[*]u8,
    value: u64,
    base: u8,
    upper: bool,
) callconv(.c) u8 {
    const buf = buf_opt orelse return 0;
    return core.utoa(buf[0 .. abi.k_ra8_esp_hosted_fmt_digits_max + 1], value, base, upper);
}

pub fn fmtParse(
    after_percent_opt: ?[*:0]const u8,
    out_opt: ?*abi.FmtSpec,
) callconv(.c) bool {
    const text = after_percent_opt orelse return false;
    const out = out_opt orelse return false;
    return core.parseSpec(std.mem.sliceTo(text, 0), out);
}

pub fn fmtVformat(
    out_opt: ?[*]u8,
    cap: u32,
    fmt_opt: ?[*:0]const u8,
    ap_in: abi.va.CValistParam,
) callconv(.c) u32 {
    const out = out_opt orelse return 0;
    if (cap == 0) return 0;
    const fmt = fmt_opt orelse {
        out[0] = 0;
        return 0;
    };
    return core.vformat(out[0..cap], std.mem.sliceTo(fmt, 0), ap_in);
}

// Compatibility aliases for untouched `tests/support/zig/misc_esp_api.zig`:
pub const priv_ra8_esp_hosted_fmt_parse = fmtParse;
pub const priv_ra8_esp_hosted_fmt_utoa = fmtUtoa;
pub const priv_ra8_esp_hosted_fmt_vformat = fmtVformat;
