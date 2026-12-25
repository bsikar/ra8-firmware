//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure CEU capture controller logic (HUM Ch 60) paired with ceu.zig.

const ceu_regs = @import("ceu_init_regs.zig");
const dma = @import("dma.zig");

const Config = ceu_regs.Config;
const ByteSwap = ceu_regs.ByteSwap;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const busy: u16 = 0x109;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const base_addr: usize = 0x4034_8000;
const plane_b_off: usize = 0x1000;
pub const mstp_ceu: u16 = (2 << 8) | 16;
pub const reset_spin: u32 = 256;
pub const align_mask: usize = 7;

pub const off_capsr: usize = 0x0000;
pub const off_capcr: usize = 0x0004;
pub const off_camor: usize = 0x0010;
pub const off_capwr: usize = 0x0014;
pub const off_crcntr: usize = 0x0028;
pub const off_crcmpr: usize = 0x002C;
pub const off_cflcr: usize = 0x0030;
pub const off_cfszr: usize = 0x0034;
pub const off_cdwdr: usize = 0x0038;
pub const off_cdayr: usize = 0x003C;
pub const off_cdacr: usize = 0x0040;
pub const off_cdbyr: usize = 0x0044;
pub const off_cdbcr: usize = 0x0048;
pub const off_cbdsr: usize = 0x004C;
pub const off_cfwcr: usize = 0x005C;
pub const off_clfcr: usize = 0x0060;
pub const off_cdocr: usize = 0x0064;
const off_ceier: usize = 0x0070;
pub const off_cetcr: usize = 0x0074;
const off_cstsr: usize = 0x007C;
pub const off_cdssr: usize = 0x0084;
pub const off_cdayr2: usize = 0x0090;
pub const off_cdacr2: usize = 0x0094;
pub const off_cdbyr2: usize = 0x0098;
pub const off_cdbcr2: usize = 0x009C;

pub const capsr_ce: u32 = 1 << 0;
pub const capsr_cpkil: u32 = 1 << 16;
pub const capcr_ctncp: u32 = 1 << 16;
pub const capcr_fdrp_shift: u5 = 24;
pub const capcr_fdrp_mask: u32 = 0xFF00_0000;
pub const crcntr_rc_rs_rvs: u32 = (1 << 0) | (1 << 1) | (1 << 4);
pub const crcmpr_ra: u32 = 1 << 0;
pub const cfwcr_fwe: u32 = 1 << 0;
pub const cfwcr_fwv_mask: u32 = 0xFFFF_FFE0;
pub const clfcr_lpf: u32 = 1 << 0;
pub const cdocr_cobs: u32 = 1 << 0;
pub const cdocr_cows: u32 = 1 << 1;
pub const cdocr_cols: u32 = 1 << 2;
const cstsr_cpton: u32 = 1 << 0;
pub const cstsr_cpfld: u32 = 1 << 16;
const cstsr_crst: u32 = 1 << 24;

pub const EventFn = *const fn (ctx: ?*anyopaque, event_mask: u32) callconv(.c) void;

pub const Status = extern struct {
    events: u32,
    data_size: u32,
    capturing: bool,
    reset_in_flight: bool,
    active_plane: u8,
    top_field: bool,
};

pub const Buffers = extern struct {
    y_top: ?[*]u8 = null,
    c_top: ?[*]u8 = null,
    y_bottom: ?[*]u8 = null,
    c_bottom: ?[*]u8 = null,
    y_top_2: ?[*]u8 = null,
    c_top_2: ?[*]u8 = null,
    y_bottom_2: ?[*]u8 = null,
    c_bottom_2: ?[*]u8 = null,
    bundle_size_bytes: u32 = 0,
};

pub const State = struct {
    func: ?EventFn = null,
    ctx: ?*anyopaque = null,
    int_enable: u32 = 0,
    image_area: u32 = 0,
    capture_format: u8 = 0,
    dma_buf: ?[*]u8 = null,
    dma_len: u32 = 0,
};

