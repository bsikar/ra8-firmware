//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PDM-IF digital microphone driver (RA8FW-595). Pure: `regs` reads and
//! writes 32-bit registers at an offset from the PDM base, `c` reaches the
//! module stop, ISR and log services. Offsets follow ra8_pdm_regs.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_exists: u16 = 0x10C;
pub const err_not_initialized: u16 = 0x10F;
pub const err_hw_timeout: u16 = 0x203;
pub const err_null_ptr: u16 = 0x504;

pub const base: usize = 0x40256000;
pub const ch_count: u8 = 3;
pub const fifo_depth: u32 = 32;
const mstp_pdmif: u16 = (2 << 8) | 24; // MSTPC24
pub const events = [ch_count]u16{ 0x0BF, 0x0C0, 0x0C1 }; // PDM_DAT0..2

const prime_discards: u32 = 30; // FIFO depth (32) minus 2 priming reads
const stop_poll_max: u32 = 1000;

const pdcstrtr: usize = 0x00;
const pdcstptr: usize = 0x04;
const pdcicr: usize = 0x0C;
const pdcsr: usize = 0x10;
pub const pdcdrcr: usize = 0x24;

const pdicr: usize = 0x0C;
const pdscr: usize = 0x18;
const pdmdsr: usize = 0x20;
const pdsfcr: usize = 0x24;
pub const pdhfcs0r: usize = 0x28;
pub const pdhfck1r: usize = 0x2C;
const pdhfchr: usize = 0x30;
const pdcfchr: usize = 0x38;
const pdlfch010r: usize = 0x64;
const pdlfch1r: usize = 0x68;
const pddbcr: usize = 0xC0;
const pddrcr: usize = 0xE0;
const pddrr: usize = 0xE8;
const pddsr: usize = 0xEC;

const pdscr_clr_all: u32 = 0x08070002;
const pdicr_idre: u32 = 0x4;

/// Offset of a channel register from the PDM base.
fn chOff(ch: u8, off: usize) usize {
    return 0x100 + @as(usize, ch) * 0x100 + off;
}

/// `ra8_pdm_channel_cfg_t`.
pub const Config = extern struct {
    sinc_order: u8 = 0,
    clock_div: u8 = 0,
    sinc_dec: u8 = 0,
    sinc_range: u8 = 0,
    data_shift: u8 = 0,
    edge: u8 = 0,
    hpf_shift: u8 = 0,
    cf_shift: u8 = 0,
    lpf_shift: u8 = 0,
    rx_threshold: u8 = 0,
    hpf_s0: u16 = 0,
    hpf_k1: u16 = 0,
    hpf_h: [2]u16 = @splat(0),
    comp_h: [11]u16 = @splat(0),
    lpf_h0: u16 = 0,
    lpf_h1: [20]u16 = @splat(0),
};

/// `ra8_pdm_data_callback_t`.
pub const DataFn = *const fn (ctx: ?*anyopaque, samples: [*]const i32, count: u32) callconv(.c) void;

pub const Stream = struct { callback: ?DataFn = null, ctx: ?*anyopaque = null };

fn range(c: anytype, ch: u8) ?u16 {
    if (ch <= ch_count - 1) return null;
    c.err("Range check failed");
    return err_invalid_arg;
}

pub fn modeWord(cfg: *const Config) u32 {
    var v: u32 = cfg.edge & 1;
    v |= (@as(u32, cfg.sinc_order) & 7) << 4;
    v |= @as(u32, cfg.hpf_shift) << 8;
    v |= @as(u32, cfg.cf_shift) << 12;
    v |= @as(u32, cfg.lpf_shift) << 16;
    v |= @as(u32, cfg.data_shift) << 28;
    return v;
}

pub fn filterWord(cfg: *const Config) u32 {
    return @as(u32, cfg.clock_div) | @as(u32, cfg.sinc_dec) << 16 | @as(u32, cfg.sinc_range) << 24;
}

