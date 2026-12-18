//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI CSI-2 lane, virtual-channel, power-management and generic
//! short-packet status/control (RA8FW-632), ported from the tail of
//! ra8_mipi_csi.c. Registers are reached through a `csi` ops value
//! (offsets from the CSI base) so host tests can use a fake register file.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const empty: u16 = 0x10D;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const off_dlst0: u16 = 0x080;
pub const off_dlsc0: u16 = 0x084;
pub const off_dlie0: u16 = 0x088;
pub const off_vcst0: u16 = 0x100;
pub const off_vcsc0: u16 = 0x104;
pub const off_vcie0: u16 = 0x108;
pub const off_pmst: u16 = 0x200;
pub const off_pmsc: u16 = 0x204;
pub const off_pmie: u16 = 0x208;
pub const off_gsct: u16 = 0x280;
pub const off_gsst: u16 = 0x284;
pub const off_gssc: u16 = 0x288;
pub const off_gsie: u16 = 0x28C;
const off_gsht: u16 = 0x290;
pub const off_gsiu: u16 = 0x294;

const dl_max: u8 = 1;
pub const vc_max: u8 = 15;
pub const stride: u16 = 0x10;

pub const dlsc_all: u32 = 0x0003_000F;
pub const pm_all: u32 = 0x0000_00FF;
pub const gsct_shth_max: u32 = 0x0F;
pub const gsct_shth_mask: u32 = 0x7F;
pub const gsct_gfif: u32 = 0x0001_0000;
pub const gsie_all: u32 = 0x13;
pub const gssc_govc: u32 = 0x10;
pub const gsst_pnum_mask: u32 = 0x0000_FF00;
const gsst_gcd: u32 = 0x0001_0000;
const gsiu_finc: u32 = 0x0000_0001;
pub const gsiu_gfclr: u32 = 0x0000_0100;
pub const gsiu_gfen: u32 = 0x0001_0000;
const gfclr_spin_max: u16 = 1024;

/// Mirrors ra8_mipi_csi_short_packet_t (ra8_mipi_csi_types.h).
pub const ShortPacket = extern struct {
    payload: u16,
    data_type: u8,
    vc: u8,
    raw: u32,
};

/// Which per-index register block a status call targets.
pub const Block = enum { lane, vc };

fn blockOff(block: Block, base: u16, idx: u8) ?u16 {
    const max = switch (block) {
        .lane => dl_max,
        .vc => vc_max,
    };
    if (idx > max) return null;
    return base + @as(u16, idx) * stride;
}

pub fn getIndexed(csi: anytype, block: Block, base: u16, idx: u8, out: ?*u32) u16 {
    const dst = out orelse {
        csi.err("out_mask must not be nullptr");
        return null_ptr;
    };
    const off = blockOff(block, base, idx) orelse return invalid_arg;
    dst.* = csi.read32(off);
    return ok;
}

pub fn writeIndexed(csi: anytype, block: Block, base: u16, idx: u8, value: u32) u16 {
    const off = blockOff(block, base, idx) orelse return invalid_arg;
    csi.write32(off, value);
    return ok;
}

pub fn getReg(csi: anytype, off: u16, out: ?*u32) u16 {
    const dst = out orelse {
        csi.err("out_mask must not be nullptr");
        return null_ptr;
    };
    dst.* = csi.read32(off);
    return ok;
}

pub fn configureShortPacket(csi: anytype, threshold: u8, store_enable: bool) u16 {
    if (@as(u32, threshold) > gsct_shth_max) return invalid_arg;
    var gsct: u32 = @as(u32, threshold) & gsct_shth_mask;
    if (store_enable) gsct |= gsct_gfif;
    csi.write32(off_gsct, gsct);
    return ok;
}

pub fn readShortPacket(csi: anytype, out: ?*ShortPacket) u16 {
    const dst = out orelse {
        csi.err("out must not be nullptr");
        return null_ptr;
    };
    const gsst = csi.read32(off_gsst);
    if ((gsst & gsst_pnum_mask) >> 8 == 0) return empty;
    csi.write32(off_gsiu, gsiu_finc);
    const gsht = csi.read32(off_gsht);
    dst.* = .{
        .payload = @truncate(gsht & 0xFFFF),
        .data_type = @truncate((gsht >> 16) & 0x3F),
        .vc = @truncate((gsht >> 24) & 0x0F),
        .raw = gsht,
    };
    return ok;
}

pub fn clearFifo(csi: anytype) u16 {
    csi.write32(off_gsiu, gsiu_gfclr);
    var result: u16 = hw_timeout;
    var i: u16 = 0;
    while (i < gfclr_spin_max) : (i += 1) {
        if (csi.read32(off_gsst) & gsst_gcd != 0) {
            result = ok;
            break;
        }
    }
    // Release the request line regardless of outcome.
    csi.write32(off_gsiu, 0);
    return result;
}

// --- tests ---

const std = @import("std");
const st = @This();

