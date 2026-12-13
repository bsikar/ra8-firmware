//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure SCI_B controller logic (HUM Ch 38) paired with sci_abi.zig.

pub const sd = @import("sci_dma_isr.zig");

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const busy: u16 = 0x109;
pub const hw_init_failed: u16 = 0x201;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const sci0_base: usize = 0x4035_8000;
pub const channel_stride: usize = 0x100;
pub const channel_count: usize = 10;
pub const channel_max: u8 = 9;
pub const poll_budget: u32 = 0x4000;

pub const off_rdr: usize = 0x00;
pub const off_tdr: usize = 0x04;
pub const off_ccr0: usize = 0x08;
pub const off_ccr1: usize = 0x0C;
pub const off_ccr2: usize = 0x10;
pub const off_ccr3: usize = 0x14;
pub const off_ccr4: usize = 0x18;
pub const off_fcr: usize = 0x24;
pub const off_csr: usize = 0x48;
pub const off_cfclr: usize = 0x68;
pub const off_ffclr: usize = 0x70;

pub const ccr0_re: u32 = 1 << 0;
pub const ccr0_te: u32 = 1 << 4;
pub const ccr0_rie: u32 = 1 << 16;
pub const ccr0_tie: u32 = 1 << 20;
pub const ccr0_teie: u32 = 1 << 21;

pub const ccr2_brr_shift: u5 = 8;
pub const ccr2_brr_mask: u32 = 0xFF << ccr2_brr_shift;

pub const csr_tdre: u5 = 29;
pub const csr_tend: u5 = 30;
pub const csr_rdrf: u5 = 31;

pub const cfclr_default: u32 = 0x9D07_0010;
pub const ffclr_default: u32 = 0x0000_0001;
pub const rdr_data8_mask: u32 = 0xFF;

pub const dir_tx: u8 = 0x01;
pub const dir_rx: u8 = 0x02;
pub const dir_both: u8 = 0x03;

pub fn validChannel(channel: u8) bool {
    return channel <= channel_max;
}

pub fn regAddr(channel: u8, off: usize) usize {
    return sci0_base + @as(usize, channel) * channel_stride + off;
}

pub fn withBrr(ccr2: u32, brr: u8) u32 {
    return (ccr2 & ~ccr2_brr_mask) | (@as(u32, brr) << ccr2_brr_shift);
}

pub fn resetChannelState(s: *sd.State, keep_handlers: bool) void {
    if (!keep_handlers) {
        s.rx_fn = null;
        s.rx_ctx = null;
        s.tx_fn = null;
        s.tx_ctx = null;
        s.initialized = false;
    }
    s.tx_buf = null;
    s.tx_len = 0;
    s.tx_idx = 0;
    s.rx_buf = null;
    s.rx_len = 0;
    s.rx_idx = 0;
}

pub fn init(hw: anytype, states: *[channel_count]sd.State, channel: u8, cfg_opt: ?*const anyopaque) u16 {
    const cfg = cfg_opt orelse {
        hw.err("sci_init: cfg");
        return null_ptr;
    };
    if (!validChannel(channel)) return invalid_arg;
    const mst_err = hw.mstpEnable(channel);
    if (mst_err != ok) {
        hw.errVal("sci_init: mstp enable failed", mst_err);
        return hw_init_failed;
    }
    hw.write32(regAddr(channel, off_ccr0), 0);
    hw.write32(regAddr(channel, off_fcr), 0);
    hw.write32(regAddr(channel, off_ccr1), hw.ccr1(cfg));
    hw.write32(regAddr(channel, off_ccr3), hw.ccr3(cfg));
    hw.write32(regAddr(channel, off_ccr2), hw.ccr2(cfg));
    hw.write32(regAddr(channel, off_ccr4), 0);
    hw.write32(regAddr(channel, off_cfclr), cfclr_default);
    hw.write32(regAddr(channel, off_ffclr), ffclr_default);
    hw.write32(regAddr(channel, off_ccr0), ccr0_te | ccr0_re);
    resetChannelState(&states[channel], true);
    states[channel].initialized = true;
    hw.infoVal("sci_init channel", channel);
    return ok;
}

pub fn deinit(hw: anytype, states: *[channel_count]sd.State, channel: u8) u16 {
    if (!validChannel(channel)) return invalid_arg;
    const saved = hw.guardEnter();
    hw.write32(regAddr(channel, off_ccr0), 0);
    resetChannelState(&states[channel], false);
    hw.guardExit(saved);
    return hw.mstpDisable(channel);
}

fn waitCsrBit(hw: anytype, channel: u8, bit: u5) u16 {
    const addr = regAddr(channel, off_csr);
    const mask: u32 = @as(u32, 1) << bit;
    var i: u32 = 0;
    while (i < poll_budget) : (i += 1) {
        const cond = (hw.read32(addr) & mask) != 0;
        if (hw.waitEval(addr, i, cond)) return ok;
    }
    return hw_timeout;
}

pub fn putcPolling(hw: anytype, channel: u8, byte: u8) u16 {
    if (!validChannel(channel)) return invalid_arg;
    const err = waitCsrBit(hw, channel, csr_tdre);
    if (err != ok) return err;
    hw.write32(regAddr(channel, off_tdr), byte);
    return ok;
}