fn writeCoeffs(regs: anytype, ch: u8, cfg: *const Config) void {
    regs.write32(chOff(ch, pdhfcs0r), cfg.hpf_s0);
    regs.write32(chOff(ch, pdhfck1r), cfg.hpf_k1);
    for (cfg.hpf_h, 0..) |h, i| regs.write32(chOff(ch, pdhfchr + 4 * i), h);
    for (cfg.comp_h, 0..) |h, i| regs.write32(chOff(ch, pdcfchr + 4 * i), h);
    regs.write32(chOff(ch, pdlfch010r), cfg.lpf_h0);
    for (cfg.lpf_h1, 0..) |h, i| regs.write32(chOff(ch, pdlfch1r + 4 * i), h);
}

/// PDDRR[19:0] is signed 20-bit PCM.
fn signExtend20(raw: u32) i32 {
    const dat: u20 = @truncate(raw);
    return @as(i20, @bitCast(dat));
}

pub fn init(regs: anytype, c: anytype) u16 {
    const err = c.mstpEnable(mstp_pdmif);
    if (err != ok) {
        c.fail("pdm_init: mstp enable", err);
        return err;
    }
    regs.write32(pdcicr, 0);
    regs.write32(pdcdrcr, 0);
    c.info("pdm_init");
    return ok;
}

pub fn deinit(regs: anytype, c: anytype) u16 {
    regs.write32(pdcdrcr, 0);
    return c.mstpDisable(mstp_pdmif);
}

pub fn configure(regs: anytype, c: anytype, ch: u8, cfg: ?*const Config) u16 {
    const k = cfg orelse {
        c.err("cfg must not be nullptr");
        return err_null_ptr;
    };
    if (range(c, ch)) |e| return e;
    regs.write32(chOff(ch, pdmdsr), modeWord(k));
    regs.write32(chOff(ch, pdsfcr), filterWord(k));
    writeCoeffs(regs, ch, k);
    regs.write32(chOff(ch, pddbcr), k.rx_threshold);
    return ok;
}

pub fn start(regs: anytype, c: anytype, ch: u8) u16 {
    if (range(c, ch)) |e| return e;
    regs.write32(pdcstrtr, @as(u32, 1) << @intCast(ch));
    return ok;
}

pub fn readEnable(regs: anytype, c: anytype, ch: u8) u16 {
    if (range(c, ch)) |e| return e;
    regs.write32(chOff(ch, pdscr), pdscr_clr_all);
    regs.write32(chOff(ch, pddrcr), 1);
    for (0..prime_discards) |_| _ = regs.read32(chOff(ch, pddrr));
    return ok;
}

fn drain(regs: anytype, ch: u8, out: []i32) void {
    for (out) |*slot| slot.* = signExtend20(regs.read32(chOff(ch, pddrr)));
}

pub fn read(regs: anytype, c: anytype, ch: u8, out: ?[*]i32, max: u32, out_count: ?*u32) u16 {
    const dst = out orelse {
        c.err("out must not be nullptr");
        return err_null_ptr;
    };
    const cnt = out_count orelse {
        c.err("out_count must not be nullptr");
        return err_null_ptr;
    };
    if (range(c, ch)) |e| return e;
    if (max == 0) {
        c.err("read: max must be > 0");
        return err_invalid_arg;
    }
    const n = @min(regs.read32(chOff(ch, pddsr)) & 0xFF, max);
    drain(regs, ch, dst[0..n]);
    cnt.* = n;
    return ok;
}

pub fn streamEnable(regs: anytype, c: anytype, streams: *[ch_count]Stream, ch: u8, cb: ?DataFn, ctx: ?*anyopaque, priority: u8) u16 {
    const f = cb orelse {
        c.err("callback must not be nullptr");
        return err_null_ptr;
    };
    if (range(c, ch)) |e| return e;
    if (streams[ch].callback != null) return err_exists;
    streams[ch] = .{ .callback = f, .ctx = ctx };
    const err = c.isrRegister(events[ch], ch, priority);
    if (err != ok) {
        streams[ch] = .{};
        return err;
    }
    const off = chOff(ch, pdicr);
    regs.write32(off, regs.read32(off) | pdicr_idre);
    return ok;
}

