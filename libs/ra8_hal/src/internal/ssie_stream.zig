//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SSIE DMA attach/detach and isochronous FIFO send/receive (HUM Ch 46),
//! RA8FW-605. Pure logic; the HAL exports live in ssie_stream.zig.
//! `hw` provides regs(ch) ?usize, read32(addr), write32(addr, u32),
//! runtime(ch) *Runtime, dmacStart(ch, *const DmacConfig) u16,
//! dmacStop(ch) u16, err(msg) and errVal(msg, u32).

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const null_ptr: u16 = 0x504;

pub const channel_count: u8 = 2;
pub const dma_max_ch: u8 = 8;
pub const dma_ch_unused: u8 = 0xFF;
pub const fifo_depth: u32 = 32;
pub const off_ssifsr: usize = 0x14;
pub const off_ssiftdr: usize = 0x18;
pub const off_ssifrdr: usize = 0x1C;
const mask_rdc: u32 = 0x0000_3F00;
const mask_tdc: u32 = 0x3F00_0000;
const shift_rdc: u5 = 8;
const shift_tdc: u5 = 24;
const rdf_clear: u32 = 0x0001_0000;
const tde_clear: u32 = 0x0000_0001;
const dmac_width_word: u8 = 2;

/// `ra8_ssie_runtime_t`, owned by ra8_ssie.c as `g_ssie_runtime`.
pub const Runtime = extern struct {
    tx_dma_channel: u8 = dma_ch_unused,
    rx_dma_channel: u8 = dma_ch_unused,
    initialized: bool = false,
    dma_attached: bool = false,
};

/// `ra8_ssie_dma_cfg_t`.
pub const DmaCfg = extern struct {
    tx_dma_channel: u8 = dma_ch_unused,
    rx_dma_channel: u8 = dma_ch_unused,
    tx_buffer: ?[*]u32 = null,
    rx_buffer: ?[*]u32 = null,
    tx_samples: u16 = 0,
    rx_samples: u16 = 0,
};

/// `ra8_dmac_config_t`, 20 bytes; the fields this file leaves at zero
/// are zero exactly as the C designated initialisers leave them.
pub const DmacConfig = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: u8 = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    mode: u8 = 0,
    block_count: u16 = 0,
    repeat_area: u8 = 0,
    irq_each: bool = false,
    enable_dtie: bool = false,
};

fn fail(hw: anytype, rc: u16, msg: [*:0]const u8) u16 {
    hw.err(msg);
    hw.errVal("Error", rc);
    return rc;
}

const Dirs = struct { tx: bool, rx: bool };

fn validate(dma: *const DmaCfg) ?Dirs {
    const d = Dirs{ .tx = dma.tx_dma_channel < dma_max_ch, .rx = dma.rx_dma_channel < dma_max_ch };
    if (!d.tx and !d.rx) return null;
    if (d.tx and (dma.tx_buffer == null or dma.tx_samples == 0)) return null;
    if (d.rx and (dma.rx_buffer == null or dma.rx_samples == 0)) return null;
    return d;
}

fn addr32(p: ?[*]u32) u32 {
    return @truncate(@intFromPtr(p));
}

fn startTx(hw: anytype, reg: usize, ch: u8, dma: *const DmaCfg) u16 {
    const cfg = DmacConfig{ .src = addr32(dma.tx_buffer), .dst = @truncate(reg + off_ssiftdr), .count = dma.tx_samples, .width = dmac_width_word, .src_inc = true };
    const rc = hw.dmacStart(dma.tx_dma_channel, &cfg);
    if (rc == ok) hw.runtime(ch).tx_dma_channel = dma.tx_dma_channel;
    return rc;
}

fn startRx(hw: anytype, reg: usize, ch: u8, dma: *const DmaCfg) u16 {
    const cfg = DmacConfig{ .src = @truncate(reg + off_ssifrdr), .dst = addr32(dma.rx_buffer), .count = dma.rx_samples, .width = dmac_width_word, .dst_inc = true };
    const rc = hw.dmacStart(dma.rx_dma_channel, &cfg);
    if (rc == ok) hw.runtime(ch).rx_dma_channel = dma.rx_dma_channel;
    return rc;
}