fn isAligned(ptr: ?[*]u8) bool {
    const p = ptr orelse return true;
    return (@intFromPtr(p) & align_mask) == 0;
}

pub fn validateBuffers(b: *const Buffers) u16 {
    const ptrs = [_]?[*]u8{
        b.y_top,   b.c_top,   b.y_bottom,   b.c_bottom,
        b.y_top_2, b.c_top_2, b.y_bottom_2, b.c_bottom_2,
    };
    for (ptrs) |p| {
        if (!isAligned(p)) return invalid_arg;
    }
    return ok;
}

fn ptrToU32(p: [*]u8) u32 {
    return @truncate(@intFromPtr(p));
}

fn programAddresses(hw: anytype, b: *const Buffers, plane: usize) void {
    const pairs = [_]struct { ptr: ?[*]u8, off: usize }{
        .{ .ptr = b.y_top, .off = off_cdayr },
        .{ .ptr = b.c_top, .off = off_cdacr },
        .{ .ptr = b.y_bottom, .off = off_cdbyr },
        .{ .ptr = b.c_bottom, .off = off_cdbcr },
        .{ .ptr = b.y_top_2, .off = off_cdayr2 },
        .{ .ptr = b.c_top_2, .off = off_cdacr2 },
        .{ .ptr = b.y_bottom_2, .off = off_cdbyr2 },
        .{ .ptr = b.c_bottom_2, .off = off_cdbcr2 },
    };
    for (pairs) |entry| {
        if (entry.ptr) |ptr| hw.write32(plane + entry.off, ptrToU32(ptr));
    }
    if (b.bundle_size_bytes != 0) {
        hw.write32(plane + off_cbdsr, b.bundle_size_bytes & ~@as(u32, align_mask));
    }
}

pub fn waitIdle(hw: anytype) u16 {
    var i: u32 = 0;
    while (i < reset_spin) : (i += 1) {
        const cstsr = hw.read32(off_cstsr);
        const capsr = hw.read32(off_capsr);
        const idle = ((cstsr & cstsr_cpton) == 0) and ((capsr & capsr_cpkil) == 0);
        if (hw.waitEval(off_cstsr, i, idle)) return ok;
    }
    return hw_timeout;
}

pub fn init(hw: anytype, st: *State, cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse {
        hw.err("cfg must not be nullptr");
        return null_ptr;
    };
    if (cfg.capture_mode == ceu_regs.capture_continuous and cfg.capture_format != 0) {
        return invalid_arg;
    }
    if (cfg.dst_stride == 0 and hw.minStrideBytes(cfg) == 0 and cfg.capture_format != ceu_regs.fmt_data_enable) {
        return invalid_arg;
    }
    const mst_err = hw.mstpEnable(mstp_ceu);
    if (mst_err != ok) {
        hw.errVal("ceu_init: mstp enable", mst_err);
        return mst_err;
    }
    const idle_err = waitIdle(hw);
    if (idle_err != ok) {
        hw.errVal("ceu_init: wait idle", idle_err);
        return idle_err;
    }
    hw.programFormat(cfg);
    hw.programGeometry(cfg);
    hw.programDestination(cfg);
    st.int_enable = cfg.interrupts;
    st.image_area = cfg.image_area_size;
    st.capture_format = cfg.capture_format;
    hw.write32(off_ceier, st.int_enable);
    hw.infoVal("ceu_init width", cfg.width_px);
    return ok;
}

pub fn deinit(hw: anytype, st: *State) u16 {
    hw.write32(off_ceier, 0);
    hw.write32(off_capsr, capsr_cpkil);
    st.func = null;
    st.ctx = null;
    st.int_enable = 0;
    st.image_area = 0;
    st.dma_buf = null;
    st.dma_len = 0;
    return hw.mstpDisable(mstp_ceu);
}