pub fn streamDisable(regs: anytype, c: anytype, streams: *[ch_count]Stream, ch: u8) u16 {
    if (range(c, ch)) |e| return e;
    if (streams[ch].callback == null) return err_not_initialized;
    const off = chOff(ch, pdicr);
    regs.write32(off, regs.read32(off) & ~pdicr_idre);
    const err = c.isrUnregister(events[ch]);
    if (err != ok) return err;
    streams[ch] = .{};
    return ok;
}

pub fn stop(regs: anytype, c: anytype, streams: *[ch_count]Stream, ch: u8) u16 {
    if (range(c, ch)) |e| return e;
    if (streams[ch].callback != null) {
        const err = streamDisable(regs, c, streams, ch);
        if (err != ok) {
            c.fail("pdm_stop: stream disable", err);
            return err;
        }
    }
    regs.write32(chOff(ch, pddrcr), 0);
    const bit = @as(u32, 1) << @intCast(ch);
    regs.write32(pdcstptr, bit);
    for (0..stop_poll_max) |_| {
        if (regs.read32(pdcsr) & bit == 0) return ok;
    }
    c.err("stop: channel did not halt");
    return err_hw_timeout;
}

/// Data-reception ISR body: drain up to one FIFO into the stream callback.
pub fn dataIsr(regs: anytype, streams: *const [ch_count]Stream, ch: u8) void {
    if (ch >= ch_count) return;
    const s = streams[ch];
    const cb = s.callback orelse return;
    const count = @min(regs.read32(chOff(ch, pddsr)) & 0xFF, fifo_depth);
    var samples: [fifo_depth]i32 = undefined;
    drain(regs, ch, samples[0..count]);
    if (count != 0) cb(s.ctx, &samples, count);
}

const std = @import("std");
const pdm = @This();

/// 1 KiB register block; PDDRR reads pop from `fifo`, PDCSR reads count down.
const Regs = struct {
    mem: [256]u32 = @splat(0),
    fifo: [40]u32 = @splat(0),
    head: usize = 0,
    busy_reads: u32 = 0,
    pddrr_reads: u32 = 0,

    pub fn read32(self: *Regs, off: usize) u32 {
        if (off >= 0x100 and (off - 0x100) % 0x100 == pdm.pddrr) {
            self.pddrr_reads += 1;
            const v = self.fifo[self.head % self.fifo.len];
            self.head += 1;
            return v;
        }
        if (off == pdm.pdcsr and self.busy_reads > 0) {
            self.busy_reads -= 1;
            return 0x7;
        }
        return self.mem[off / 4];
    }
    pub fn write32(self: *Regs, off: usize, v: u32) void {
        self.mem[off / 4] = v;
    }
    fn at(self: *const Regs, off: usize) u32 {
        return self.mem[off / 4];
    }
};

const Svc = struct {
    mstp_err: u16 = 0,
    isr_err: u16 = 0,
    last_err: [:0]const u8 = "",
    fails: u32 = 0,
    registered: ?u16 = null,
    reg_ch: u8 = 0xFF,
    unregistered: ?u16 = null,

    pub fn mstpEnable(self: *Svc, id: u16) u16 {
        std.debug.assert(id == pdm.mstp_pdmif);
        return self.mstp_err;
    }
    pub const mstpDisable = mmio_bus.NoopOps.mstpDisable;
    pub fn isrRegister(self: *Svc, event: u16, ch: u8, _: u8) u16 {
        self.registered = event;
        self.reg_ch = ch;
        return self.isr_err;
    }
    pub fn isrUnregister(self: *Svc, event: u16) u16 {
        self.unregistered = event;
        return 0;
    }
    pub const info = mmio_bus.NoopOps.info;
    pub fn err(self: *Svc, msg: [:0]const u8) void {
        self.last_err = msg;
    }
    pub fn fail(self: *Svc, msg: [:0]const u8, _: u16) void {
        self.last_err = msg;
        self.fails += 1;
    }
};