fn attachDirs(hw: anytype, reg: usize, ch: u8, dma: *const DmaCfg, d: Dirs) u16 {
    if (d.tx) {
        const rc = startTx(hw, reg, ch, dma);
        if (rc != ok) return fail(hw, rc, "ssie_attach_dma: tx start");
    }
    if (d.rx) {
        const rc = startRx(hw, reg, ch, dma);
        if (rc != ok) {
            if (d.tx) {
                _ = hw.dmacStop(dma.tx_dma_channel);
                hw.runtime(ch).tx_dma_channel = dma_ch_unused;
            }
            return rc;
        }
    }
    return ok;
}

/// `ra8_ssie_attach_dma`.
pub fn attachDma(hw: anytype, ch: u8, dma_opt: ?*const DmaCfg) u16 {
    const dma = dma_opt orelse {
        hw.err("dma must not be nullptr");
        return null_ptr;
    };
    const reg = hw.regs(ch) orelse return invalid_arg;
    const d = validate(dma) orelse return fail(hw, invalid_arg, "ssie_attach_dma: bad cfg");
    const rc = attachDirs(hw, reg, ch, dma, d);
    if (rc != ok) return fail(hw, rc, "ssie_attach_dma: dir start");
    hw.runtime(ch).dma_attached = true;
    return ok;
}

/// `ra8_ssie_detach_dma`.
pub fn detachDma(hw: anytype, ch: u8) u16 {
    if (ch >= channel_count) return invalid_arg;
    const rt = hw.runtime(ch);
    if (rt.tx_dma_channel < dma_max_ch) {
        _ = hw.dmacStop(rt.tx_dma_channel);
        rt.tx_dma_channel = dma_ch_unused;
    }
    if (rt.rx_dma_channel < dma_max_ch) {
        _ = hw.dmacStop(rt.rx_dma_channel);
        rt.rx_dma_channel = dma_ch_unused;
    }
    rt.dma_attached = false;
    return ok;
}

fn orUnused(dma_ch: u8) u8 {
    return if (dma_ch < dma_max_ch) dma_ch else dma_ch_unused;
}

/// `ra8_ssie_attach_dma_pair`: record the channels without starting them.
pub fn attachDmaPair(hw: anytype, ch: u8, tx: u8, rx: u8) u16 {
    if (ch >= channel_count) return invalid_arg;
    if (tx >= dma_max_ch and rx >= dma_max_ch) return invalid_arg;
    const rt = hw.runtime(ch);
    rt.tx_dma_channel = orUnused(tx);
    rt.rx_dma_channel = orUnused(rx);
    rt.dma_attached = true;
    return ok;
}

/// `ra8_ssie_send_iso`: push each sample once TDC shows room, then clear
/// TDE (W1C, RDF kept). Waits on TDC exactly as the C does.
pub fn sendIso(hw: anytype, ch: u8, buf_opt: ?[*]const u32, samples: u16) u16 {
    const buf = buf_opt orelse {
        hw.err("buffer must not be nullptr");
        return null_ptr;
    };
    const reg = hw.regs(ch) orelse return invalid_arg;
    var sent: u16 = 0;
    while (sent < samples) {
        const tdc = (hw.read32(reg + off_ssifsr) & mask_tdc) >> shift_tdc;
        if (tdc < fifo_depth) {
            hw.write32(reg + off_ssiftdr, buf[sent]);
            sent += 1;
        }
    }
    hw.write32(reg + off_ssifsr, rdf_clear);
    return ok;
}