pub fn reset(hw: anytype) u16 {
    hw.write32(off_capsr, capsr_cpkil);
    return waitIdle(hw);
}

pub fn getStatus(hw: anytype, out_opt: ?*u32) u16 {
    const out = out_opt orelse {
        hw.err("out_mask must not be nullptr");
        return null_ptr;
    };
    out.* = hw.read32(off_cetcr);
    return ok;
}

pub fn clearStatus(hw: anytype, mask: u32) u16 {
    hw.write32(off_cetcr, hw.read32(off_cetcr) & ~mask);
    return ok;
}

pub fn statusSnapshot(hw: anytype, out_opt: ?*Status) u16 {
    const out = out_opt orelse {
        hw.err("out must not be nullptr");
        return null_ptr;
    };
    const cstsr = hw.read32(off_cstsr);
    const capsr = hw.read32(off_capsr);
    out.* = .{
        .events = hw.read32(off_cetcr),
        .data_size = hw.read32(off_cdssr),
        .capturing = (cstsr & cstsr_cpton) != 0,
        .reset_in_flight = (capsr & capsr_cpkil) != 0,
        .active_plane = if ((cstsr & cstsr_crst) != 0) 1 else 0,
        .top_field = (cstsr & cstsr_cpfld) != 0,
    };
    return ok;
}

pub fn dataSizeGet(hw: anytype, out_opt: ?*u32) u16 {
    const out = out_opt orelse {
        hw.err("out_bytes must not be nullptr");
        return null_ptr;
    };
    out.* = hw.read32(off_cdssr);
    return ok;
}

pub fn interruptsSet(hw: anytype, st: *State, mask: u32) u16 {
    st.int_enable = mask;
    hw.write32(off_ceier, mask);
    return ok;
}

pub fn dispatch(hw: anytype, st: *const State) void {
    const pending = hw.read32(off_cetcr);
    const current = hw.read32(off_cetcr);
    hw.write32(off_cetcr, current & ~pending);
    if (st.func) |f| f(st.ctx, pending & st.int_enable);
}

fn armCapture(hw: anytype, st: *const State, bufs: *const Buffers) u16 {
    if ((hw.read32(off_cstsr) & cstsr_cpton) != 0) return busy;
    if ((hw.read32(off_capsr) & capsr_cpkil) != 0) return busy;
    if (st.capture_format == ceu_regs.fmt_data_enable) {
        if (st.image_area != 0) {
            if (bufs.y_top) |y_top| {
                const upper = ptrToU32(y_top) +% st.image_area -% 1;
                hw.write32(off_cfwcr, cfwcr_fwe | (upper & cfwcr_fwv_mask));
            }
        }
    } else {
        hw.write32(off_cfwcr, 0);
    }
    programAddresses(hw, bufs, 0);
    hw.write32(off_cetcr, 0);
    hw.write32(off_capsr, capsr_ce);
    return ok;
}

pub fn captureArm(hw: anytype, st: *const State, buf_opt: ?[*]u8) u16 {
    const buf = buf_opt orelse {
        hw.err("buffer must not be nullptr");
        return null_ptr;
    };
    if ((@intFromPtr(buf) & align_mask) != 0) return invalid_arg;
    const bufs = Buffers{ .y_top = buf, .c_top = buf };
    const err = armCapture(hw, st, &bufs);
    if (err != ok) return err;
    hw.infoVal("ceu_capture_start buf", ptrToU32(buf));
    return ok;
}

pub fn captureStartEx(hw: anytype, st: *const State, bufs_opt: ?*const Buffers) u16 {
    const bufs = bufs_opt orelse {
        hw.err("bufs must not be nullptr");
        return null_ptr;
    };
    if (bufs.y_top == null) {
        hw.err("bufs->y_top must not be nullptr");
        return null_ptr;
    }
    const err = validateBuffers(bufs);
    if (err != ok) return err;
    return armCapture(hw, st, bufs);
}

