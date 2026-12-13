//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic firmware_pipeline command-line validation.

pub export fn priv_firmware_pipeline_parse_args(
    argc: c_int,
    argv: ?[*]?[*:0]u8,
    out_path: ?*?[*:0]const u8,
) callconv(.c) c_int {
    if (argc != 2 or argv == null or out_path == null) return 2;
    const arg1 = argv.?[1] orelse return 2;
    if (arg1[0] == 0) return 2;
    out_path.?.* = arg1;
    return 0;
}
