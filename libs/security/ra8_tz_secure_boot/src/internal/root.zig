//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The library's internal modules, gathered for the unit tests.
//!
//! Nothing here crosses the C ABI; the membrane is
//! `src/tz_secure_boot.zig`, which drives these decisions against
//! real silicon.

pub const regs = @import("regs.zig");
pub const boot = @import("boot.zig");
pub const ipc = @import("ipc.zig");
pub const partition = @import("partition.zig");
pub const sau = @import("sau.zig");
pub const nsimage = @import("nsimage.zig");
pub const psar = @import("psar.zig");

const std = @import("std");
const implementation = @This();

test "every module's own tests are reachable from here" {
    std.testing.refAllDecls(implementation);
    _ = @import("hal.zig");
}

test "the board map passes the validator it will be checked by" {
    try std.testing.expectEqual(regs.Err.ok, partition.validate(&partition.board_map, 8));
}

test "the board map carves out NS MRAM, NS SRAM, NS SDRAM and the NSC alias" {
    const regions = partition.board_regions;
    try std.testing.expectEqual(@as(usize, 5), regions.len);
    try std.testing.expectEqual(@as(usize, 0x12080000), regions[0].base);
    try std.testing.expectEqual(partition.SauAttr.ns, regions[0].attr);
    try std.testing.expectEqual(@as(usize, 0x10000000), regions[3].base);
    try std.testing.expectEqual(partition.SauAttr.nsc, regions[3].attr);
}

test "unmapped memory stays Secure: the map never opts into ALLNS" {
    try std.testing.expect(!partition.board_map.sau_all_ns);
}

test "a security_init sequence walks the steps in order and rebalances PRCR" {
    boot.reset();
    const words = ipc.encode(ipc.cpu1Pingpong());

    boot.host.write16(regs.Prcr.open);
    boot.step = .prcr_unlocked;
    boot.host.write32(regs.Addr.ipcsar, words.ipcsar);
    boot.host.write32(regs.Addr.ipcpar, words.ipcpar);
    boot.step = .ipcsar_written;
    boot.host.write16(regs.Prcr.close);
    boot.step = .prcr_relocked;

    try std.testing.expectEqual(boot.Step.prcr_relocked, boot.step);
    try std.testing.expectEqual(words.ipcsar, boot.host.ipcsar_value);
    try std.testing.expect(boot.host.balanced());
}

test "arming the jump records the vector table the NS world will use" {
    boot.reset();
    const ns_base: u32 = 0x12080000;
    boot.host.write32(regs.Addr.vtor_ns, ns_base);
    boot.step = .blxns_armed;
    try std.testing.expectEqual(ns_base, boot.host.vtor_ns);
    try std.testing.expectEqual(@as(u32, 0), boot.host.ipcsar_value);
}

test "the step values are the contract a bench probe indexes against" {
    try std.testing.expectEqual(@as(u8, 0), @backingInt(boot.Step.idle));
    try std.testing.expectEqual(@as(u8, 1), @backingInt(boot.Step.sau_done));
    try std.testing.expectEqual(@as(u8, 6), @backingInt(boot.Step.branched));
}

test "a PSAR request on PSARB plans an apply and non-PSAR IPC addr is rejected" {
    switch (psar.plan(0x4020_4004, 0b1010)) {
        .apply => |bits| try std.testing.expectEqual(@as(u32, 0b1010), bits),
        else => return error.TestUnexpectedResult,
    }
    try std.testing.expectEqual(psar.Plan{ .reject = regs.Err.invalid_arg }, psar.plan(regs.Addr.ipcsar, 0b1010));
}
