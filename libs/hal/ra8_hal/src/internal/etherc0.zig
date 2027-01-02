//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure `ETHERC0`/`EDMAC0` driver for RA8E1 10/100 Ethernet (`RA8FW-2475`, `RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const r = regs.etherc0;
const device_map = regs.device_map;
const periph_alias = @import("periph_alias.zig");
const mmio_bus = @import("mmio_bus.zig");

pub const active_device: device_map.Ra8Device = if (@hasDecl(hal_options, "mcu_variant"))
    device_map.resolveDevice(hal_options.mcu_variant)
else
    .ra8d2;
pub const periph_ns_alias: bool = hal_options.periph_ns_alias;

pub fn baseAddrFor(dev: device_map.Ra8Device, ns: bool) ?usize {
    const m = device_map.mapFor(dev);
    if (m.eth_kind != .etherc0 or m.eth_base == 0) return null;
    return periph_alias.of(m.eth_base, ns);
}

pub const base_addr: usize = baseAddrFor(active_device, periph_ns_alias) orelse periph_alias.of(device_map.mapFor(.ra8e1).eth_base, periph_ns_alias);
pub const DefaultHw = mmio_bus.FixedMmio(base_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;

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

pub fn initHw(cfg: Config) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return init(defaultHw(), cfg);
}

pub fn kickTxHw() u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    kickTx(defaultHw());
    return ok;
}

pub fn kickRxHw() u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    kickRx(defaultHw());
    return ok;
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

test "etherc0 DefaultHw resolves RA8E1 EDMAC0/ETHERC0 base and rejects other MCUs" {
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8d2, false));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8p1, false));
    try std.testing.expectEqual(@as(?usize, 0x4035_4000), baseAddrFor(.ra8e1, false));
    try std.testing.expectEqual(@as(?usize, 0x5035_4000), baseAddrFor(.ra8e1, true));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra4t1, false));
    _ = defaultHw();
}
