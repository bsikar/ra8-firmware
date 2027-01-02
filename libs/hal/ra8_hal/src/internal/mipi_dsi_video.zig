//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI DSI-2 video-mode surface (RA8FW-652): video configure / start /
//! stop and the compact set_video_timing wrapper, ported from
//! ra8_mipi_dsi_dispatch. Registers, logging and the bounded status poll
//! go through a `dsi` ops value (offsets from the DSI base) so host tests
//! can use a fake.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const null_ptr: u16 = 0x504;

const off_vmset0r: u16 = 0x400;
const off_vmset1r: u16 = 0x404;
pub const off_vmsr: u16 = 0x410;
pub const off_vmscr: u16 = 0x414;
const off_vmppsetr: u16 = 0x420;
const off_vmvssetr: u16 = 0x428;
const off_vmvpsetr: u16 = 0x42C;
const off_vmhssetr: u16 = 0x430;
const off_vmhpsetr: u16 = 0x434;

const vmset0_vstart: u32 = 1 << 0;
const vmset0_vstop: u32 = 1 << 1;
const vmset0_hsanolp: u32 = 1 << 8;
pub const vmset0_hbpnolp: u32 = 1 << 9;
const vmset0_hfpnolp: u32 = 1 << 10;
const vmsr_virdy: u32 = 1 << 4;
const vmsr_stop: u32 = 1 << 8;
pub const vmsr_clear_all: u32 = 0x00D0_0111;

const vmset1_dly_mask: u32 = 0x3FFC;
const vmpp_txesync: u32 = 1 << 15;
const vmpp_dt_mask: u32 = 0x3F << 16;
const vmpp_vc_mask: u32 = 0x3 << 22;
const sync_mask: u32 = 0x0FFF;
const porch_mask: u32 = 0x1FFF;
const active_hi_mask: u32 = 0x7FFF << 16;
const porch_hi_mask: u32 = 0x1FFF << 16;
const pol_bit: u32 = 1 << 15;

/// Virtual channel 3, the highest MIPI-DSI virtual channel.
pub const vc_max: u8 = 3;
/// MIPI-DSI pixel data type for packed RGB888.
const dt_rgb888: u8 = 0x3E;
/// Register-width caps used by set_video_timing.
const max_sync: u16 = 0x0FFF;
const max_porch: u16 = 0x1FFF;
const max_active: u16 = 0x7FFF;

/// Mirrors `ra8_mipi_dsi_video_cfg_t` (26 B, 1-byte enums).
pub const VideoCfg = extern struct {
    pixel_format: u8 = 0,
    virtual_channel: u8 = 0,
    sync_pulse: bool = false,
    hsa_no_lp: bool = false,
    hbp_no_lp: bool = false,
    hfp_no_lp: bool = false,
    vsync_active_high: bool = false,
    hsync_active_high: bool = false,
    vertical_sync_lines: u16 = 0,
    vertical_active_lines: u16 = 0,
    vertical_back_porch: u16 = 0,
    vertical_front_porch: u16 = 0,
    horizontal_sync_lines: u16 = 0,
    horizontal_active_pixels: u16 = 0,
    horizontal_back_porch: u16 = 0,
    horizontal_front_porch: u16 = 0,
    video_mode_delay: u16 = 0,
};

/// Mirrors `ra8_mipi_dsi_video_timing_t` (16 B).
pub const VideoTiming = extern struct {
    horizontal_sync: u16 = 0,
    horizontal_back_porch: u16 = 0,
    horizontal_active: u16 = 0,
    horizontal_front_porch: u16 = 0,
    vertical_sync: u16 = 0,
    vertical_back_porch: u16 = 0,
    vertical_active: u16 = 0,
    vertical_front_porch: u16 = 0,
};

fn flag(set: bool, bit: u32) u32 {
    return if (set) bit else 0;
}

/// Low field in bits [n:0], high field shifted to 16, optional polarity.
fn pair(lo: u16, lo_mask: u32, hi: u16, hi_mask: u32) u32 {
    return (@as(u32, lo) & lo_mask) | ((@as(u32, hi) << 16) & hi_mask);
}

