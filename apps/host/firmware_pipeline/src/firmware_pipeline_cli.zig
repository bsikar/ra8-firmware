//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic firmware_pipeline command-line validation.

pub const k_firmware_pipeline_cli_ok: c_int = 0;
pub const k_firmware_pipeline_cli_usage: c_int = 2;

pub export fn priv_firmware_pipeline_parse_args(
    argc: c_int,
    argv: ?[*]?[*:0]u8,
    out_path: ?*?[*:0]const u8,
) callconv(.c) c_int {
    if (argc != 2 or argv == null or out_path == null) return k_firmware_pipeline_cli_usage;
    const arg1 = argv.?[1] orelse return k_firmware_pipeline_cli_usage;
    if (arg1[0] == 0) return k_firmware_pipeline_cli_usage;
    out_path.?.* = arg1;
    return k_firmware_pipeline_cli_ok;
}