pub fn getcPolling(hw: anytype, channel: u8, out_opt: ?*u8) u16 {
    const out = out_opt orelse {
        hw.err("getc: out_byte");
        return null_ptr;
    };
    if (!validChannel(channel)) return invalid_arg;
    const err = waitCsrBit(hw, channel, csr_rdrf);
    if (err != ok) return err;
    out.* = @truncate(hw.read32(regAddr(channel, off_rdr)) & rdr_data8_mask);
    return ok;
}

pub fn writePolling(hw: anytype, channel: u8, data_opt: ?[*]const u8, len: u32) u16 {
    if (data_opt == null and len != 0) return null_ptr;
    if (!validChannel(channel)) return invalid_arg;
    if (len == 0) return ok;
    const data = data_opt.?;
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        const err = putcPolling(hw, channel, data[i]);
        if (err != ok) return err;
    }
    return waitCsrBit(hw, channel, csr_tend);
}

pub fn flush(hw: anytype, channel: u8) u16 {
    if (!validChannel(channel)) return invalid_arg;
    return waitCsrBit(hw, channel, csr_tend);
}

pub fn setBaud(hw: anytype, channel: u8, baud: u32, pclk_hz: u32) u16 {
    if (!validChannel(channel) or baud == 0) return invalid_arg;
    const brr = hw.brr(pclk_hz, baud);
    const saved = hw.guardEnter();
    const addr = regAddr(channel, off_ccr2);
    hw.write32(addr, withBrr(hw.read32(addr), brr));
    hw.guardExit(saved);
    return ok;
}

pub fn writeAsync(hw: anytype, states: *[channel_count]sd.State, channel: u8, data_opt: ?[*]const u8, len: u32) u16 {
    if (data_opt == null and len != 0) return null_ptr;
    if (!validChannel(channel) or !states[channel].initialized) return invalid_arg;
    if (states[channel].tx_len != 0) return busy;
    if (len == 0) return ok;
    const saved = hw.guardEnter();
    states[channel].tx_buf = data_opt;
    states[channel].tx_len = len;
    states[channel].tx_idx = 0;
    const ccr0_addr = regAddr(channel, off_ccr0);
    hw.write32(ccr0_addr, hw.read32(ccr0_addr) | ccr0_tie);
    hw.guardExit(saved);
    return ok;
}

pub fn readAsync(hw: anytype, states: *[channel_count]sd.State, channel: u8, buf_opt: ?[*]u8, len: u32) u16 {
    if (buf_opt == null and len != 0) return null_ptr;
    if (!validChannel(channel) or !states[channel].initialized) return invalid_arg;
    if (states[channel].rx_len != 0) return busy;
    if (len == 0) return ok;
    const saved = hw.guardEnter();
    states[channel].rx_buf = buf_opt;
    states[channel].rx_len = len;
    states[channel].rx_idx = 0;
    const ccr0_addr = regAddr(channel, off_ccr0);
    hw.write32(ccr0_addr, hw.read32(ccr0_addr) | ccr0_rie);
    hw.guardExit(saved);
    return ok;
}

pub fn abort(hw: anytype, states: *[channel_count]sd.State, channel: u8, direction: u8) u16 {
    if (!validChannel(channel)) return invalid_arg;
    if (direction != dir_tx and direction != dir_rx and direction != dir_both) return invalid_arg;
    const saved = hw.guardEnter();
    const ccr0_addr = regAddr(channel, off_ccr0);
    if ((direction & dir_tx) != 0) {
        hw.write32(ccr0_addr, hw.read32(ccr0_addr) & ~(ccr0_tie | ccr0_teie));
        states[channel].tx_buf = null;
        states[channel].tx_len = 0;
        states[channel].tx_idx = 0;
    }
    if ((direction & dir_rx) != 0) {
        hw.write32(ccr0_addr, hw.read32(ccr0_addr) & ~ccr0_rie);
        states[channel].rx_buf = null;
        states[channel].rx_len = 0;
        states[channel].rx_idx = 0;
    }
    hw.guardExit(saved);
    return ok;
}

pub fn readStop(hw: anytype, states: *[channel_count]sd.State, channel: u8, rem_opt: ?*u32) u16 {
    const rem = rem_opt orelse {
        hw.err("read_stop: remaining");
        return null_ptr;
    };
    if (!validChannel(channel)) return invalid_arg;
    const saved = hw.guardEnter();
    const len = states[channel].rx_len;
    const idx = states[channel].rx_idx;
    rem.* = if (len > idx) len - idx else 0;
    states[channel].rx_buf = null;
    states[channel].rx_len = 0;
    states[channel].rx_idx = 0;
    const ccr0_addr = regAddr(channel, off_ccr0);
    hw.write32(ccr0_addr, hw.read32(ccr0_addr) & ~ccr0_rie);
    hw.guardExit(saved);
    return ok;
}

pub fn receiveSuspend(hw: anytype, channel: u8) u16 {
    if (!validChannel(channel)) return invalid_arg;
    const saved = hw.guardEnter();
    const ccr0_addr = regAddr(channel, off_ccr0);
    hw.write32(ccr0_addr, hw.read32(ccr0_addr) & ~ccr0_re);
    hw.guardExit(saved);
    return ok;
}

pub fn receiveResume(hw: anytype, channel: u8) u16 {
    if (!validChannel(channel)) return invalid_arg;
    const saved = hw.guardEnter();
    const ccr0_addr = regAddr(channel, off_ccr0);
    hw.write32(ccr0_addr, hw.read32(ccr0_addr) | ccr0_re);
    hw.guardExit(saved);
    return ok;
}