/// `ra8_ssie_recv_iso`: drain up to `max` samples while RDC is non-zero.
pub fn recvIso(hw: anytype, ch: u8, buf_opt: ?[*]u32, max: u16, out_opt: ?*u16) u16 {
    const buf = buf_opt orelse {
        hw.err("buffer must not be nullptr");
        return null_ptr;
    };
    const out = out_opt orelse {
        hw.err("out_got must not be nullptr");
        return null_ptr;
    };
    const reg = hw.regs(ch) orelse return invalid_arg;
    var got: u16 = 0;
    while (got < max) : (got += 1) {
        if ((hw.read32(reg + off_ssifsr) & mask_rdc) >> shift_rdc == 0) break;
        buf[got] = hw.read32(reg + off_ssifrdr);
    }
    if (got > 0) hw.write32(reg + off_ssifsr, tde_clear);
    out.* = got;
    return ok;
}

// --- tests ---

const std = @import("std");
const s = @This();

const base: usize = 0x4000_0000;

const Fake = struct {
    rt: [2]s.Runtime = .{ .{}, .{} },
    /// Successive SSIFSR reads; the last value repeats.
    fsr: []const u32 = &.{0},
    fsr_i: usize = 0,
    rdr: u32 = 0x100,
    tdr: [8]u32 = undefined,
    tdr_n: usize = 0,
    fsr_writes: [4]u32 = undefined,
    fsr_n: usize = 0,
    starts: [4]struct { ch: u8, cfg: s.DmacConfig } = undefined,
    start_n: usize = 0,
    start_rc: [2]u16 = .{ 0, 0 },
    stops: [4]u8 = undefined,
    stop_n: usize = 0,
    errs: usize = 0,
    last_val: ?u32 = null,
    pub fn regs(_: *Fake, ch: u8) ?usize {
        return if (ch < 2) base + @as(usize, ch) * 0x100 else null;
    }
    pub fn read32(self: *Fake, addr: usize) u32 {
        if (addr % 0x100 == s.off_ssifrdr) {
            self.rdr += 1;
            return self.rdr;
        }
        const v = self.fsr[@min(self.fsr_i, self.fsr.len - 1)];
        self.fsr_i += 1;
        return v;
    }
    pub fn write32(self: *Fake, addr: usize, value: u32) void {
        if (addr % 0x100 == s.off_ssiftdr) {
            self.tdr[self.tdr_n] = value;
            self.tdr_n += 1;
        } else {
            self.fsr_writes[self.fsr_n] = value;
            self.fsr_n += 1;
        }
    }
    pub fn runtime(self: *Fake, ch: u8) *s.Runtime {
        return &self.rt[ch];
    }
    pub fn dmacStart(self: *Fake, ch: u8, cfg: *const s.DmacConfig) u16 {
        const rc = self.start_rc[self.start_n];
        self.starts[self.start_n] = .{ .ch = ch, .cfg = cfg.* };
        self.start_n += 1;
        return rc;
    }
    pub fn dmacStop(self: *Fake, ch: u8) u16 {
        self.stops[self.stop_n] = ch;
        self.stop_n += 1;
        return 0;
    }
    pub fn err(self: *Fake, _: [*:0]const u8) void {
        self.errs += 1;
    }
    pub fn errVal(self: *Fake, _: [*:0]const u8, value: u32) void {
        self.last_val = value;
    }
};

var tx_buf = [_]u32{ 1, 2, 3 };
var rx_buf: [4]u32 = @splat(0);

test "layouts match the C structs" {
    try std.testing.expectEqual(@as(usize, 4), @sizeOf(s.Runtime));
    try std.testing.expectEqual(@as(usize, 3), @offsetOf(s.Runtime, "dma_attached"));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(s.DmacConfig));
    try std.testing.expectEqual(@as(usize, 10), @offsetOf(s.DmacConfig, "width"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(s.DmacConfig, "dst_inc"));
    try std.testing.expectEqual(@as(usize, 1), @offsetOf(s.DmaCfg, "rx_dma_channel"));
    try std.testing.expectEqual(@sizeOf(usize), @offsetOf(s.DmaCfg, "tx_buffer"));
    try std.testing.expectEqual(3 * @sizeOf(usize), @offsetOf(s.DmaCfg, "tx_samples"));
}

