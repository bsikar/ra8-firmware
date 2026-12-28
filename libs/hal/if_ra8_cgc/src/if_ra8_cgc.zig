//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `if_ra8_cgc` (zero `export fn` / `extern fn` emissions).
//! W5C wiring note: wire `clock_map` and `clock_ops` directly into `if_ra8_cgc`
//! in `build/workspace/custom_pkgs.zig` to remove `@extern`.

const fw_if_api = @import("fw_if_api");

pub const Row = extern struct {
    domain: u8 = 0,
    gate: u16 = 0,
    has_domain: bool = false,
    has_gate: bool = false,
};

pub const abi = struct {
    pub fn fw_clock_ra8_resolve(module: fw_if_api.clock.Module, out_row: ?*Row) u16 {
        const sym = @extern(*const fn (fw_if_api.clock.Module, ?*Row) callconv(.c) u16, .{
            .name = "fw_clock_ra8_resolve",
        });
        return sym(module, out_row);
    }

    pub fn fw_clock_ra8_iface() *const fw_if_api.clock.Iface {
        const sym = @extern(*const fn () callconv(.c) *const fw_if_api.clock.Iface, .{
            .name = "fw_clock_ra8_iface",
        });
        return sym();
    }

    pub fn fw_clock_ra8_bind(clk: ?*fw_if_api.clock.Clock) u16 {
        const sym = @extern(*const fn (?*fw_if_api.clock.Clock) callconv(.c) u16, .{
            .name = "fw_clock_ra8_bind",
        });
        return sym(clk);
    }
};
