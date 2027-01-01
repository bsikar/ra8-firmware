//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure `ETHERC0`/`EDMAC0` driver for RA8E1 10/100 Ethernet (`RA8FW-2475`).

const std = @import("std");
const r = @import("ra8_regs").etherc0;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;

pub const Config = struct {
    mac: [6]u8,
    full_duplex: bool = true,
    speed_100m: bool = true,
    promiscuous: bool = false,
    max_frame_len: u16 = 1518,
    tx_ring_addr: u32,
    rx_ring_addr: u32,
};

pub fn init(hw: anytype, cfg: Config) u16 {
    if (cfg.max_frame_len < 64 or cfg.max_frame_len > 2048) return invalid_arg;
    if ((cfg.tx_ring_addr & 0xF) != 0 or (cfg.rx_ring_addr & 0xF) != 0) return invalid_arg;

    // Soft-reset EDMAC0 + ETHERC0, select 16-byte descriptors + little-endian.
    hw.write32(r.off_edmr, r.edmr_swr);
    hw.write32(r.off_edmr, r.edmr_dl_16b | r.edmr_de_little);

    // Program MAC address.
    const mahr: u32 = (@as(u32, cfg.mac[0]) << 24) | (@as(u32, cfg.mac[1]) << 16) | (@as(u32, cfg.mac[2]) << 8) | cfg.mac[3];
    const malr: u32 = (@as(u32, cfg.mac[4]) << 8) | cfg.mac[5];
    hw.write32(r.off_mahr, mahr);
    hw.write32(r.off_malr, malr);
    hw.write32(r.off_rflr, cfg.max_frame_len);
    hw.write32(r.off_fdr, 0x0000_0707); // 2 KB TX + 2 KB RX FIFO
    hw.write32(r.off_rmcr, 0x0000_0001); // Continuous RX
    hw.write32(r.off_tdlar, cfg.tx_ring_addr);
    hw.write32(r.off_rdlar, cfg.rx_ring_addr);

    var ecmr: u32 = r.ecmr_te | r.ecmr_re;
    if (cfg.full_duplex) ecmr |= r.ecmr_dm_full;
    if (cfg.speed_100m) ecmr |= r.ecmr_rtm_100m;
    if (cfg.promiscuous) ecmr |= r.ecmr_prm;
    hw.write32(r.off_ecmr, ecmr);
    return ok;
}

pub fn kickTx(hw: anytype) void {
    hw.write32(r.off_edtrr, r.edtrr_tr);
}

pub fn kickRx(hw: anytype) void {
    hw.write32(r.off_edrrr, r.edrrr_rr);
}

const MockHw = struct {
    regs: [0x80]u32 = @splat(0),
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        self.regs[off / 4] = v;
    }
    pub fn read32(self: *const MockHw, off: usize) u32 {
        return self.regs[off / 4];
    }
};

test "etherc0 init programs MAC, descriptors, ECMR, and kicks TX/RX" {
    var hw = MockHw{};
    try std.testing.expectEqual(invalid_arg, init(&hw, .{
        .mac = .{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 },
        .tx_ring_addr = 0x2000_0004,
        .rx_ring_addr = 0x2000_0100,
    }));
    try std.testing.expectEqual(ok, init(&hw, .{
        .mac = .{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 },
        .tx_ring_addr = 0x2000_0000,
        .rx_ring_addr = 0x2000_0100,
    }));
    try std.testing.expectEqual(@as(u32, 0x0211_2233), hw.read32(r.off_mahr));
    try std.testing.expectEqual(@as(u32, 0x0000_4455), hw.read32(r.off_malr));
    try std.testing.expectEqual(@as(u32, r.ecmr_te | r.ecmr_re | r.ecmr_dm_full | r.ecmr_rtm_100m), hw.read32(r.off_ecmr));
    kickTx(&hw);
    kickRx(&hw);
    try std.testing.expectEqual(r.edtrr_tr, hw.read32(r.off_edtrr));
    try std.testing.expectEqual(r.edrrr_rr, hw.read32(r.off_edrrr));
}
