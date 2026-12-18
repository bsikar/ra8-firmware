//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI CSI-2 receive-status and module-info accessors (RA8FW-636), ported
//! from ra8_mipi_csi.c. Registers are reached through a `csi` ops value
//! (offsets from the CSI base) so host tests can use a fake register file.

pub const ok: u16 = 0;
pub const null_ptr: u16 = 0x504;

const off_mcg: u16 = 0x000;
pub const off_mist: u16 = 0x050;
pub const off_rxst: u16 = 0x070;
pub const off_rxsc: u16 = 0x074;
pub const off_rxie: u16 = 0x078;

pub const mcg_ver: u32 = 0x0000_000F;
pub const mcg_sdln: u32 = 0x0000_0F00;
pub const mcg_sdln_shift: u5 = 8;
pub const mcg_gsnm: u32 = 0x00FF_0000;
pub const mcg_gsnm_shift: u5 = 16;

/// Mirrors ra8_mipi_csi_module_info_t (ra8_mipi_csi_types.h).
pub const ModuleInfo = extern struct {
    version: u8,
    lanes_max: u8,
    fifo_stages: u8,
    raw: u32,
};

pub fn readReg(csi: anytype, off: u16, out: ?*u32) u16 {
    const dst = out orelse {
        csi.err("out_mask must not be nullptr");
        return null_ptr;
    };
    dst.* = csi.read32(off);
    return ok;
}

fn decodeMcg(mcg: u32) ModuleInfo {
    return .{
        .version = @truncate(mcg & mcg_ver),
        .lanes_max = @truncate((mcg & mcg_sdln) >> mcg_sdln_shift),
        .fifo_stages = @truncate((mcg & mcg_gsnm) >> mcg_gsnm_shift),
        .raw = mcg,
    };
}

pub fn getModuleInfo(csi: anytype, out: ?*ModuleInfo) u16 {
    const dst = out orelse {
        csi.err("out must not be nullptr");
        return null_ptr;
    };
    dst.* = decodeMcg(csi.read32(off_mcg));
    return ok;
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

const Fake = struct {
    regs: [0x80 / 4]u32 = @splat(0),
    errs: u8 = 0,

    pub fn read32(f: *Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
    pub fn err(f: *Fake, _: [*:0]const u8) void {
        f.errs += 1;
    }
};

test "readReg returns RXST and MIST snapshots" {
    var f = Fake{};
    f.regs[test_sut.off_rxst / 4] = 0x0002_0001;
    f.regs[test_sut.off_mist / 4] = 0x0000_0110;
    var out: u32 = 0;
    try std.testing.expectEqual(test_sut.ok, test_sut.readReg(&f, test_sut.off_rxst, &out));
    try std.testing.expectEqual(@as(u32, 0x0002_0001), out);
    try std.testing.expectEqual(test_sut.ok, test_sut.readReg(&f, test_sut.off_mist, &out));
    try std.testing.expectEqual(@as(u32, 0x0000_0110), out);
}

test "null out pointers log and return null_ptr" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.readReg(&f, test_sut.off_rxst, null));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.getModuleInfo(&f, null));
    try std.testing.expectEqual(@as(u8, 2), f.errs);
}

test "module info decodes MCG fields and keeps raw" {
    var f = Fake{};
    f.regs[test_sut.off_mcg / 4] = 0xAB10_0403;
    var out: test_sut.ModuleInfo = undefined;
    try std.testing.expectEqual(test_sut.ok, test_sut.getModuleInfo(&f, &out));
    try std.testing.expectEqual(@as(u8, 3), out.version);
    try std.testing.expectEqual(@as(u8, 4), out.lanes_max);
    try std.testing.expectEqual(@as(u8, 0x10), out.fifo_stages);
    try std.testing.expectEqual(@as(u32, 0xAB10_0403), out.raw);
}

test "decodeMcg ignores bits outside the fields" {
    const m = test_sut.decodeMcg(0xFF00_F0F0);
    try std.testing.expectEqual(@as(u8, 0), m.version);
    try std.testing.expectEqual(@as(u8, 0), m.lanes_max);
    try std.testing.expectEqual(@as(u8, 0), m.fifo_stages);
}

test "ModuleInfo matches the C layout" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(test_sut.ModuleInfo));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(test_sut.ModuleInfo, "fifo_stages"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(test_sut.ModuleInfo, "raw"));
}
