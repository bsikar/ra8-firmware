//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig DI seam for board OSPI pin/expander hooks used by
//! `lx_nor_driver_ra8_xspi.zig`, with temporary weak `@extern` fallback.
//!
//! W5C wiring note: add `.{ .name = "ra8_board_ek_ra8d2", .module = pb.depMod("ra8_board_ek_ra8d2", "ra8_board_ek_ra8d2") }`
//! to `ra8_lx_xspi` in `build/workspace/ra8_pkgs.zig` (and `build/middleware.zig`),
//! then call `ra8_board_ek_ra8d2.abi` directly and delete this file.

const fw_core = @import("fw_core");

pub const BoardHookFn = *const fn () u16;

pub const BoardHooks = struct {
    io_expander_set_octospi_active: ?BoardHookFn = null,
    xspi_pins_init: ?BoardHookFn = null,
};

var hooks: BoardHooks = .{};

pub fn setBoardHooks(next: BoardHooks) void {
    hooks = next;
}

pub fn resetBoardHooks() void {
    hooks = .{};
}

const BoardExternFn = fn () callconv(.c) u16;

pub fn ioExpanderSetOctospiActive() u16 {
    if (hooks.io_expander_set_octospi_active) |f| return f();
    if (@extern(?*const BoardExternFn, .{
        .name = "ra8_board_io_expander_set_octospi_active",
        .linkage = .weak,
    })) |f| {
        return f();
    }
    return fw_core.err.not_supported;
}

pub fn xspiPinsInit() u16 {
    if (hooks.xspi_pins_init) |f| return f();
    if (@extern(?*const BoardExternFn, .{
        .name = "ra8_board_xspi_pins_init",
        .linkage = .weak,
    })) |f| {
        return f();
    }
    return fw_core.err.not_supported;
}
