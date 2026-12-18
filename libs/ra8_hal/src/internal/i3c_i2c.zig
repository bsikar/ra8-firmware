//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure I3C-in-I2C-mode controller logic (HUM Ch 40) paired with i3c_i2c_abi.zig.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const busy: u16 = 0x109;
pub const hw_timeout: u16 = 0x203;
pub const hw_error: u16 = 0x204;
pub const nack: u16 = 0x407;
pub const null_ptr: u16 = 0x504;

pub const channel_count: usize = 1;
pub const base_addr: usize = 0x4035_F000;
pub const poll_limit: u32 = 200_000;
pub const speed_fast_plus: u32 = 1_000_000;

pub const mstp_i3c: u16 = (1 << 8) | 4;
pub const mstp_iic0: u16 = (1 << 8) | 9;

pub const off_prts: usize = 0x000;
pub const off_cectl: usize = 0x010;
pub const off_bctl: usize = 0x014;
pub const off_rstctl: usize = 0x020;
pub const off_bfctl: usize = 0x060;
pub const off_refckctl: usize = 0x070;
pub const off_stdbr: usize = 0x074;
pub const off_ackctl: usize = 0x0A0;
pub const off_scstrctl: usize = 0x0A4;
pub const off_cndctl: usize = 0x140;
pub const off_ntdtbp0: usize = 0x158;
pub const off_bst: usize = 0x1D0;
pub const off_ntst: usize = 0x1E0;
const off_bcst: usize = 0x210;

pub const msk_prts_prtmd: u32 = 1 << 0;
pub const msk_cectl_clke: u32 = 1 << 0;
pub const msk_bctl_buse: u32 = 1 << 31;
pub const msk_rstctl_ri3crst: u32 = 1 << 0;
pub const msk_bfctl_init: u32 = (1 << 0) | (1 << 1) | (1 << 8);
pub const msk_bfctl_fmpe: u32 = 1 << 14;
pub const msk_ackctl_ackt: u32 = 1 << 1;
pub const msk_ackctl_acktwp: u32 = 1 << 2;
pub const msk_cndctl_stcnd: u32 = 1 << 0;
pub const msk_cndctl_srcnd: u32 = 1 << 1;
pub const msk_cndctl_spcnd: u32 = 1 << 2;
pub const msk_bst_stcnddf: u32 = 1 << 0;
pub const msk_bst_spcnddf: u32 = 1 << 1;
const msk_bst_nackdf: u32 = 1 << 4;
pub const msk_bst_tendf: u32 = 1 << 8;
pub const msk_bst_alf: u32 = 1 << 16;
pub const msk_bst_todf: u32 = 1 << 20;
pub const msk_bst_clear_all: u32 = msk_bst_stcnddf | msk_bst_spcnddf | msk_bst_nackdf | msk_bst_tendf | msk_bst_alf | msk_bst_todf;
const msk_ntst_tdbef0: u32 = 1 << 0;
const msk_ntst_rdbff0: u32 = 1 << 1;
const msk_bcst_bfref: u32 = 1 << 0;

pub const Cfg = extern struct {
    bus_hz: u32,
    pclka_hz: u32,
};

pub const State = extern struct {
    cb: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    initialized: bool = false,
    bus_held: bool = false,
};

pub fn lenBufInvalid(len: u32, buf: ?*const anyopaque) bool {
    return len != 0 and buf == null;
}

pub fn shouldDispatch(mask: u8, cb: ?*const anyopaque) bool {
    return mask != 0 and cb != null;
}

fn halfPeriod(bus_hz: u32, pclka_hz: u32) u8 {
    if (bus_hz == 0 or pclka_hz == 0) return 0;
    const total = pclka_hz / bus_hz;
    const half = total / 2;
    if (half == 0) return 0;
    return @truncate(@min(half - 1, 0xFF));
}

pub fn statusFromBst(bst: u32) u16 {
    if ((bst & msk_bst_nackdf) != 0) return nack;
    if ((bst & msk_bst_alf) != 0) return hw_error;
    if ((bst & msk_bst_todf) != 0) return hw_timeout;
    return ok;
}

pub fn waitNtst(hw: anytype, reg_base: usize, mask: u32) u16 {
    const addr = reg_base + off_ntst;
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        const flag_set = (hw.read32(addr) & mask) != 0;
        if (hw.poll(addr, i, flag_set)) return ok;
    }
    return hw_timeout;
}

