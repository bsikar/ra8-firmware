//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig DI seam for CEU camera source integration with temporary weak
//! `@extern` fallback to `ra8_hal` (`camera_source_ceu.zig`).
//!
//! W5C cleanup note: `ra8_hal` imports `camera_abi_types` from `fw_camera`, so
//! `fw_camera` cannot directly import `ra8_hal` without creating a package cycle.
//! Once callers (`examples/ek_ra8d2/{camera_capture,photo_booth}`,
//! `tests/misc/tests/{ra8_camera,ra8_ceu_cov}.zig`) import `ra8_hal` directly
//! (or inject `CeuHooks`), delete this file and the forwarding aliases in
//! `src/fw_camera.zig`.

const abi_types = @import("camera_abi_types");
const err = abi_types.err;

pub const CeuInitFn = *const fn (
    source: ?*abi_types.Source,
    state: ?*anyopaque,
    cfg: ?*const anyopaque,
) u16;

pub const CeuWaitFn = *const fn (state: ?*anyopaque, out_bytes: ?*u32) u16;

pub const CeuHooks = struct {
    init: ?CeuInitFn = null,
    wait_for_frame: ?CeuWaitFn = null,
};

var hooks: CeuHooks = .{};

pub fn setCeuHooks(next: CeuHooks) void {
    hooks = next;
}

pub fn resetCeuHooks() void {
    hooks = .{};
}

const CeuInitExtern = fn (?*abi_types.Source, ?*anyopaque, ?*const anyopaque) callconv(.c) u16;
const CeuWaitExtern = fn (?*anyopaque, ?*u32) callconv(.c) u16;

pub fn ceuSourceInit(
    source: ?*abi_types.Source,
    state: ?*anyopaque,
    cfg: ?*const anyopaque,
) u16 {
    if (hooks.init) |f| return f(source, state, cfg);
    if (@extern(?*const CeuInitExtern, .{
        .name = "fw_camera_source_ceu_init",
        .linkage = .weak,
    })) |f| {
        return f(source, state, cfg);
    }
    return err.not_supported;
}

pub fn ceuWaitForFrame(state: ?*anyopaque, out_bytes: ?*u32) u16 {
    if (hooks.wait_for_frame) |f| return f(state, out_bytes);
    if (@extern(?*const CeuWaitExtern, .{
        .name = "priv_cam_ceu_wait_for_frame",
        .linkage = .weak,
    })) |f| {
        return f(state, out_bytes);
    }
    return err.not_supported;
}
