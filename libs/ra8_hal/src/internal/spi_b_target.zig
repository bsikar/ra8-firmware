//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPI_B target (peripheral) mode, one byte per exchange (RA8FW-596). Pure:
//! `regs` reads and writes a channel's 32-bit registers by offset, `c`
//! reaches module stop and logging. Offsets follow r_spi_regs_t.

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_hw_timeout: u16 = 0x203;
pub const err_null_ptr: u16 = 0x504;

pub const base0: usize = 0x4035C000;
pub const stride: usize = 0x100;
pub const channel_count: u8 = 2;
pub const poll_limit: u32 = 200000;

pub const off_spdr: usize = 0x00;
pub const off_spdecr: usize = 0x04;
const off_spcr: usize = 0x08;
pub const off_spcr2: usize = 0x0C;
pub const off_spcr3: usize = 0x10;
const off_spcmd0: usize = 0x14;
pub const off_spdcr: usize = 0x40;
pub const off_spdcr2: usize = 0x44;
const off_spsr: usize = 0x50;
const off_spsrc: usize = 0x68;
const off_spfcr: usize = 0x6C;

pub const spsr_sptef: u32 = 0x2000_0000;
pub const spsr_sprf: u32 = 0x8000_0000;
pub const spsrc_all: u32 = 0xFD80_0000;
const spcr_target: u32 = 0x4001; // SPE | MODFEN
const spfcr_spfrst: u32 = 0x1;

/// MSTPB19 SPI0, MSTPB18 SPI1.
pub fn mstpId(channel: u8) u16 {
    return (1 << 8) | @as(u16, 19 - channel);
}

/// `ra8_spi_cfg_t`.
pub const Cfg = extern struct {
    baud_hz: u32,
    pclka_hz: u32,
    mode: u8,
    lsb_first: bool,
    loopback: bool,
};

/// SPCMD0: CPHA/CPOL from the SPI mode, LSBF, 8-bit frames.
pub fn spcmd(cfg: *const Cfg) u32 {
    var v: u32 = switch (cfg.mode) {
        1 => 0x1,
        2 => 0x2,
        3 => 0x3,
        else => 0,
    };
    if (cfg.lsb_first) v |= 0x1000;
    return v | (7 << 16);
}

/// ra8_hw_wait_flag_set32: up to `poll_limit` reads, then hw_timeout.
fn waitSet(regs: anytype, channel: u8, mask: u32) u16 {
    for (0..poll_limit) |_| {
        if (regs.read32(channel, off_spsr) & mask != 0) return ok;
    }
    return err_hw_timeout;
}

fn program(regs: anytype, ch: u8, cfg: *const Cfg) void {
    regs.write32(ch, off_spsrc, spsrc_all);
    regs.write32(ch, off_spcr3, 0);
    regs.write32(ch, off_spdecr, 0);
    regs.write32(ch, off_spcr2, 0);
    regs.write32(ch, off_spcmd0, spcmd(cfg));
    regs.write32(ch, off_spdcr, 0);
    regs.write32(ch, off_spdcr2, 0);
    regs.write32(ch, off_spfcr, spfcr_spfrst);
    regs.write32(ch, off_spsrc, spsrc_all);
}

pub fn init(regs: anytype, c: anytype, channel: u8, cfg: ?*const Cfg) u16 {
    const k = cfg orelse {
        c.err("target_init: cfg");
        return err_null_ptr;
    };
    if (channel >= channel_count) return err_invalid_arg;
    const err = c.mstpEnable(mstpId(channel));
    if (err != ok) {
        c.fail("target_init: mstp", err);
        return err;
    }
    regs.write32(channel, off_spcr, 0);
    program(regs, channel, k);
    regs.write32(channel, off_spcr, spcr_target);
    c.infoVal("target_init channel", channel);
    return ok;
}

pub fn xfer(regs: anytype, c: anytype, channel: u8, tx: u8, rx: ?*u8) u16 {
    if (channel >= channel_count) {
        c.err("target_xfer: channel out of range");
        return err_null_ptr;
    }
    var err = waitSet(regs, channel, spsr_sptef);
    if (err != ok) return err;
    regs.write32(channel, off_spdr, tx);
    regs.write32(channel, off_spsrc, spsr_sptef);
    err = waitSet(regs, channel, spsr_sprf);
    if (err != ok) return err;
    const received: u8 = @truncate(regs.read32(channel, off_spdr));
    regs.write32(channel, off_spsrc, spsr_sprf);
    if (rx) |p| p.* = received;
    return ok;
}

// --- tests ---

const std = @import("std");
const tgt = @This();

/// Two 256-byte channel banks; SPSR reads report `ready` after `busy` polls.
const Regs = struct {
    mem: [2][64]u32 = @splat(@as([64]u32, @splat(0))),
    busy: u32 = 0,
    ready: u32 = 0xA000_0000,
    rx_byte: u32 = 0x1A5,
    writes: u32 = 0,

    pub fn read32(self: *Regs, ch: u8, off: usize) u32 {
        if (off == tgt.off_spsr) {
            if (self.busy > 0) {
                self.busy -= 1;
                return 0;
            }
            return self.ready;
        }
        if (off == tgt.off_spdr) return self.rx_byte;
        return self.mem[ch][off / 4];
    }
    pub fn write32(self: *Regs, ch: u8, off: usize, v: u32) void {
        self.mem[ch][off / 4] = v;
        self.writes += 1;
    }
    fn at(self: *const Regs, ch: u8, off: usize) u32 {
        return self.mem[ch][off / 4];
    }
};