pub fn resetBlock(hw: anytype, reg_base: usize) u16 {
    const addr = reg_base + off_rstctl;
    hw.write32(addr, msk_rstctl_ri3crst);
    hw.write32(addr, 0);
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        const clear = (hw.read32(addr) & msk_rstctl_ri3crst) == 0;
        if (hw.poll(addr, i, clear)) return ok;
    }
    return hw_timeout;
}

pub fn start(hw: anytype, reg_base: usize) void {
    hw.write32(reg_base + off_bst, hw.read32(reg_base + off_bst) & ~msk_bst_stcnddf);
    hw.write32(reg_base + off_cndctl, msk_cndctl_stcnd);
}

pub fn stop(hw: anytype, reg_base: usize) void {
    hw.write32(reg_base + off_bst, hw.read32(reg_base + off_bst) & ~msk_bst_spcnddf);
    hw.write32(reg_base + off_cndctl, msk_cndctl_spcnd);
}

pub fn clearBst(hw: anytype, reg_base: usize) void {
    hw.write32(reg_base + off_bst, hw.read32(reg_base + off_bst) & ~msk_bst_clear_all);
}

pub fn sendAddress(hw: anytype, reg_base: usize, addr_byte: u8) u16 {
    const err = waitNtst(hw, reg_base, msk_ntst_tdbef0);
    if (err != ok) return err;
    hw.write32(reg_base + off_ntdtbp0, addr_byte);
    return ok;
}

fn stdbrVal(bus_hz: u32, pclka_hz: u32) u32 {
    const half: u32 = halfPeriod(bus_hz, pclka_hz);
    return half | (half << 8);
}

pub fn init(hw: anytype, states: *[channel_count]State, channel: u8, cfg_opt: ?*const Cfg) u16 {
    const cfg = cfg_opt orelse {
        hw.err("iic_b_init: cfg");
        return null_ptr;
    };
    if (cfg.bus_hz == 0 or channel >= channel_count) return invalid_arg;
    const reg_base = base_addr;
    const m1 = hw.mstpEnable(mstp_i3c);
    if (m1 != ok) {
        hw.errVal("iic_b_init: mstp i3c", m1);
        return m1;
    }
    const m2 = hw.mstpEnable(mstp_iic0);
    if (m2 != ok) {
        hw.errVal("iic_b_init: mstp iic0", m2);
        return m2;
    }
    hw.write32(reg_base + off_cectl, msk_cectl_clke);
    hw.write32(reg_base + off_bctl, 0);
    const rst_err = resetBlock(hw, reg_base);
    if (rst_err != ok) {
        hw.errVal("iic_b_init: reset", rst_err);
        return rst_err;
    }
    hw.write32(reg_base + off_prts, msk_prts_prtmd);
    hw.write32(reg_base + off_refckctl, 0);
    hw.write32(reg_base + off_stdbr, stdbrVal(cfg.bus_hz, cfg.pclka_hz));
    const bfctl = msk_bfctl_init | (if (cfg.bus_hz >= speed_fast_plus) msk_bfctl_fmpe else @as(u32, 0));
    hw.write32(reg_base + off_bfctl, bfctl);
    hw.write32(reg_base + off_ackctl, msk_ackctl_acktwp);
    hw.write32(reg_base + off_scstrctl, 0);
    hw.write32(reg_base + off_bctl, msk_bctl_buse);
    states[channel] = .{ .cb = null, .ctx = null, .initialized = true, .bus_held = false };
    hw.infoVal("iic_b_init channel", channel);
    return ok;
}

pub fn deinit(hw: anytype, states: *[channel_count]State, channel: u8) u16 {
    if (channel >= channel_count) return invalid_arg;
    const reg_base = base_addr;
    hw.write32(reg_base + off_bctl, 0);
    hw.write32(reg_base + off_cectl, 0);
    states[channel] = .{};
    return hw.mstpDisable(mstp_i3c);
}

pub fn setClock(hw: anytype, channel: u8, bus_hz: u32, pclka_hz: u32) u16 {
    if (channel >= channel_count or bus_hz == 0 or pclka_hz == 0) return invalid_arg;
    hw.write32(base_addr + off_stdbr, stdbrVal(bus_hz, pclka_hz));
    return ok;
}