test "attach starts tx and rx DMA at the FIFO registers" {
    var f = Fake{};
    const dma = s.DmaCfg{ .tx_dma_channel = 2, .rx_dma_channel = 3, .tx_buffer = &tx_buf, .rx_buffer = &rx_buf, .tx_samples = 3, .rx_samples = 4 };
    try std.testing.expectEqual(s.ok, s.attachDma(&f, 1, &dma));
    try std.testing.expectEqual(@as(usize, 2), f.start_n);
    const tx = f.starts[0];
    try std.testing.expectEqual(@as(u8, 2), tx.ch);
    try std.testing.expectEqual(@as(u32, @truncate(base + 0x100 + 0x18)), tx.cfg.dst);
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&tx_buf))), tx.cfg.src);
    try std.testing.expect(tx.cfg.src_inc and !tx.cfg.dst_inc);
    try std.testing.expectEqual(@as(u8, 2), tx.cfg.width);
    const rx = f.starts[1];
    try std.testing.expectEqual(@as(u32, @truncate(base + 0x100 + 0x1C)), rx.cfg.src);
    try std.testing.expect(rx.cfg.dst_inc and !rx.cfg.src_inc);
    try std.testing.expectEqual(@as(u16, 4), rx.cfg.count);
    try std.testing.expectEqual(s.Runtime{ .tx_dma_channel = 2, .rx_dma_channel = 3, .dma_attached = true }, f.rt[1]);
}

test "attach rejects null, bad channel and bad configs" {
    var f = Fake{};
    try std.testing.expectEqual(s.null_ptr, s.attachDma(&f, 0, null));
    try std.testing.expectEqual(s.invalid_arg, s.attachDma(&f, 2, &s.DmaCfg{}));
    try std.testing.expectEqual(@as(usize, 1), f.errs);
    try std.testing.expectEqual(s.invalid_arg, s.attachDma(&f, 0, &s.DmaCfg{}));
    try std.testing.expectEqual(s.invalid_arg, s.attachDma(&f, 0, &s.DmaCfg{ .tx_dma_channel = 0, .tx_samples = 1 }));
    try std.testing.expectEqual(s.invalid_arg, s.attachDma(&f, 0, &s.DmaCfg{ .rx_dma_channel = 0, .rx_buffer = &rx_buf }));
    try std.testing.expectEqual(@as(usize, 4), f.errs);
    try std.testing.expectEqual(@as(?u32, s.invalid_arg), f.last_val);
    try std.testing.expectEqual(@as(usize, 0), f.start_n);
}

test "rx start failure unwinds the started tx channel" {
    var f = Fake{ .start_rc = .{ 0, 0x109 } };
    const dma = s.DmaCfg{ .tx_dma_channel = 4, .rx_dma_channel = 5, .tx_buffer = &tx_buf, .rx_buffer = &rx_buf, .tx_samples = 1, .rx_samples = 1 };
    try std.testing.expectEqual(@as(u16, 0x109), s.attachDma(&f, 0, &dma));
    try std.testing.expectEqual(@as(usize, 1), f.stop_n);
    try std.testing.expectEqual(@as(u8, 4), f.stops[0]);
    try std.testing.expectEqual(s.Runtime{}, f.rt[0]);
    try std.testing.expectEqual(@as(usize, 1), f.errs);
}

test "tx start failure logs both levels and leaves rx untouched" {
    var f = Fake{ .start_rc = .{ 0x203, 0 } };
    const dma = s.DmaCfg{ .tx_dma_channel = 4, .rx_dma_channel = 5, .tx_buffer = &tx_buf, .rx_buffer = &rx_buf, .tx_samples = 1, .rx_samples = 1 };
    try std.testing.expectEqual(@as(u16, 0x203), s.attachDma(&f, 0, &dma));
    try std.testing.expectEqual(@as(usize, 1), f.start_n);
    try std.testing.expectEqual(@as(usize, 2), f.errs);
    try std.testing.expect(!f.rt[0].dma_attached);
}