fn testCfg() pdm.Config {
    var k: pdm.Config = .{};
    k.sinc_order = 0xF;
    k.edge = 3;
    k.hpf_shift = 1;
    k.cf_shift = 2;
    k.lpf_shift = 3;
    k.data_shift = 0x1F;
    k.clock_div = 0x12;
    k.sinc_dec = 0x34;
    k.sinc_range = 0x56;
    k.rx_threshold = 9;
    k.hpf_s0 = 0x100;
    k.hpf_h = .{ 1, 2 };
    k.comp_h[10] = 0xBEEF;
    k.lpf_h0 = 0x77;
    k.lpf_h1[19] = 0xCAFE;
    return k;
}

var got_count: u32 = 0;
var got_first: i32 = 0;
fn sink(_: ?*anyopaque, s: [*]const i32, n: u32) callconv(.c) void {
    got_count = n;
    got_first = s[0];
}

test "Config matches ra8_pdm_channel_cfg_t" {
    try std.testing.expectEqual(@as(usize, 82), @sizeOf(pdm.Config));
    try std.testing.expectEqual(@as(usize, 18), @offsetOf(pdm.Config, "comp_h"));
    try std.testing.expectEqual(@as(usize, 42), @offsetOf(pdm.Config, "lpf_h1"));
}

test "signExtend20 keeps positives and extends negatives" {
    try std.testing.expectEqual(@as(i32, 0x7FFFF), pdm.signExtend20(0xFFF7_FFFF));
    try std.testing.expectEqual(@as(i32, -1), pdm.signExtend20(0x000F_FFFF));
    try std.testing.expectEqual(@as(i32, -0x80000), pdm.signExtend20(0x0008_0000));
}

test "init enables the module and clears the common controls" {
    var r = Regs{};
    var c = Svc{};
    r.mem[pdm.pdcicr / 4] = 5;
    try std.testing.expectEqual(pdm.ok, pdm.init(&r, &c));
    try std.testing.expectEqual(@as(u32, 0), r.at(pdm.pdcicr));
    c.mstp_err = 0x201;
    try std.testing.expectEqual(@as(u16, 0x201), pdm.init(&r, &c));
    try std.testing.expectEqual(@as(u32, 1), c.fails);
}

test "configure packs mode, filter and coefficients, null first then range" {
    var r = Regs{};
    var c = Svc{};
    const k = testCfg();
    try std.testing.expectEqual(pdm.err_null_ptr, pdm.configure(&r, &c, 9, null));
    try std.testing.expectEqual(pdm.err_invalid_arg, pdm.configure(&r, &c, 3, &k));
    try std.testing.expectEqual(pdm.ok, pdm.configure(&r, &c, 2, &k));
    try std.testing.expectEqual(@as(u32, 0xF003_2171), r.at(pdm.chOff(2, pdm.pdmdsr)));
    try std.testing.expectEqual(@as(u32, 0x5634_0012), r.at(pdm.chOff(2, pdm.pdsfcr)));
    try std.testing.expectEqual(@as(u32, 2), r.at(pdm.chOff(2, pdm.pdhfchr + 4)));
    try std.testing.expectEqual(@as(u32, 0xBEEF), r.at(pdm.chOff(2, pdm.pdcfchr + 40)));
    try std.testing.expectEqual(@as(u32, 0x77), r.at(pdm.chOff(2, pdm.pdlfch010r)));
    try std.testing.expectEqual(@as(u32, 0xCAFE), r.at(pdm.chOff(2, pdm.pdlfch1r + 76)));
    try std.testing.expectEqual(@as(u32, 9), r.at(pdm.chOff(2, pdm.pddbcr)));
}

test "start sets the channel bit and readEnable primes 30 reads" {
    var r = Regs{};
    var c = Svc{};
    try std.testing.expectEqual(pdm.ok, pdm.start(&r, &c, 1));
    try std.testing.expectEqual(@as(u32, 2), r.at(pdm.pdcstrtr));
    try std.testing.expectEqual(pdm.ok, pdm.readEnable(&r, &c, 1));
    try std.testing.expectEqual(@as(u32, 0x0807_0002), r.at(pdm.chOff(1, pdm.pdscr)));
    try std.testing.expectEqual(@as(u32, 1), r.at(pdm.chOff(1, pdm.pddrcr)));
    try std.testing.expectEqual(@as(u32, 30), r.pddrr_reads);
}

