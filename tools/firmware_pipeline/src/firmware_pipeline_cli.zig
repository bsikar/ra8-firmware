//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic firmware_pipeline command-line validation.

pub const k_firmware_pipeline_cli_ok: i32 = 0;
pub const k_firmware_pipeline_cli_usage: i32 = 2;

pub fn priv_firmware_pipeline_parse_args(
    argc: i32,
    argv: ?[*]?[*:0]u8,
    out_path: ?*?[*:0]const u8,
) i32 {
    if (argc != 2) return k_firmware_pipeline_cli_usage;
    const args = argv orelse return k_firmware_pipeline_cli_usage;
    const dst = out_path orelse return k_firmware_pipeline_cli_usage;
    const arg1 = args[1] orelse return k_firmware_pipeline_cli_usage;
    if (arg1[0] == 0) return k_firmware_pipeline_cli_usage;
    dst.* = arg1;
    return k_firmware_pipeline_cli_ok;
}
