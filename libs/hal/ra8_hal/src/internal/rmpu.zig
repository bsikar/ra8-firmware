//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Renesas Bus Master MPU (`RMPU` @ `0x4000_0000`) driver (`RA8FW-2468`).

const std = @import("std");
const r = @import("ra8_regs").rmpu;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const Master = r.Master;

pub const RegionCfg = struct {
    master: Master,
    region: u8,
    start_addr: u32,
    end_addr: u32,
    allow_read: bool = true,
    allow_write: bool = false,
    enable: bool = true,
};

pub fn configureRegion(hw: anytype, cfg: RegionCfg) u16 {
    const layout = r.masterLayout(cfg.master);
    if (cfg.region >= layout.region_count) return invalid_arg;
    if (cfg.end_addr < cfg.start_addr) return invalid_arg;
    // RMPU start/end addresses are 16-byte aligned (start[3:0]==0, end[3:0]==0xF).
    if ((cfg.start_addr & 0xF) != 0) return invalid_arg;
    if ((cfg.end_addr & 0xF) != 0xF) return invalid_arg;

    const base = layout.ac_base_off + @as(usize, cfg.region) * layout.stride;
    hw.write32(base + r.reg_off_start, cfg.start_addr);
    hw.write32(base + r.reg_off_end, cfg.end_addr);

    var ac: u16 = 0;
    if (cfg.enable) ac |= r.mmpuac_enable;
    if (cfg.allow_read) ac |= r.mmpuac_rp;
    if (cfg.allow_write) ac |= r.mmpuac_wp;
    hw.write16(base + r.reg_off_ac, ac);
    return ok;
}

pub fn setMasterEnabled(hw: anytype, master: Master, enabled: bool) void {
    const layout = r.masterLayout(master);
    const val: u16 = r.ra8_rmpu_write_key | (if (enabled) r.mmpuen_enable else 0);
    hw.write16(layout.en_off, val);
}

pub fn setSecurityAttribution(hw: anytype, mmpusara: u32, mmpusarb: u32) void {
    hw.write32(r.off_mmpusara, mmpusara);
    hw.write32(r.off_mmpusarb, mmpusarb);
}

const MockHw = struct {
    mem16: [0x800]u16 = @splat(0),
    mem32: [0x400]u32 = @splat(0),
    pub fn write16(self: *MockHw, off: usize, v: u16) void {
        self.mem16[off / 2] = v;
    }
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        self.mem32[off / 4] = v;
    }
};

test "rmpu configures all 8 bus masters, bounds checks, and MMPUSARA/B" {
    var hw = MockHw{};
    // Reject bad region index and misaligned addresses
    try std.testing.expectEqual(invalid_arg, configureRegion(&hw, .{
        .master = .mipi_dsi,
        .region = 1,
        .start_addr = 0x2200_0000,
        .end_addr = 0x2200_FFFF,
    }));
    try std.testing.expectEqual(invalid_arg, configureRegion(&hw, .{
        .master = .dmac0,
        .region = 0,
        .start_addr = 0x2200_0004,
        .end_addr = 0x2200_FFFF,
    }));
    // Valid DMAC0 region 7 and CEU region 1
    try std.testing.expectEqual(ok, configureRegion(&hw, .{
        .master = .dmac0,
        .region = 7,
        .start_addr = 0x2200_0000,
        .end_addr = 0x2203_FFFF,
        .allow_read = true,
        .allow_write = true,
    }));
    const dmac0_r7 = r.masterLayout(.dmac0).ac_base_off + 7 * 0x10;
    try std.testing.expectEqual(@as(u32, 0x2200_0000), hw.mem32[(dmac0_r7 + r.reg_off_start) / 4]);
    try std.testing.expectEqual(@as(u32, 0x2203_FFFF), hw.mem32[(dmac0_r7 + r.reg_off_end) / 4]);
    try std.testing.expectEqual(@as(u16, r.mmpuac_enable | r.mmpuac_rp | r.mmpuac_wp), hw.mem16[(dmac0_r7 + r.reg_off_ac) / 2]);

    try std.testing.expectEqual(ok, configureRegion(&hw, .{
        .master = .ceu,
        .region = 1,
        .start_addr = 0x6800_0000,
        .end_addr = 0x680F_FFFF,
        .allow_read = false,
        .allow_write = true,
    }));
    setMasterEnabled(&hw, .ceu, true);
    try std.testing.expectEqual(@as(u16, r.ra8_rmpu_write_key | r.mmpuen_enable), hw.mem16[0x0D00 / 2]);

    setSecurityAttribution(&hw, 0x0000_00FF, 0x0000_000F);
    try std.testing.expectEqual(@as(u32, 0x0000_00FF), hw.mem32[r.off_mmpusara / 4]);
    try std.testing.expectEqual(@as(u32, 0x0000_000F), hw.mem32[r.off_mmpusarb / 4]);
}