test "detach stops live channels and clears the runtime" {
    var f = Fake{};
    f.rt[1] = .{ .tx_dma_channel = 6, .rx_dma_channel = s.dma_ch_unused, .initialized = true, .dma_attached = true };
    try std.testing.expectEqual(s.ok, s.detachDma(&f, 1));
    try std.testing.expectEqual(@as(usize, 1), f.stop_n);
    try std.testing.expectEqual(s.Runtime{ .initialized = true }, f.rt[1]);
    try std.testing.expectEqual(s.invalid_arg, s.detachDma(&f, 2));
}

test "attach pair records channels and maps out-of-range to unused" {
    var f = Fake{};
    try std.testing.expectEqual(s.ok, s.attachDmaPair(&f, 0, 1, 9));
    try std.testing.expectEqual(s.Runtime{ .tx_dma_channel = 1, .dma_attached = true }, f.rt[0]);
    try std.testing.expectEqual(s.invalid_arg, s.attachDmaPair(&f, 0, 8, 8));
    try std.testing.expectEqual(s.invalid_arg, s.attachDmaPair(&f, 2, 0, 0));
    try std.testing.expectEqual(@as(usize, 0), f.start_n);
}

test "send waits while TDC shows a full FIFO, then clears TDE keeping RDF" {
    var f = Fake{ .fsr = &.{ 32 << 24, 32 << 24, 31 << 24, 0 } };
    try std.testing.expectEqual(s.ok, s.sendIso(&f, 0, &tx_buf, 3));
    try std.testing.expectEqualSlices(u32, &tx_buf, f.tdr[0..f.tdr_n]);
    try std.testing.expectEqual(@as(usize, 5), f.fsr_i);
    try std.testing.expectEqualSlices(u32, &.{s.rdf_clear}, f.fsr_writes[0..f.fsr_n]);
}

test "send rejects null and bad channel" {
    var f = Fake{};
    try std.testing.expectEqual(s.null_ptr, s.sendIso(&f, 0, null, 1));
    try std.testing.expectEqual(s.invalid_arg, s.sendIso(&f, 3, &tx_buf, 1));
    try std.testing.expectEqual(@as(usize, 0), f.fsr_n);
}

test "recv drains while RDC is non-zero and clears TDE" {
    var f = Fake{ .fsr = &.{ 2 << 8, 1 << 8, 0 } };
    var got: u16 = 9;
    try std.testing.expectEqual(s.ok, s.recvIso(&f, 1, &rx_buf, 4, &got));
    try std.testing.expectEqual(@as(u16, 2), got);
    try std.testing.expectEqualSlices(u32, &.{ 0x101, 0x102 }, rx_buf[0..2]);
    try std.testing.expectEqualSlices(u32, &.{s.tde_clear}, f.fsr_writes[0..f.fsr_n]);
}

test "recv with an empty FIFO or max of zero writes nothing" {
    var f = Fake{};
    var got: u16 = 9;
    try std.testing.expectEqual(s.ok, s.recvIso(&f, 0, &rx_buf, 4, &got));
    try std.testing.expectEqual(@as(u16, 0), got);
    try std.testing.expectEqual(@as(usize, 0), f.fsr_n);
    var g = Fake{ .fsr = &.{1 << 8} };
    try std.testing.expectEqual(s.ok, s.recvIso(&g, 0, &rx_buf, 0, &got));
    try std.testing.expectEqual(@as(usize, 0), g.fsr_i);
}

test "recv rejects null buffer, null out and bad channel" {
    var f = Fake{};
    var got: u16 = 0;
    try std.testing.expectEqual(s.null_ptr, s.recvIso(&f, 0, null, 1, &got));
    try std.testing.expectEqual(s.null_ptr, s.recvIso(&f, 0, &rx_buf, 1, null));
    try std.testing.expectEqual(s.invalid_arg, s.recvIso(&f, 2, &rx_buf, 1, &got));
    try std.testing.expectEqual(@as(usize, 2), f.errs);
}
