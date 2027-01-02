//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure SSIE audio serial interface logic (HUM Ch 43) paired with ssie.zig.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const busy: u16 = 0x109;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

const ssie0_base: usize = 0x4025_D000;
pub const channel_stride: usize = 0x100;
pub const channel_count: usize = 2;
pub const fifo_depth: u8 = 32;
pub const thresh_max: u8 = 0x1F;
pub const reset_poll_max: u32 = 32;
pub const dma_ch_unused: u8 = 0xFF;

pub const mstp_table = [channel_count]u16{ (2 << 8) | 8, (2 << 8) | 7 };

const off_ssicr: usize = 0x00;
const off_ssisr: usize = 0x04;
pub const off_ssifcr: usize = 0x10;
pub const off_ssifsr: usize = 0x14;
pub const off_ssiftdr: usize = 0x18;
pub const off_ssifrdr: usize = 0x1C;
pub const off_ssiofr: usize = 0x20;
pub const off_ssiscr: usize = 0x24;

pub const mask_ren: u32 = 0x0000_0001;
const mask_ten: u32 = 0x0000_0002;
const mask_ren_ten: u32 = 0x0000_0003;
pub const mask_muen: u32 = 0x0000_0008;
pub const mask_ckdv: u32 = 0x0000_00F0;
pub const mask_del: u32 = 0x0000_0100;
pub const mask_pdta: u32 = 0x0000_0200;
pub const mask_sdta: u32 = 0x0000_0400;
pub const mask_spdp: u32 = 0x0000_0800;
pub const mask_lrckp: u32 = 0x0000_1000;
pub const mask_bckp: u32 = 0x0000_2000;
pub const mask_mst: u32 = 0x0000_4000;
pub const mask_swl: u32 = 0x0007_0000;
pub const mask_dwl: u32 = 0x0038_0000;
pub const mask_frm: u32 = 0x00C0_0000;
pub const mask_iien: u32 = 0x0200_0000;
pub const mask_roien: u32 = 0x0400_0000;
pub const mask_tuien: u32 = 0x2000_0000;
pub const mask_cks: u32 = 0x4000_0000;
pub const mask_irq_all: u32 = 0x3E00_0000;
pub const mask_err_ien: u32 = 0x3C00_0000;

const mask_iirq: u32 = 0x0200_0000;
pub const mask_roirq: u32 = 0x0400_0000;
pub const mask_ruirq: u32 = 0x0800_0000;
pub const mask_toirq: u32 = 0x1000_0000;
pub const mask_tuirq: u32 = 0x2000_0000;
pub const mask_err_all: u32 = 0x3C00_0000;

pub const mask_rfrst_tfrst: u32 = 0x0000_0003;
pub const mask_rie: u32 = 0x0000_0004;
pub const mask_tie: u32 = 0x0000_0008;
pub const mask_rie_tie: u32 = 0x0000_000C;
pub const mask_bsw: u32 = 0x0000_0800;
pub const mask_ssirst: u32 = 0x0001_0000;
pub const mask_aucke: u32 = 0x8000_0000;

pub const mask_rdf: u32 = 0x0000_0001;
pub const mask_rdc: u32 = 0x0000_3F00;
pub const mask_tde: u32 = 0x0001_0000;
pub const mask_tdc: u32 = 0x3F00_0000;
pub const mask_rdf_clear: u32 = 0x0001_0000;
pub const mask_tde_clear: u32 = 0x0000_0001;

pub const mask_omod: u32 = 0x0000_0003;
pub const mask_lrcont: u32 = 0x0000_0100;
pub const mask_bckastp: u32 = 0x0000_0200;

pub const mask_rdfs: u32 = 0x0000_001F;
pub const mask_tdes: u32 = 0x0000_1F00;

pub const evt_none: u8 = 0x00;
pub const evt_idle: u8 = 0x01;
pub const evt_tx_empty: u8 = 0x02;
pub const evt_rx_full: u8 = 0x04;
pub const evt_tx_under: u8 = 0x08;
pub const evt_tx_over: u8 = 0x10;
pub const evt_rx_under: u8 = 0x20;
pub const evt_rx_over: u8 = 0x40;

pub const EventFn = *const fn (ctx: ?*anyopaque, channel: u8, events: u8, ssisr: u32) void;

pub const Runtime = extern struct {
    tx_dma_channel: u8 = dma_ch_unused,
    rx_dma_channel: u8 = dma_ch_unused,
    initialized: bool = false,
    dma_attached: bool = false,
};

