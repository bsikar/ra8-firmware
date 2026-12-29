//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OV5640 open seam: pairs one sensor output mode with the CEU capture
//! configuration that must receive it and binds the CEU capture source
//! behind it. Enforces in code the bring-up order apps used to hand-roll
//! (probe -> configure -> CEU bind), so an out-of-order bring-up or a
//! mismatched hand-written descriptor can no longer reach a silent frame
//! timeout.

const hal_options = @import("ra8_hal_options");
const common = @import("hal_common.zig");
const abi = @import("camera_abi_types");

pub const err = abi.err;

/// Re-exported so one test binary sees the same types the archive compiled.
pub const Source = abi.Source;

/// `fw_ov5640_mode_t`: the sensor output mode's ABI width.
pub const Mode = u8;

/// Optional pure-Zig DI hooks for host tests verifying bring-up order and fault
/// short-circuiting without linker symbol interposition.
pub const Hooks = struct {
    probe: *const fn (dev: ?*anyopaque, out_id: ?*u16) u16,
    configure: *const fn (dev: ?*anyopaque, mode: Mode) u16,
    ceu_init: *const fn (source: ?*Source, state: ?*anyopaque, cfg: ?*const anyopaque) u16,
};

var s_hooks: ?Hooks = null;

pub fn setHooks(hooks: ?Hooks) void {
    s_hooks = hooks;
}

const has_fw_ov5640 = @hasDecl(hal_options, "has_fw_ov5640") and hal_options.has_fw_ov5640;

fn callProbe(dev: ?*anyopaque, out_id: ?*u16) u16 {
    if (s_hooks) |h| return h.probe(dev, out_id);
    if (comptime has_fw_ov5640) {
        return @import("fw_ov5640").abi.fw_ov5640_probe(dev, out_id);
    }
    return err.not_supported;
}

fn callConfigure(dev: ?*anyopaque, mode: Mode) u16 {
    if (s_hooks) |h| return h.configure(dev, mode);
    if (comptime has_fw_ov5640) {
        return @import("fw_ov5640").abi.fw_ov5640_configure(dev, mode);
    }
    return err.not_supported;
}

fn callCeuInit(source: ?*Source, state: ?*anyopaque, cfg: ?*const anyopaque) u16 {
    if (s_hooks) |h| return h.ceu_init(source, state, cfg);
    if (comptime has_fw_ov5640) {
        const target = @import("camera_source_ceu.zig").fw_camera_source_ceu_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return common.coerceRet(u16, target(common.coerceArg(P[0].?, source), common.coerceArg(P[1].?, state), common.coerceArg(P[2].?, cfg)));
    }
    return err.not_supported;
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
    const probe_err = callProbe(dev, &chip_id);
    if (probe_err != err.ok) return probe_err;

    const configure_err = callConfigure(dev, mode);
    if (configure_err != err.ok) return configure_err;

    return callCeuInit(handle, backend, config);
}