pub fn planeBProgram(hw: anytype, bufs_opt: ?*const Buffers) u16 {
    if (bufs_opt) |b| {
        const err = validateBuffers(b);
        if (err != ok) return err;
    }
    const mirror_offs = [_]usize{
        off_camor, off_capwr, off_cflcr, off_cfszr, off_cdwdr,  off_cdayr,  off_cdacr,  off_cdbyr,
        off_cdbcr, off_cbdsr, off_clfcr, off_cdocr, off_cdayr2, off_cdacr2, off_cdbyr2, off_cdbcr2,
    };
    for (mirror_offs) |off| {
        hw.write32(plane_b_off + off, hw.read32(off));
    }
    if (bufs_opt) |b| programAddresses(hw, b, plane_b_off);
    hw.write32(off_crcntr, crcntr_rc_rs_rvs);
    return ok;
}

pub fn firewallSet(hw: anytype, enable: bool, upper_bound: u32) u16 {
    hw.write32(off_cfwcr, if (enable) (cfwcr_fwe | (upper_bound & cfwcr_fwv_mask)) else 0);
    return ok;
}

pub fn byteSwapSet(hw: anytype, swap_opt: ?*const ByteSwap) u16 {
    const swap = swap_opt orelse {
        hw.err("swap must not be nullptr");
        return null_ptr;
    };
    var v = hw.read32(off_cdocr) & ~(cdocr_cobs | cdocr_cows | cdocr_cols);
    if (swap.swap_8_bit) v |= cdocr_cobs;
    if (swap.swap_16_bit) v |= cdocr_cows;
    if (swap.swap_32_bit) v |= cdocr_cols;
    hw.write32(off_cdocr, v);
    return ok;
}