const Svc = struct {
    mstp_err: u16 = 0,
    mstp_id: u16 = 0,
    last: [*:0]const u8 = "",
    info_val: u32 = 0xFF,

    pub fn mstpEnable(self: *Svc, id: u16) u16 {
        self.mstp_id = id;
        return self.mstp_err;
    }
    pub fn infoVal(self: *Svc, _: [*:0]const u8, v: u32) void {
        self.info_val = v;
    }
    pub fn err(self: *Svc, msg: [*:0]const u8) void {
        self.last = msg;
    }
    pub fn fail(self: *Svc, msg: [*:0]const u8, _: u16) void {
        self.last = msg;
    }
};

fn testCfg(mode: u8, lsb: bool) tgt.Cfg {
    return .{ .baud_hz = 1_000_000, .pclka_hz = 100_000_000, .mode = mode, .lsb_first = lsb, .loopback = false };
}

test "Cfg matches ra8_spi_cfg_t" {
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(tgt.Cfg));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(tgt.Cfg, "mode"));
    try std.testing.expectEqual(@as(usize, 9), @offsetOf(tgt.Cfg, "lsb_first"));
}

test "spcmd maps the SPI mode, LSB-first and 8-bit frames" {
    try std.testing.expectEqual(@as(u32, 0x70000), tgt.spcmd(&testCfg(0, false)));
    try std.testing.expectEqual(@as(u32, 0x70001), tgt.spcmd(&testCfg(1, false)));
    try std.testing.expectEqual(@as(u32, 0x70002), tgt.spcmd(&testCfg(2, false)));
    try std.testing.expectEqual(@as(u32, 0x71003), tgt.spcmd(&testCfg(3, true)));
    try std.testing.expectEqual(@as(u32, 0x70000), tgt.spcmd(&testCfg(9, false)));
}

test "mstpId picks MSTPB19 for SPI0 and MSTPB18 for SPI1" {
    try std.testing.expectEqual(@as(u16, 0x113), tgt.mstpId(0));
    try std.testing.expectEqual(@as(u16, 0x112), tgt.mstpId(1));
}

test "init checks cfg before the channel and programs target mode" {
    var r = Regs{};
    var c = Svc{};
    const k = testCfg(3, true);
    try std.testing.expectEqual(tgt.err_null_ptr, tgt.init(&r, &c, 7, null));
    try std.testing.expectEqualStrings("target_init: cfg", std.mem.span(c.last));
    try std.testing.expectEqual(tgt.err_invalid_arg, tgt.init(&r, &c, 2, &k));
    try std.testing.expectEqual(tgt.ok, tgt.init(&r, &c, 1, &k));
    try std.testing.expectEqual(@as(u16, 0x112), c.mstp_id);
    try std.testing.expectEqual(tgt.spcr_target, r.at(1, tgt.off_spcr));
    try std.testing.expectEqual(@as(u32, 0x71003), r.at(1, tgt.off_spcmd0));
    try std.testing.expectEqual(@as(u32, 1), r.at(1, tgt.off_spfcr));
    try std.testing.expectEqual(tgt.spsrc_all, r.at(1, tgt.off_spsrc));
    try std.testing.expectEqual(@as(u32, 1), c.info_val);
}

test "init hands up an mstp failure before touching registers" {
    var r = Regs{};
    var c = Svc{ .mstp_err = 0x201 };
    const k = testCfg(0, false);
    try std.testing.expectEqual(@as(u16, 0x201), tgt.init(&r, &c, 0, &k));
    try std.testing.expectEqual(@as(u32, 0), r.writes);
    try std.testing.expectEqualStrings("target_init: mstp", std.mem.span(c.last));
}

test "xfer exchanges one byte and clears both flags" {
    var r = Regs{ .busy = 3 };
    var c = Svc{};
    var rx: u8 = 0;
    try std.testing.expectEqual(tgt.ok, tgt.xfer(&r, &c, 0, 0x5A, &rx));
    try std.testing.expectEqual(@as(u8, 0xA5), rx);
    try std.testing.expectEqual(tgt.spsr_sprf, r.at(0, tgt.off_spsrc));
    try std.testing.expectEqual(@as(u32, 0x5A), r.at(0, tgt.off_spdr));
    try std.testing.expectEqual(tgt.ok, tgt.xfer(&r, &c, 0, 1, null));
}

test "xfer refuses a bad channel and times out on a stuck flag" {
    var r = Regs{ .ready = tgt.spsr_sptef };
    var c = Svc{};
    try std.testing.expectEqual(tgt.err_null_ptr, tgt.xfer(&r, &c, 2, 0, null));
    try std.testing.expectEqualStrings("target_xfer: channel out of range", std.mem.span(c.last));
    try std.testing.expectEqual(tgt.err_hw_timeout, tgt.xfer(&r, &c, 1, 0, null));
    r.ready = 0;
    try std.testing.expectEqual(tgt.err_hw_timeout, tgt.xfer(&r, &c, 1, 0, null));
}