pub fn vmset1Word(c: *const VideoCfg) u32 {
    return (@as(u32, c.video_mode_delay) << 2) & vmset1_dly_mask;
}

pub fn vmppWord(c: *const VideoCfg) u32 {
    const dt = (@as(u32, c.pixel_format) << 16) & vmpp_dt_mask;
    const vc = (@as(u32, c.virtual_channel) << 22) & vmpp_vc_mask;
    return dt | vc | flag(c.sync_pulse, vmpp_txesync);
}

pub fn vmvsWord(c: *const VideoCfg) u32 {
    const w = pair(c.vertical_sync_lines, sync_mask, c.vertical_active_lines, active_hi_mask);
    return w | flag(c.vsync_active_high, pol_bit);
}

pub fn vmvpWord(c: *const VideoCfg) u32 {
    return pair(c.vertical_back_porch, porch_mask, c.vertical_front_porch, porch_hi_mask);
}

pub fn vmhsWord(c: *const VideoCfg) u32 {
    const w = pair(c.horizontal_sync_lines, sync_mask, c.horizontal_active_pixels, active_hi_mask);
    return w | flag(c.hsync_active_high, pol_bit);
}

pub fn vmhpWord(c: *const VideoCfg) u32 {
    return pair(c.horizontal_back_porch, porch_mask, c.horizontal_front_porch, porch_hi_mask);
}

pub fn vmset0StartWord(c: *const VideoCfg) u32 {
    return vmset0_vstart | flag(c.hsa_no_lp, vmset0_hsanolp) |
        flag(c.hbp_no_lp, vmset0_hbpnolp) | flag(c.hfp_no_lp, vmset0_hfpnolp);
}

pub fn configure(dsi: anytype, cfg: ?*const VideoCfg) u16 {
    const c = cfg orelse {
        dsi.err("vcfg must not be nullptr");
        return null_ptr;
    };
    if (c.virtual_channel > vc_max) return invalid_arg;
    dsi.write32(off_vmset1r, vmset1Word(c));
    dsi.write32(off_vmppsetr, vmppWord(c));
    dsi.write32(off_vmvssetr, vmvsWord(c));
    dsi.write32(off_vmvpsetr, vmvpWord(c));
    dsi.write32(off_vmhssetr, vmhsWord(c));
    dsi.write32(off_vmhpsetr, vmhpWord(c));
    return ok;
}

pub fn start(dsi: anytype, cfg: ?*const VideoCfg) u16 {
    const c = cfg orelse {
        dsi.err("vcfg must not be nullptr");
        return null_ptr;
    };
    dsi.write32(off_vmset0r, vmset0StartWord(c));
    return dsi.waitEq(off_vmsr, vmsr_virdy, vmsr_virdy);
}

pub fn stop(dsi: anytype) u16 {
    dsi.write32(off_vmset0r, vmset0_vstop);
    const rc = dsi.waitEq(off_vmsr, vmsr_stop, vmsr_stop);
    if (rc == ok) dsi.write32(off_vmscr, vmsr_clear_all);
    return rc;
}

pub fn timingInRange(t: *const VideoTiming) bool {
    if (t.horizontal_sync > max_sync or t.vertical_sync > max_sync) return false;
    if (t.horizontal_back_porch > max_porch or t.horizontal_front_porch > max_porch) return false;
    if (t.vertical_back_porch > max_porch or t.vertical_front_porch > max_porch) return false;
    return t.horizontal_active <= max_active and t.vertical_active <= max_active;
}

/// Full config with the driver defaults: RGB888 on VC0, no sync pulse,
/// blanking kept HS, both syncs active high, no start delay.
pub fn defaultCfg(t: *const VideoTiming) VideoCfg {
    return .{
        .pixel_format = dt_rgb888,
        .virtual_channel = 0,
        .sync_pulse = false,
        .hsa_no_lp = true,
        .hbp_no_lp = true,
        .hfp_no_lp = true,
        .vsync_active_high = true,
        .hsync_active_high = true,
        .vertical_sync_lines = t.vertical_sync,
        .vertical_active_lines = t.vertical_active,
        .vertical_back_porch = t.vertical_back_porch,
        .vertical_front_porch = t.vertical_front_porch,
        .horizontal_sync_lines = t.horizontal_sync,
        .horizontal_active_pixels = t.horizontal_active,
        .horizontal_back_porch = t.horizontal_back_porch,
        .horizontal_front_porch = t.horizontal_front_porch,
        .video_mode_delay = 0,
    };
}

