//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for SCI DMA TX/RX and the TXI/RXI/ERI dispatchers (RA8FW-592).
//! s_sci_state is defined in sci.zig; ra8_dma_request lives in dma.zig and
//! ra8_sci_clear_errors lives in sci_ctl.zig. Logic is in internal/sci_dma_isr.zig.

const common = @import("../hal_common.zig");
const sd = @import("../internal/sci_dma_isr.zig");

const tag = "SCI";
const sci0_base: usize = 0x4035_8000;
const channel_stride: usize = 0x100;
const off_rdr: usize = 0x00;
const off_tdr: usize = 0x04;
const off_ccr0: usize = 0x08;

inline fn ra8_sci_state_ptr() *[@as(usize, sd.channel_max) + 1]sd.State {
    return @ptrCast(@alignCast(@import("../sci.zig").ra8_sci_state_slot.ptr()));
}
inline fn ra8_dma_request(_p0: *const anyopaque, _p1: *u8) u16 {
    const target = @import("../dma.zig").ra8_dma_request;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
const ra8_sci_clear_errors = @import("sci_ctl.zig").ra8_sci_clear_errors;

comptime {
    if (@sizeOf(sd.DmaRequest) != 40 and @sizeOf(usize) == 8) @compileError("ra8_dma_request_t is 40 bytes on host");
    if (@offsetOf(sd.DmaRequest, "trigger") != 22 and @sizeOf(usize) == 8) @compileError("trigger sits at +22");
    if (@sizeOf(sd.State) != 72 and @sizeOf(usize) == 8) @compileError("ra8_sci_state_t is 72 bytes on host");
    if (@offsetOf(sd.State, "rx_idx") != 68 and @sizeOf(usize) == 8) @compileError("rx_idx sits at +68");
}

const Mmio = struct {
    base: usize,
    fn reg(self: Mmio, off: usize) *volatile u32 {
        return @ptrFromInt(self.base + off);
    }
    pub fn readCcr0(self: Mmio) u32 {
        return self.reg(off_ccr0).*;
    }
    pub fn writeCcr0(self: Mmio, v: u32) void {
        self.reg(off_ccr0).* = v;
    }
    pub fn readRdr(self: Mmio) u32 {
        return self.reg(off_rdr).*;
    }
    pub fn writeTdr(self: Mmio, b: u8) void {
        self.reg(off_tdr).* = b;
    }
};

fn mmio(channel: u8) Mmio {
    return .{ .base = sci0_base + @as(usize, channel) * channel_stride };
}

pub fn ra8_sci_write_dma(channel: u8, data: ?[*]const u8, len: u16, done: ?sd.DoneFn, ctx: ?*anyopaque, out: ?*u8) u16 {
    const src = data orelse return common.nullPtr(tag, "write_dma: data");
    const o = out orelse return common.nullPtr(tag, "write_dma: out_dma_channel");
    if (!sd.argsOk(channel, len)) return common.err_invalid_arg;
    const req = sd.makeRequest(@intFromPtr(src), mmio(channel).base + off_tdr, len, true, false, done, ctx);
    return ra8_dma_request(&req, o);
}

pub fn ra8_sci_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, done: ?sd.DoneFn, ctx: ?*anyopaque, out: ?*u8) u16 {
    const dst = out_buf orelse return common.nullPtr(tag, "read_dma: out_buf");
    const o = out orelse return common.nullPtr(tag, "read_dma: out_dma_channel");
    if (!sd.argsOk(channel, len)) return common.err_invalid_arg;
    const req = sd.makeRequest(mmio(channel).base + off_rdr, @intFromPtr(dst), len, false, true, done, ctx);
    return ra8_dma_request(&req, o);
}

pub fn ra8_sci_dispatch_txi(channel: u8) void {
    if (channel > sd.channel_max) return;
    sd.dispatchTxi(mmio(channel), &ra8_sci_state_ptr().*[channel]);
}

pub fn ra8_sci_dispatch_rxi(channel: u8) void {
    if (channel > sd.channel_max) return;
    sd.dispatchRxi(mmio(channel), &ra8_sci_state_ptr().*[channel]);
}

pub fn ra8_sci_dispatch_eri(channel: u8) void {
    if (channel > sd.channel_max) return;
    _ = ra8_sci_clear_errors(channel);
}
