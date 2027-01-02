//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical freestanding hardware register bus and clock abstractions for
//! `fw_drv_rtc`, re-exported directly from `fw_if.drv_bus`.

const std = @import("std");
const drv_bus = @import("fw_if").drv_bus;

pub const Error = drv_bus.RegBusError;
pub const RegBus = drv_bus.RegBus;
pub const Clock = drv_bus.Clock;
pub const MmioRegBus = drv_bus.MmioRegBus;

test "MmioRegBus reads and writes backed stack memory cleanly" {
    var backing: [16]u32 align(4) = @splat(0);
    var mmio = MmioRegBus.init(@intFromPtr(&backing));
    const b = mmio.bus();

    try b.write8(0, 0x5A);
    try b.write16(4, 0xBEEF);
    try b.write32(8, 0xCAFE_BABE);

    try std.testing.expectEqual(@as(u8, 0x5A), try b.read8(0));
    try std.testing.expectEqual(@as(u16, 0xBEEF), try b.read16(4));
    try std.testing.expectEqual(@as(u32, 0xCAFE_BABE), try b.read32(8));
}
