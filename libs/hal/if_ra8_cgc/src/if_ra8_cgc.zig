//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `if_ra8_cgc` (zero `export fn` / `extern fn` emissions).
//! W5C wiring note: wire `fw_if_api`, `ra8_hal`, `clock_map`, and `clock_ops`
//! into `if_ra8_cgc` in `build/workspace/custom_pkgs.zig` to remove `@extern`.

pub const abi = struct {
    pub fn fw_clock_ra8_iface() *const anyopaque {
        const sym = @extern(*const fn () callconv(.c) *const anyopaque, .{
            .name = "fw_clock_ra8_iface",
        });
        return sym();
    }
};