fn openPhase(hw: anytype, reg_base: usize, bus_held: bool) void {
    if (bus_held) {
        hw.write32(reg_base + off_cndctl, msk_cndctl_srcnd);
    } else {
        start(hw, reg_base);
    }
}

fn finalize(hw: anytype, states: *[channel_count]State, channel: u8, reg_base: usize, err: u16, restart: bool) void {
    if (err != ok or !restart) {
        stop(hw, reg_base);
        states[channel].bus_held = false;
    } else {
        states[channel].bus_held = true;
    }
    clearBst(hw, reg_base);
}

fn busyGate(hw: anytype, reg_base: usize, bus_held: bool) u16 {
    if (bus_held) return ok;
    return if ((hw.read32(reg_base + off_bcst) & msk_bcst_bfref) != 0) ok else busy;
}

pub fn write(hw: anytype, states: *[channel_count]State, channel: u8, target_7b: u8, data_opt: ?[*]const u8, len: u32, restart: bool) u16 {
    if (channel >= channel_count) {
        hw.err("iic_b_write: channel");
        return null_ptr;
    }
    const data = data_opt orelse {
        hw.err("iic_b_write: data");
        return null_ptr;
    };
    const reg_base = base_addr;
    const bus_held = states[channel].bus_held;
    const bg = busyGate(hw, reg_base, bus_held);
    if (bg != ok) return bg;
    clearBst(hw, reg_base);
    openPhase(hw, reg_base, bus_held);
    var err = sendAddress(hw, reg_base, (@as(u8, target_7b) << 1) | 0);
    if (err != ok) {
        stop(hw, reg_base);
        states[channel].bus_held = false;
        return err;
    }
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        err = waitNtst(hw, reg_base, msk_ntst_tdbef0);
        if (err != ok) break;
        if ((hw.read32(reg_base + off_bst) & msk_bst_nackdf) != 0) break;
        hw.write32(reg_base + off_ntdtbp0, data[i]);
    }
    const bst_err = statusFromBst(hw.read32(reg_base + off_bst));
    if (bst_err != ok) err = bst_err;
    finalize(hw, states, channel, reg_base, err, restart);
    return err;
}

pub fn read(hw: anytype, states: *[channel_count]State, channel: u8, target_7b: u8, buf_opt: ?[*]u8, len: u32, restart: bool) u16 {
    if (channel >= channel_count) {
        hw.err("iic_b_read: channel");
        return null_ptr;
    }
    const buf = buf_opt orelse {
        hw.err("iic_b_read: buf");
        return null_ptr;
    };
    if (len == 0) return invalid_arg;
    const reg_base = base_addr;
    const bus_held = states[channel].bus_held;
    const bg = busyGate(hw, reg_base, bus_held);
    if (bg != ok) return bg;
    clearBst(hw, reg_base);
    openPhase(hw, reg_base, bus_held);
    var err = sendAddress(hw, reg_base, (@as(u8, target_7b) << 1) | 1);
    if (err != ok) {
        stop(hw, reg_base);
        states[channel].bus_held = false;
        return err;
    }
    err = waitNtst(hw, reg_base, msk_ntst_rdbff0);
    if (err == ok) {
        _ = hw.read32(reg_base + off_ntdtbp0);
        var i: u32 = 0;
        while (i < len) : (i += 1) {
            if (i == len - 1) {
                hw.write32(reg_base + off_ackctl, msk_ackctl_acktwp | msk_ackctl_ackt);
            }
            err = waitNtst(hw, reg_base, msk_ntst_rdbff0);
            if (err != ok) break;
            buf[i] = @truncate(hw.read32(reg_base + off_ntdtbp0) & 0xFF);
        }
    }
    hw.write32(reg_base + off_ackctl, msk_ackctl_acktwp);
    const bst_err = statusFromBst(hw.read32(reg_base + off_bst));
    if (bst_err != ok) err = bst_err;
    finalize(hw, states, channel, reg_base, err, restart);
    return err;
}