pub fn dmaPump(hw: anytype, channel: u8, src_opt: ?[*]const u8, dst_opt: ?[*]u8, bytes: u32) u16 {
    const src = src_opt orelse {
        hw.err("src must not be nullptr");
        return null_ptr;
    };
    const dst = dst_opt orelse {
        hw.err("dst must not be nullptr");
        return null_ptr;
    };
    const words = bytes >> 2;
    if (bytes == 0 or (bytes & 3) != 0 or words > 0xFFFF) return invalid_arg;
    const cfg = dma.Config{
        .src = @truncate(@intFromPtr(src)),
        .dst = @truncate(@intFromPtr(dst)),
        .count = @intCast(words),
        .width = dma.width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    return hw.dmacStart(channel, &cfg);
}

pub fn setDmaBuffer(hw: anytype, st: *State, buf_opt: ?[*]u8, len: u32) u16 {
    const buf = buf_opt orelse {
        hw.err("buf must not be nullptr");
        return null_ptr;
    };
    if (len == 0 or (@intFromPtr(buf) & align_mask) != 0) return invalid_arg;
    st.dma_buf = buf;
    st.dma_len = len;
    hw.infoVal("ceu_set_dma_buffer len", len);
    return ok;
}

pub fn captureStart(hw: anytype, st: *const State, num_frames: u32) u16 {
    const buf = st.dma_buf orelse return invalid_state;
    var capcr = hw.read32(off_capcr);
    if (num_frames == 0) capcr |= capcr_ctncp else capcr &= ~capcr_ctncp;
    hw.write32(off_capcr, capcr);
    return captureArm(hw, st, buf);
}

const std = @import("std");
const ceu = @This();

const FakeHw = struct {
    plane_a: [64]u32 = @splat(0),
    plane_b: [64]u32 = @splat(0),

    fn sliceFor(self: anytype, off: usize) *u32 {
        if (off >= ceu.plane_b_off) return &self.plane_b[(off - ceu.plane_b_off) / 4];
        return &self.plane_a[off / 4];
    }

    pub fn read32(self: *const FakeHw, off: usize) u32 {
        if (off >= ceu.plane_b_off) return self.plane_b[(off - ceu.plane_b_off) / 4];
        return self.plane_a[off / 4];
    }
    pub fn write32(self: *FakeHw, off: usize, val: u32) void {
        self.sliceFor(off).* = val;
    }
    pub fn waitEval(_: *const FakeHw, _: usize, _: u32, cond: bool) bool {
        return cond;
    }
    pub fn mstpEnable(_: *FakeHw, _: u16) u16 {
        return ceu.ok;
    }
    pub fn mstpDisable(_: *FakeHw, _: u16) u16 {
        return ceu.ok;
    }
    pub fn dmacStart(_: *FakeHw, _: u8, _: anytype) u16 {
        return ceu.ok;
    }
    pub fn minStrideBytes(_: *FakeHw, _: *const ceu.Config) u32 {
        return 640;
    }
    pub fn programFormat(_: *FakeHw, _: *const ceu.Config) void {}
    pub fn programGeometry(_: *FakeHw, _: *const ceu.Config) void {}
    pub fn programDestination(_: *FakeHw, _: *const ceu.Config) void {}
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "ceu init, status snapshot, capture arm, plane b mirror, dma buffer" {
    var hw = FakeHw{};
    var st = ceu.State{};
    var cfg = std.mem.zeroes(ceu.Config);
    cfg.width_px = 320;
    cfg.height_px = 240;
    cfg.interrupts = 0x201;

    try std.testing.expectEqual(ceu.null_ptr, ceu.init(&hw, &st, null));
    try std.testing.expectEqual(ceu.ok, ceu.init(&hw, &st, &cfg));
    try std.testing.expectEqual(@as(u32, 0x201), hw.read32(ceu.off_ceier));

    var align_buf: [64]u8 align(16) = @splat(0);
    try std.testing.expectEqual(ceu.ok, ceu.captureArm(&hw, &st, &align_buf));
    try std.testing.expectEqual(ceu.capsr_ce, hw.read32(ceu.off_capsr));

    hw.write32(ceu.off_cstsr, ceu.cstsr_cpton | ceu.cstsr_crst);
    var snap: ceu.Status = undefined;
    try std.testing.expectEqual(ceu.ok, ceu.statusSnapshot(&hw, &snap));
    try std.testing.expect(snap.capturing);
    try std.testing.expectEqual(@as(u8, 1), snap.active_plane);

    hw.write32(ceu.off_camor, 0x1234_5678);
    try std.testing.expectEqual(ceu.ok, ceu.planeBProgram(&hw, null));
    try std.testing.expectEqual(@as(u32, 0x1234_5678), hw.read32(ceu.plane_b_off + ceu.off_camor));
    try std.testing.expectEqual(ceu.ok, ceu.deinit(&hw, &st));
}

test "ceu dmaPump rejects count overflow above u16 words and data-enable arms firewall" {
    var hw = FakeHw{};
    var st = ceu.State{ .capture_format = ceu_regs.fmt_data_enable, .image_area = 256 };
    var src_buf: [16]u8 align(16) = @splat(0);
    var dst_buf: [16]u8 align(16) = @splat(0);

    try std.testing.expectEqual(ceu.invalid_arg, ceu.dmaPump(&hw, 0, &src_buf, &dst_buf, 0));
    try std.testing.expectEqual(ceu.invalid_arg, ceu.dmaPump(&hw, 0, &src_buf, &dst_buf, 6));
    try std.testing.expectEqual(ceu.invalid_arg, ceu.dmaPump(&hw, 0, &src_buf, &dst_buf, 65536 * 4));
    try std.testing.expectEqual(ceu.ok, ceu.dmaPump(&hw, 0, &src_buf, &dst_buf, 65535 * 4));

    const bufs = ceu.Buffers{ .y_top = &dst_buf };
    try std.testing.expectEqual(ceu.ok, ceu.captureStartEx(&hw, &st, &bufs));
    try std.testing.expect((hw.read32(ceu.off_cfwcr) & ceu.cfwcr_fwe) != 0);
}