pub fn setVideoTiming(dsi: anytype, timing: ?*const VideoTiming) u16 {
    const t = timing orelse {
        dsi.err("timing must not be nullptr");
        return null_ptr;
    };
    if (!timingInRange(t)) return invalid_arg;
    const v = defaultCfg(t);
    return configure(dsi, &v);
}

const std = @import("std");
const vd = @This();

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const hw_timeout: u16 = 0x203;

const Fake = struct {
    regs: [0x440 / 4]u32 = @splat(0),
    errs: u8 = 0,
    waits: u8 = 0,
    wait_mask: u32 = 0,

    pub fn write32(f: *Fake, off: u16, value: u32) void {
        f.regs[off / 4] = value;
    }
    pub fn waitEq(f: *Fake, off: u16, mask: u32, want: u32) u16 {
        f.waits += 1;
        f.wait_mask = mask;
        return if (f.regs[off / 4] & mask == want) vd.ok else hw_timeout;
    }
    pub fn err(f: *Fake, _: [:0]const u8) void {
        f.errs += 1;
    }
    fn reg(f: *const Fake, off: u16) u32 {
        return f.regs[off / 4];
    }
};

fn sampleCfg() vd.VideoCfg {
    return .{
        .pixel_format = vd.dt_rgb888,
        .virtual_channel = 1,
        .sync_pulse = true,
        .hsa_no_lp = true,
        .hbp_no_lp = false,
        .hfp_no_lp = true,
        .vsync_active_high = true,
        .hsync_active_high = false,
        .vertical_sync_lines = 4,
        .vertical_active_lines = 600,
        .vertical_back_porch = 8,
        .vertical_front_porch = 6,
        .horizontal_sync_lines = 12,
        .horizontal_active_pixels = 1024,
        .horizontal_back_porch = 64,
        .horizontal_front_porch = 32,
        .video_mode_delay = 5,
    };
}

const sample_timing = vd.VideoTiming{
    .horizontal_sync = 12,
    .horizontal_back_porch = 64,
    .horizontal_active = 1024,
    .horizontal_front_porch = 32,
    .vertical_sync = 4,
    .vertical_back_porch = 8,
    .vertical_active = 600,
    .vertical_front_porch = 6,
};

test "struct layouts match the C header" {
    try expectEqual(@as(usize, 26), @sizeOf(vd.VideoCfg));
    try expectEqual(@as(usize, 8), @offsetOf(vd.VideoCfg, "vertical_sync_lines"));
    try expectEqual(@as(usize, 16), @sizeOf(vd.VideoTiming));
}

test "configure writes all six video-mode words" {
    var f = Fake{};
    const c = sampleCfg();
    try expectEqual(vd.ok, vd.configure(&f, &c));
    try expectEqual(@as(u32, 0x0000_0014), f.reg(vd.off_vmset1r));
    try expectEqual(@as(u32, 0x007E_8000), f.reg(vd.off_vmppsetr));
    try expectEqual(@as(u32, 0x0258_8004), f.reg(vd.off_vmvssetr));
    try expectEqual(@as(u32, 0x0006_0008), f.reg(vd.off_vmvpsetr));
    try expectEqual(@as(u32, 0x0400_000C), f.reg(vd.off_vmhssetr));
    try expectEqual(@as(u32, 0x0020_0040), f.reg(vd.off_vmhpsetr));
}

test "configure masks oversized fields to register width" {
    var f = Fake{};
    var c = sampleCfg();
    c.horizontal_sync_lines = 0xFFFF;
    c.horizontal_active_pixels = 0xFFFF;
    c.video_mode_delay = 0xFFFF;
    c.vertical_front_porch = 0xFFFF;
    try expectEqual(vd.ok, vd.configure(&f, &c));
    try expectEqual(@as(u32, 0x7FFF_0FFF), f.reg(vd.off_vmhssetr));
    try expectEqual(@as(u32, 0x3FFC), f.reg(vd.off_vmset1r));
    try expectEqual(@as(u32, 0x1FFF_0008), f.reg(vd.off_vmvpsetr));
}

