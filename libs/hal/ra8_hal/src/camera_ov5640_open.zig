//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OV5640 open seam: pairs one sensor output mode with the CEU capture
//! configuration that must receive it and binds the CEU capture source
//! behind it. Enforces in code the bring-up order apps used to hand-roll
//! (probe -> configure -> CEU bind), so an out-of-order bring-up or a
//! mismatched hand-written descriptor can no longer reach a silent frame
//! timeout.

const common = @import("hal_common.zig");
const abi = @import("camera_abi_types");

pub const err = abi.err;

/// Re-exported so one test binary sees the same types the archive compiled.
pub const Source = abi.Source;

/// `fw_ov5640_mode_t`: the sensor output mode's ABI width.
pub const Mode = u8;

extern fn fw_ov5640_probe(dev: ?*anyopaque, out_id: ?*u16) callconv(.c) u16;
extern fn fw_ov5640_configure(dev: ?*anyopaque, mode: Mode) callconv(.c) u16;
inline fn fw_camera_source_ceu_init(_p0: ?*Source, _p1: ?*anyopaque, _p2: ?*const anyopaque) u16 {
    if (comptime @import("builtin").is_test) {
        const ext = @extern(*const fn (?*Source, ?*anyopaque, ?*const anyopaque) callconv(.c) u16, .{ .name = "fw_camera_source_ceu_init" });
        return ext(_p0, _p1, _p2);
    }
    const target = @import("camera_source_ceu.zig").fw_camera_source_ceu_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2)));
}

/// Probe the sensor, program one validated output mode, then bind the CEU
/// capture source behind it. The three stages run in that order and stop at
/// the first failure: a probe or configure fault leaves the CEU unclaimed.
/// The probe verifies the OV5640 chip ID itself, so callers no longer re-check
/// it or remap its failure.
///
/// The board-side parallel-pin routing (for example
/// `ra8_board_camera_route_parallel_pins()`) belongs after this call and
/// before the first capture: it follows the sensor configuration, and the
/// bound CEU stays idle until the first capture.
pub fn fw_camera_ov5640_open(
    source: ?*Source,
    state: ?*anyopaque,
    sensor: ?*anyopaque,
    mode: Mode,
    cfg: ?*const anyopaque,
) u16 {
    const handle = source orelse return err.null_ptr;
    const backend = state orelse return err.null_ptr;
    const dev = sensor orelse return err.null_ptr;
    const config = cfg orelse return err.null_ptr;

    var chip_id: u16 = 0;
    const probe_err = fw_ov5640_probe(dev, &chip_id);
    if (probe_err != err.ok) return probe_err;

    const configure_err = fw_ov5640_configure(dev, mode);
    if (configure_err != err.ok) return configure_err;

    return fw_camera_source_ceu_init(handle, backend, config);
}