const Fake = struct {
    regs: [0x300 / 4]u32 = @splat(0),
    errs: u8 = 0,
    writes: u8 = 0,
    gcd_after: ?u16 = null,
    gsst_reads: u16 = 0,

    pub fn read32(f: *Fake, off: u16) u32 {
        if (off == st.off_gsst) {
            f.gsst_reads += 1;
            if (f.gcd_after) |n| {
                if (f.gsst_reads >= n) return f.regs[off / 4] | st.gsst_gcd;
            }
        }
        return f.regs[off / 4];
    }
    pub fn write32(f: *Fake, off: u16, value: u32) void {
        f.writes += 1;
        f.regs[off / 4] = value;
    }
    pub fn err(f: *Fake, _: [*:0]const u8) void {
        f.errs += 1;
    }
};

test "lane status reads the per-lane register" {
    var f = Fake{};
    f.regs[0x090 / 4] = 0xABCD;
    var out: u32 = 0;
    try std.testing.expectEqual(st.ok, st.getIndexed(&f, .lane, st.off_dlst0, 1, &out));
    try std.testing.expectEqual(@as(u32, 0xABCD), out);
}

test "lane index past dl_max is invalid and touches nothing" {
    var f = Fake{};
    var out: u32 = 7;
    try std.testing.expectEqual(st.invalid_arg, st.getIndexed(&f, .lane, st.off_dlst0, 2, &out));
    try std.testing.expectEqual(st.invalid_arg, st.writeIndexed(&f, .lane, st.off_dlsc0, 2, 1));
    try std.testing.expectEqual(@as(u32, 7), out);
    try std.testing.expectEqual(@as(u8, 0), f.writes);
}

test "null out pointer logs and returns null_ptr" {
    var f = Fake{};
    try std.testing.expectEqual(st.null_ptr, st.getIndexed(&f, .vc, st.off_vcst0, 0, null));
    try std.testing.expectEqual(st.null_ptr, st.getReg(&f, st.off_pmst, null));
    try std.testing.expectEqual(st.null_ptr, st.readShortPacket(&f, null));
    try std.testing.expectEqual(@as(u8, 3), f.errs);
}

test "vc writes land at the 0x10 stride and vc 16 is rejected" {
    var f = Fake{};
    try std.testing.expectEqual(st.ok, st.writeIndexed(&f, .vc, st.off_vcie0, 15, 0x55));
    try std.testing.expectEqual(@as(u32, 0x55), f.regs[(0x108 + 15 * 0x10) / 4]);
    try std.testing.expectEqual(st.invalid_arg, st.writeIndexed(&f, .vc, st.off_vcie0, 16, 0x55));
}

test "short packet threshold above 15 is rejected" {
    var f = Fake{};
    try std.testing.expectEqual(st.invalid_arg, st.configureShortPacket(&f, 16, true));
    try std.testing.expectEqual(@as(u8, 0), f.writes);
}

test "short packet configure packs threshold and store enable" {
    var f = Fake{};
    try std.testing.expectEqual(st.ok, st.configureShortPacket(&f, 9, true));
    try std.testing.expectEqual(@as(u32, 0x0001_0009), f.regs[st.off_gsct / 4]);
    try std.testing.expectEqual(st.ok, st.configureShortPacket(&f, 3, false));
    try std.testing.expectEqual(@as(u32, 3), f.regs[st.off_gsct / 4]);
}

test "read short packet on an empty fifo returns empty" {
    var f = Fake{};
    var pkt: st.ShortPacket = undefined;
    try std.testing.expectEqual(st.empty, st.readShortPacket(&f, &pkt));
    try std.testing.expectEqual(@as(u8, 0), f.writes);
}

test "read short packet pulses FINC and decodes the header" {
    var f = Fake{};
    f.regs[st.off_gsst / 4] = 0x0200;
    f.regs[st.off_gsht / 4] = 0x0A12_BEEF;
    var pkt: st.ShortPacket = undefined;
    try std.testing.expectEqual(st.ok, st.readShortPacket(&f, &pkt));
    try std.testing.expectEqual(st.gsiu_finc, f.regs[st.off_gsiu / 4]);
    try std.testing.expectEqual(@as(u16, 0xBEEF), pkt.payload);
    try std.testing.expectEqual(@as(u8, 0x12), pkt.data_type);
    try std.testing.expectEqual(@as(u8, 0xA), pkt.vc);
    try std.testing.expectEqual(@as(u32, 0x0A12_BEEF), pkt.raw);
}

test "clear fifo succeeds once GCD sets and releases GSIU" {
    var f = Fake{ .gcd_after = 3 };
    try std.testing.expectEqual(st.ok, st.clearFifo(&f));
    try std.testing.expectEqual(@as(u16, 3), f.gsst_reads);
    try std.testing.expectEqual(@as(u32, 0), f.regs[st.off_gsiu / 4]);
}

test "clear fifo times out after the spin budget and still releases GSIU" {
    var f = Fake{};
    try std.testing.expectEqual(st.hw_timeout, st.clearFifo(&f));
    try std.testing.expectEqual(st.gfclr_spin_max, f.gsst_reads);
    try std.testing.expectEqual(@as(u32, 0), f.regs[st.off_gsiu / 4]);
    try std.testing.expectEqual(@as(u8, 2), f.writes);
}

test "ShortPacket matches the C layout" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(st.ShortPacket));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(st.ShortPacket, "data_type"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(st.ShortPacket, "raw"));
}