pub const Cfg = extern struct {
    role: u8 = 0,
    format: u8 = 0,
    data_word: u8 = 0,
    system_word: u8 = 0,
    bclk_div: u8 = 0,
    use_gpt_clk: bool = false,
    long_frame: bool = false,
    bckp_rising: bool = false,
    lrckp_low: bool = false,
    spdp_high: bool = false,
    byte_swap: bool = false,
    lr_continue: bool = false,
    bck_idle_stop: bool = false,
    enable_aucke: bool = false,
    tx_threshold: u8 = 0,
    rx_threshold: u8 = 0,
};

pub const Status = extern struct {
    ssisr: u32 = 0,
    ssifsr: u32 = 0,
    rx_count: u8 = 0,
    tx_count: u8 = 0,
    rx_full: bool = false,
    tx_empty: bool = false,
    idle: bool = false,
    @"error": bool = false,
    events: u8 = 0,
};

pub const EventSlot = struct {
    func: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

pub fn regAddr(channel: u8, off: usize) usize {
    return ssie0_base + @as(usize, channel) * channel_stride + off;
}

const DecodedFmt = struct { omod: u8, frm: u8, pdta: u8 };

pub fn decodeFormat(fmt: u8) ?DecodedFmt {
    return switch (fmt) {
        0, 1 => .{ .omod = 0, .frm = 0, .pdta = 0 },
        2 => .{ .omod = 0, .frm = 0, .pdta = 1 },
        3 => .{ .omod = 2, .frm = 0, .pdta = 0 },
        4 => .{ .omod = 1, .frm = 1, .pdta = 0 },
        5 => .{ .omod = 1, .frm = 2, .pdta = 0 },
        6 => .{ .omod = 1, .frm = 3, .pdta = 0 },
        else => null,
    };
}

pub fn decodeEvent(ssisr: u32, ssifsr: u32) u8 {
    var e: u8 = evt_none;
    if ((ssisr & mask_iirq) != 0) e |= evt_idle;
    if ((ssisr & mask_tuirq) != 0) e |= evt_tx_under;
    if ((ssisr & mask_toirq) != 0) e |= evt_tx_over;
    if ((ssisr & mask_ruirq) != 0) e |= evt_rx_under;
    if ((ssisr & mask_roirq) != 0) e |= evt_rx_over;
    if ((ssifsr & mask_tde) != 0) e |= evt_tx_empty;
    if ((ssifsr & mask_rdf) != 0) e |= evt_rx_full;
    return e;
}

pub fn buildSsicr(cfg: *const Cfg, frm: u8, pdta: u8) u32 {
    var v: u32 = 0;
    if (cfg.role == 1) v |= mask_mst;
    v |= (@as(u32, cfg.bclk_div) << 4) & mask_ckdv;
    v |= (@as(u32, cfg.system_word) << 16) & mask_swl;
    v |= (@as(u32, cfg.data_word) << 19) & mask_dwl;
    v |= (@as(u32, frm) << 22) & mask_frm;
    if (cfg.long_frame) v |= mask_del;
    if (pdta != 0) v |= mask_pdta;
    if (cfg.spdp_high) v |= mask_spdp;
    if (cfg.lrckp_low) v |= mask_lrckp;
    if (cfg.bckp_rising) v |= mask_bckp;
    if (cfg.use_gpt_clk) v |= mask_cks;
    return v;
}

pub fn buildSsiofr(cfg: *const Cfg, omod: u8) u32 {
    var v: u32 = @as(u32, omod) & mask_omod;
    if (cfg.lr_continue and cfg.role == 1) v |= mask_lrcont;
    if (cfg.bck_idle_stop and cfg.role == 1 and !cfg.lr_continue) v |= mask_bckastp;
    return v;
}

pub fn buildSsifcr(cfg: *const Cfg) u32 {
    var v: u32 = 0;
    if (cfg.byte_swap) v |= mask_bsw;
    if (cfg.enable_aucke and cfg.role == 1) v |= mask_aucke;
    return v;
}

pub fn buildSsiscr(tx_t: u8, rx_t: u8) u32 {
    return ((@as(u32, tx_t) << 8) & mask_tdes) | (@as(u32, rx_t) & mask_rdfs);
}

fn waitFcrClear(hw: anytype, channel: u8, mask: u32) u16 {
    const addr = regAddr(channel, off_ssifcr);
    var i: u32 = 0;
    while (i < reset_poll_max) : (i += 1) {
        const cond = (hw.read32(addr) & mask) == 0;
        if (hw.waitEval(addr, i, cond)) return ok;
    }
    return hw_timeout;
}

pub fn init(hw: anytype, rt: *[channel_count]Runtime, channel: u8, cfg_opt: ?*const Cfg) u16 {
    const cfg = cfg_opt orelse {
        hw.err("cfg must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    if (cfg.tx_threshold > thresh_max or cfg.rx_threshold > thresh_max) return invalid_arg;
    const d = decodeFormat(cfg.format) orelse return invalid_arg;
    const mst_err = hw.mstpEnable(mstp_table[channel]);
    if (mst_err != ok) {
        hw.errVal("ssie_init: mstp enable", mst_err);
        return mst_err;
    }
    hw.write32(regAddr(channel, off_ssifcr), mask_ssirst);
    hw.write32(regAddr(channel, off_ssifcr), 0);
    const rst_err = waitFcrClear(hw, channel, mask_ssirst);
    if (rst_err != ok) {
        hw.errVal("ssie_init: SSIRST stuck", rst_err);
        return rst_err;
    }
    hw.write32(regAddr(channel, off_ssicr), buildSsicr(cfg, d.frm, d.pdta));
    hw.write32(regAddr(channel, off_ssiofr), buildSsiofr(cfg, d.omod));
    hw.write32(regAddr(channel, off_ssiscr), buildSsiscr(cfg.tx_threshold, cfg.rx_threshold));
    hw.write32(regAddr(channel, off_ssifcr), buildSsifcr(cfg));
    rt[channel].initialized = true;
    rt[channel].dma_attached = false;
    hw.infoVal("ssie_init channel", channel);
    return ok;
}

pub fn deinit(hw: anytype, rt: *[channel_count]Runtime, channel: u8) u16 {
    if (channel >= channel_count) return invalid_arg;
    hw.write32(regAddr(channel, off_ssicr), hw.read32(regAddr(channel, off_ssicr)) & ~mask_ren_ten);
    hw.write32(regAddr(channel, off_ssifcr), hw.read32(regAddr(channel, off_ssifcr)) & ~mask_aucke);
    if (rt[channel].dma_attached) _ = hw.detachDma(channel);
    rt[channel].initialized = false;
    return hw.mstpDisable(mstp_table[channel]);
}

pub fn start(hw: anytype, channel: u8, dir: u8) u16 {
    if (dir != 1 and dir != 2 and dir != 3) return invalid_arg;
    if (channel >= channel_count) return invalid_arg;
    var ssicr = hw.read32(regAddr(channel, off_ssicr));
    const current = ssicr & mask_ren_ten;
    const desired: u32 = dir;
    if (desired == (current & desired)) return ok;
    if (current != 0) return busy;
    if ((hw.read32(regAddr(channel, off_ssisr)) & mask_iirq) == 0) return busy;
    var ssifcr = hw.read32(regAddr(channel, off_ssifcr));
    hw.write32(regAddr(channel, off_ssifcr), ssifcr | mask_rfrst_tfrst);
    hw.write32(regAddr(channel, off_ssifcr), ssifcr);
    const rst_err = waitFcrClear(hw, channel, mask_rfrst_tfrst);
    if (rst_err != ok) {
        hw.errVal("ssie_start: FIFO reset stuck", rst_err);
        return rst_err;
    }
    if ((desired & mask_ten) != 0) {
        ssicr |= mask_tuien;
        ssifcr |= mask_tie;
    }
    if ((desired & mask_ren) != 0) {
        ssicr |= mask_roien;
        ssifcr |= mask_rie;
    }
    hw.write32(regAddr(channel, off_ssifcr), ssifcr);
    hw.write32(regAddr(channel, off_ssicr), ssicr | desired);
    return ok;
}

pub fn stop(hw: anytype, channel: u8) u16 {
    if (channel >= channel_count) return invalid_arg;
    var ssicr = hw.read32(regAddr(channel, off_ssicr));
    ssicr = (ssicr & ~(mask_ren_ten | mask_err_ien)) | mask_iien;
    hw.write32(regAddr(channel, off_ssicr), ssicr);
    hw.write32(regAddr(channel, off_ssifcr), hw.read32(regAddr(channel, off_ssifcr)) & ~mask_rie_tie);
    return ok;
}

pub fn startRecovery(hw: anytype, channel: u8) u16 {
    if (channel >= channel_count) return invalid_arg;
    const ssifcr_save = hw.read32(regAddr(channel, off_ssifcr)) & ~mask_ssirst;
    hw.write32(regAddr(channel, off_ssifcr), ssifcr_save | mask_ssirst);
    hw.write32(regAddr(channel, off_ssifcr), ssifcr_save);
    const rst_err = waitFcrClear(hw, channel, mask_ssirst);
    if (rst_err != ok) {
        hw.errVal("ssie_recover: SSIRST stuck", rst_err);
        return rst_err;
    }
    const ssisr = hw.read32(regAddr(channel, off_ssisr));
    hw.write32(regAddr(channel, off_ssisr), ssisr & ~mask_err_all);
    return ok;
}

pub fn mute(hw: anytype, channel: u8, enable: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    const v = hw.read32(regAddr(channel, off_ssicr));
    hw.write32(regAddr(channel, off_ssicr), if (enable) (v | mask_muen) else (v & ~mask_muen));
    return ok;
}

pub fn setThresholds(hw: anytype, channel: u8, tx_t: u8, rx_t: u8) u16 {
    if (channel >= channel_count) return invalid_arg;
    if (tx_t > thresh_max or rx_t > thresh_max) return invalid_arg;
    hw.write32(regAddr(channel, off_ssiscr), buildSsiscr(tx_t, rx_t));
    return ok;
}

pub fn writeSample(hw: anytype, channel: u8, sample: u32) u16 {
    if (channel >= channel_count) return invalid_arg;
    hw.write32(regAddr(channel, off_ssiftdr), sample);
    return ok;
}

pub fn readSample(hw: anytype, channel: u8, out_opt: ?*u32) u16 {
    const out = out_opt orelse {
        hw.err("out must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    out.* = hw.read32(regAddr(channel, off_ssifrdr));
    return ok;
}

pub fn writeBuffer(hw: anytype, channel: u8, buf_opt: ?[*]const u32, samples: u16, out_opt: ?*u16) u16 {
    const buf = buf_opt orelse {
        hw.err("buffer must not be nullptr");
        return null_ptr;
    };
    const out_written = out_opt orelse {
        hw.err("out_written must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    var written: u16 = 0;
    var i: u16 = 0;
    while (i < samples) : (i += 1) {
        const tdc: u8 = @truncate((hw.read32(regAddr(channel, off_ssifsr)) & mask_tdc) >> 24);
        if (tdc >= fifo_depth) break;
        hw.write32(regAddr(channel, off_ssiftdr), buf[i]);
        written += 1;
    }
    if (written > 0) {
        _ = hw.read32(regAddr(channel, off_ssifsr));
        hw.write32(regAddr(channel, off_ssifsr), mask_rdf_clear);
    }
    out_written.* = written;
    return ok;
}

pub fn readBuffer(hw: anytype, channel: u8, buf_opt: ?[*]u32, samples: u16, out_opt: ?*u16) u16 {
    const buf = buf_opt orelse {
        hw.err("buffer must not be nullptr");
        return null_ptr;
    };
    const out_read = out_opt orelse {
        hw.err("out_read must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    var read_cnt: u16 = 0;
    var i: u16 = 0;
    while (i < samples) : (i += 1) {
        const rdc: u8 = @truncate((hw.read32(regAddr(channel, off_ssifsr)) & mask_rdc) >> 8);
        if (rdc == 0) break;
        buf[i] = hw.read32(regAddr(channel, off_ssifrdr));
        read_cnt += 1;
    }
    if (read_cnt > 0) {
        _ = hw.read32(regAddr(channel, off_ssifsr));
        hw.write32(regAddr(channel, off_ssifsr), mask_tde_clear);
    }
    out_read.* = read_cnt;
    return ok;
}

pub fn getStatus(hw: anytype, channel: u8, out_opt: ?*Status) u16 {
    const out = out_opt orelse {
        hw.err("out must not be nullptr");
        return null_ptr;
    };
    if (channel >= channel_count) return invalid_arg;
    const ssisr = hw.read32(regAddr(channel, off_ssisr));
    const ssifsr = hw.read32(regAddr(channel, off_ssifsr));
    out.* = .{
        .ssisr = ssisr,
        .ssifsr = ssifsr,
        .rx_count = @truncate((ssifsr & mask_rdc) >> 8),
        .tx_count = @truncate((ssifsr & mask_tdc) >> 24),
        .rx_full = (ssifsr & mask_rdf) != 0,
        .tx_empty = (ssifsr & mask_tde) != 0,
        .idle = (ssisr & mask_iirq) != 0,
        .@"error" = (ssisr & mask_err_all) != 0,
        .events = decodeEvent(ssisr, ssifsr),
    };
    return ok;
}

pub fn clearStatus(hw: anytype, channel: u8, mask: u32) u16 {
    if (channel >= channel_count) return invalid_arg;
    const writeable = mask & mask_err_all;
    const cur = hw.read32(regAddr(channel, off_ssisr));
    hw.write32(regAddr(channel, off_ssisr), cur & ~writeable);
    return ok;
}

pub fn setIrqEnable(hw: anytype, channel: u8, mask: u32, enable: bool) u16 {
    if (channel >= channel_count) return invalid_arg;
    const apply = mask & mask_irq_all;
    const cur = hw.read32(regAddr(channel, off_ssicr));
    hw.write32(regAddr(channel, off_ssicr), if (enable) (cur | apply) else (cur & ~apply));
    return ok;
}

pub fn dispatch(hw: anytype, slot: *const EventSlot, channel: u8) void {
    if (channel >= channel_count) return;
    const ssisr = hw.read32(regAddr(channel, off_ssisr));
    const ssifsr = hw.read32(regAddr(channel, off_ssifsr));
    const events = decodeEvent(ssisr, ssifsr);
    if (slot.func) |f| f(slot.ctx, channel, events, ssisr);
}

const std = @import("std");
const ssie = @This();

const FakeHw = struct {
    regs: [2][16]u32 = .{ @splat(0), @splat(0) },

    fn ch(addr: usize) usize {
        return (addr - ssie.ssie0_base) / ssie.channel_stride;
    }
    fn slot(addr: usize) usize {
        return ((addr - ssie.ssie0_base) % ssie.channel_stride) / 4;
    }

    pub fn read32(self: *const FakeHw, addr: usize) u32 {
        return self.regs[ch(addr)][slot(addr)];
    }
    pub fn write32(self: *FakeHw, addr: usize, val: u32) void {
        self.regs[ch(addr)][slot(addr)] = val;
    }
    pub fn waitEval(_: *const FakeHw, _: usize, _: u32, cond: bool) bool {
        return cond;
    }
    pub const mstpEnable = mmio_bus.NoopOps.mstpEnable;
    pub const mstpDisable = mmio_bus.NoopOps.mstpDisable;
    pub fn detachDma(_: *FakeHw, _: u8) u16 {
        return ssie.ok;
    }
    pub const err = mmio_bus.NoopOps.err;
    pub const errVal = mmio_bus.NoopOps.errVal;
    pub const infoVal = mmio_bus.NoopOps.infoVal;
};

test "ssie Cfg/Status layout, init, start/stop, buffer I/O, dispatch" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(ssie.Cfg));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(ssie.Status));

    var hw = FakeHw{};
    var rt = [2]ssie.Runtime{ .{}, .{} };
    const cfg = ssie.Cfg{
        .role = 1,
        .format = 0,
        .data_word = 1,
        .system_word = 3,
        .bclk_div = 2,
        .use_gpt_clk = false,
        .long_frame = true,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = true,
        .bck_idle_stop = false,
        .enable_aucke = true,
        .tx_threshold = 4,
        .rx_threshold = 2,
    };

    try std.testing.expectEqual(ssie.null_ptr, ssie.init(&hw, &rt, 0, null));
    try std.testing.expectEqual(ssie.ok, ssie.init(&hw, &rt, 0, &cfg));
    try std.testing.expect(rt[0].initialized);

    hw.write32(ssie.regAddr(0, ssie.off_ssisr), ssie.mask_iirq);
    try std.testing.expectEqual(ssie.ok, ssie.start(&hw, 0, 2));
    try std.testing.expectEqual(ssie.mask_ten, hw.read32(ssie.regAddr(0, ssie.off_ssicr)) & ssie.mask_ren_ten);
    try std.testing.expectEqual(ssie.ok, ssie.stop(&hw, 0));

    const samples = [_]u32{ 0x1234, 0x5678 };
    var written: u16 = 0;
    try std.testing.expectEqual(ssie.ok, ssie.writeBuffer(&hw, 0, &samples, 2, &written));
    try std.testing.expectEqual(@as(u16, 2), written);

    hw.write32(ssie.regAddr(0, ssie.off_ssifsr), 1 << 8);
    hw.write32(ssie.regAddr(0, ssie.off_ssifrdr), 0xDEAD_BEEF);
    var out_buf: [2]u32 = @splat(0);
    var read_cnt: u16 = 0;
    try std.testing.expectEqual(ssie.ok, ssie.readBuffer(&hw, 0, &out_buf, 1, &read_cnt));
    try std.testing.expectEqual(@as(u16, 1), read_cnt);
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), out_buf[0]);

    var st: ssie.Status = undefined;
    try std.testing.expectEqual(ssie.ok, ssie.getStatus(&hw, 0, &st));
    try std.testing.expect(st.idle);

    try std.testing.expectEqual(ssie.ok, ssie.deinit(&hw, &rt, 0));
    try std.testing.expect(!rt[0].initialized);
}