test "configure rejects null and an out-of-range virtual channel" {
    var f = Fake{};
    try expectEqual(vd.null_ptr, vd.configure(&f, null));
    try expectEqual(@as(u8, 1), f.errs);
    var c = sampleCfg();
    c.virtual_channel = 4;
    try expectEqual(vd.invalid_arg, vd.configure(&f, &c));
    try expectEqual(@as(u32, 0), f.reg(vd.off_vmppsetr));
}

test "start sets VSTART with the no-LP bits and waits on VIRDY" {
    var f = Fake{};
    const c = sampleCfg();
    f.regs[vd.off_vmsr / 4] = vd.vmsr_virdy;
    try expectEqual(vd.ok, vd.start(&f, &c));
    const want = vd.vmset0_vstart | vd.vmset0_hsanolp | vd.vmset0_hfpnolp;
    try expectEqual(want, f.reg(vd.off_vmset0r));
    try expectEqual(vd.vmsr_virdy, f.wait_mask);
}

test "start passes a poll timeout through and rejects null" {
    var f = Fake{};
    const c = sampleCfg();
    try expectEqual(hw_timeout, vd.start(&f, &c));
    try expectEqual(vd.null_ptr, vd.start(&f, null));
    try expectEqual(@as(u8, 1), f.waits);
    try expectEqual(@as(u8, 1), f.errs);
}

test "stop requests VSTOP and clears VMSCR only once stopped" {
    var f = Fake{};
    try expectEqual(hw_timeout, vd.stop(&f));
    try expectEqual(vd.vmset0_vstop, f.reg(vd.off_vmset0r));
    try expectEqual(@as(u32, 0), f.reg(vd.off_vmscr));
    f.regs[vd.off_vmsr / 4] = vd.vmsr_stop;
    try expectEqual(vd.ok, vd.stop(&f));
    try expectEqual(vd.vmsr_clear_all, f.reg(vd.off_vmscr));
}

test "set_video_timing applies the RGB888 VC0 defaults" {
    var f = Fake{};
    try expectEqual(vd.ok, vd.setVideoTiming(&f, &sample_timing));
    try expectEqual(@as(u32, 0), f.reg(vd.off_vmset1r));
    try expectEqual(@as(u32, 0x003E_0000), f.reg(vd.off_vmppsetr));
    try expectEqual(@as(u32, 0x0258_8004), f.reg(vd.off_vmvssetr));
    try expectEqual(@as(u32, 0x0400_800C), f.reg(vd.off_vmhssetr));
    try expectEqual(@as(u32, 0x0020_0040), f.reg(vd.off_vmhpsetr));
}

test "set_video_timing range-checks every field and rejects null" {
    var f = Fake{};
    try expectEqual(vd.null_ptr, vd.setVideoTiming(&f, null));
    var t = sample_timing;
    t.vertical_sync = vd.max_sync + 1;
    try expectEqual(vd.invalid_arg, vd.setVideoTiming(&f, &t));
    t = sample_timing;
    t.horizontal_front_porch = vd.max_porch + 1;
    try expectEqual(vd.invalid_arg, vd.setVideoTiming(&f, &t));
    t = sample_timing;
    t.vertical_active = vd.max_active + 1;
    try expectEqual(vd.invalid_arg, vd.setVideoTiming(&f, &t));
    t = .{ .horizontal_sync = vd.max_sync, .horizontal_back_porch = vd.max_porch, .horizontal_active = vd.max_active, .horizontal_front_porch = vd.max_porch, .vertical_sync = vd.max_sync, .vertical_back_porch = vd.max_porch, .vertical_active = vd.max_active, .vertical_front_porch = vd.max_porch };
    try expectEqual(vd.ok, vd.setVideoTiming(&f, &t));
    try expect(f.reg(vd.off_vmppsetr) != 0);
}