pub fn transfer(hw: anytype, states: *[channel_count]State, channel: u8, target_7b: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) u16 {
    if (channel >= channel_count) return null_ptr;
    if (tx_len == 0 and rx_len == 0) return invalid_arg;
    if (tx_len != 0 and tx == null) return null_ptr;
    if (lenBufInvalid(rx_len, rx)) return null_ptr;
    if (tx_len != 0) {
        const w_err = write(hw, states, channel, target_7b, tx, tx_len, rx_len != 0);
        if (w_err != ok) return w_err;
    }
    if (rx_len != 0) {
        const r_err = read(hw, states, channel, target_7b, rx, rx_len, false);
        if (r_err != ok) return r_err;
    }
    return ok;
}

// --- tests ---

const std = @import("std");
const i2c = @This();

const FakeHw = struct {
    regs: [160]u32 = @splat(0),
    rx_fifo: [8]u32 = @splat(0),
    rx_head: usize = 0,
    mstp_fail: bool = false,
    poll_fail: bool = false,
    inject_nack: bool = false,

    fn slot(addr: usize) usize {
        return (addr - i2c.base_addr) / 4;
    }

    pub fn read32(self: *FakeHw, addr: usize) u32 {
        const off = addr - i2c.base_addr;
        if (off == i2c.off_ntdtbp0) {
            const v = self.rx_fifo[self.rx_head];
            if (self.rx_head + 1 < self.rx_fifo.len) self.rx_head += 1;
            return v;
        }
        return self.regs[slot(addr)];
    }
    pub fn write32(self: *FakeHw, addr: usize, val: u32) void {
        self.regs[slot(addr)] = val;
    }
    pub fn poll(self: *FakeHw, _: usize, _: u32, flag_set: bool) bool {
        if (self.poll_fail) return false;
        if (self.inject_nack) self.regs[(i2c.off_bst) / 4] |= i2c.msk_bst_nackdf;
        return flag_set;
    }
    pub fn mstpEnable(self: *FakeHw, _: u16) u16 {
        return if (self.mstp_fail) i2c.busy else i2c.ok;
    }
    pub fn mstpDisable(_: *FakeHw, _: u16) u16 {
        return i2c.ok;
    }
    pub fn err(_: *FakeHw, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
    pub fn infoVal(_: *FakeHw, _: [*:0]const u8, _: u32) void {}
};

test "i3c_i2c helpers, init, write/read/transfer" {
    try std.testing.expect(!i2c.lenBufInvalid(0, null));
    try std.testing.expect(i2c.lenBufInvalid(4, null));
    var b: u8 = 0;
    try std.testing.expect(!i2c.lenBufInvalid(4, &b));
    try std.testing.expect(!i2c.shouldDispatch(0, &b));
    try std.testing.expect(i2c.shouldDispatch(1, &b));
    try std.testing.expectEqual(@as(u8, 49), i2c.halfPeriod(100_000, 10_000_000));

    var hw = FakeHw{};
    var states: [i2c.channel_count]i2c.State = @splat(.{});
    const cfg = i2c.Cfg{ .bus_hz = 400_000, .pclka_hz = 100_000_000 };

    try std.testing.expectEqual(i2c.null_ptr, i2c.init(&hw, &states, 0, null));
    try std.testing.expectEqual(i2c.ok, i2c.init(&hw, &states, 0, &cfg));
    try std.testing.expect(states[0].initialized);

    hw.write32(i2c.base_addr + i2c.off_bcst, i2c.msk_bcst_bfref);
    hw.write32(i2c.base_addr + i2c.off_ntst, i2c.msk_ntst_tdbef0 | i2c.msk_ntst_rdbff0);
    hw.rx_fifo[0] = 0xFF;
    hw.rx_fifo[1] = 0xAB;
    hw.rx_fifo[2] = 0xCD;

    const tx = [_]u8{0x10};
    var rx = [_]u8{ 0, 0 };
    try std.testing.expectEqual(i2c.ok, i2c.transfer(&hw, &states, 0, 0x50, &tx, 1, &rx, 2));
    try std.testing.expectEqualSlices(u8, &.{ 0xAB, 0xCD }, &rx);
    try std.testing.expect(!states[0].bus_held);

    hw.inject_nack = true;
    try std.testing.expectEqual(i2c.nack, i2c.write(&hw, &states, 0, 0x50, &tx, 1, false));
    hw.inject_nack = false;
    try std.testing.expectEqual(i2c.ok, i2c.deinit(&hw, &states, 0));
    try std.testing.expect(!states[0].initialized);
}
