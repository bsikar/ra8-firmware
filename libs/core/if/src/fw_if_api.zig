//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig package surface for `libs/core/if`: exposes all peripheral facades
//! and shared filesystem types without exporting or importing C-ABI symbols.

pub const err = @import("internal/root.zig");
pub const err_mod = @import("error.zig");
pub const Error = err_mod.Error;
pub const vfs = @import("vfs.zig");
pub const Vfs = vfs.Vfs;
pub const path = @import("internal/path.zig");
pub const clock = @import("internal/clock.zig");
pub const dma = @import("internal/dma.zig");
pub const gpio = @import("internal/gpio.zig");
pub const i2c = @import("internal/i2c.zig");
pub const pwm = @import("internal/pwm.zig");
pub const rng = @import("internal/rng.zig");
pub const spi = @import("internal/spi.zig");
pub const timer = @import("internal/timer.zig");
pub const uart = @import("internal/uart.zig");
pub const fs = @import("internal/fs.zig");

test "fw_if_api default filesystem vtables initialize all function pointers to null" {
    const testing = @import("std").testing;
    const ns: fs.NamespaceIface = .{};
    const st: fs.StreamIface = .{};
    const tx: fs.TransactionIface = .{};
    try testing.expect(ns.stat == null and ns.mkdir == null);
    try testing.expect(st.open == null and st.read == null and st.close == null);
    try testing.expect(tx.begin == null and tx.commit == null and tx.abort == null);
}