test "read checks its arguments and drains min(fill, max)" {
    var r = Regs{};
    var c = Svc{};
    var out: [4]i32 = undefined;
    var n: u32 = 0;
    try std.testing.expectEqual(pdm.err_null_ptr, pdm.read(&r, &c, 0, null, 4, &n));
    try std.testing.expectEqual(pdm.err_null_ptr, pdm.read(&r, &c, 0, &out, 4, null));
    try std.testing.expectEqual(pdm.err_invalid_arg, pdm.read(&r, &c, 0, &out, 0, &n));
    r.mem[pdm.chOff(0, pdm.pddsr) / 4] = 0x106;
    r.fifo[0] = 0xFFFFF;
    try std.testing.expectEqual(pdm.ok, pdm.read(&r, &c, 0, &out, 4, &n));
    try std.testing.expectEqual(@as(u32, 4), n);
    try std.testing.expectEqual(@as(i32, -1), out[0]);
}

test "stream enable registers once, sets IDRE and rolls back on failure" {
    var r = Regs{};
    var c = Svc{};
    var s: [3]pdm.Stream = @splat(.{});
    try std.testing.expectEqual(pdm.err_null_ptr, pdm.streamEnable(&r, &c, &s, 0, null, null, 1));
    try std.testing.expectEqual(pdm.ok, pdm.streamEnable(&r, &c, &s, 1, sink, null, 1));
    try std.testing.expectEqual(@as(?u16, 0x0C0), c.registered);
    try std.testing.expectEqual(@as(u8, 1), c.reg_ch);
    try std.testing.expectEqual(@as(u32, 4), r.at(pdm.chOff(1, pdm.pdicr)));
    try std.testing.expectEqual(pdm.err_exists, pdm.streamEnable(&r, &c, &s, 1, sink, null, 1));
    c.isr_err = 0x109;
    try std.testing.expectEqual(@as(u16, 0x109), pdm.streamEnable(&r, &c, &s, 2, sink, null, 1));
    try std.testing.expect(s[2].callback == null);
}

test "stream disable clears IDRE and refuses an idle channel" {
    var r = Regs{};
    var c = Svc{};
    var s: [3]pdm.Stream = @splat(.{});
    try std.testing.expectEqual(pdm.err_not_initialized, pdm.streamDisable(&r, &c, &s, 0));
    _ = pdm.streamEnable(&r, &c, &s, 0, sink, null, 1);
    try std.testing.expectEqual(pdm.ok, pdm.streamDisable(&r, &c, &s, 0));
    try std.testing.expectEqual(@as(u32, 0), r.at(pdm.chOff(0, pdm.pdicr)));
    try std.testing.expectEqual(@as(?u16, 0x0BF), c.unregistered);
    try std.testing.expect(s[0].callback == null);
}

test "stop tears down a stream, then polls PDCSR and times out" {
    var r = Regs{};
    var c = Svc{};
    var s: [3]pdm.Stream = @splat(.{});
    _ = pdm.streamEnable(&r, &c, &s, 2, sink, null, 1);
    r.busy_reads = 5;
    try std.testing.expectEqual(pdm.ok, pdm.stop(&r, &c, &s, 2));
    try std.testing.expect(s[2].callback == null);
    try std.testing.expectEqual(@as(u32, 4), r.at(pdm.pdcstptr));
    r.busy_reads = 2000;
    try std.testing.expectEqual(pdm.err_hw_timeout, pdm.stop(&r, &c, &s, 2));
}

test "dataIsr clamps to the FIFO depth and skips empty or unbound channels" {
    var r = Regs{};
    var s: [3]pdm.Stream = @splat(.{});
    got_count = 0;
    r.mem[pdm.chOff(1, pdm.pddsr) / 4] = 0xFF;
    pdm.dataIsr(&r, &s, 1);
    try std.testing.expectEqual(@as(u32, 0), got_count);
    s[1] = .{ .callback = sink };
    r.fifo[0] = 5;
    pdm.dataIsr(&r, &s, 1);
    try std.testing.expectEqual(@as(u32, 32), got_count);
    try std.testing.expectEqual(@as(i32, 5), got_first);
    pdm.dataIsr(&r, &s, 3);
}
