//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the XSPI flash read path (RA8FW-870). Logic lives in
//! internal/xspi_read.zig. Program and erase reuse rangeCheck and
//! chunkHeader from Zig (xspi_program.zig, RA8FW-871).

const std = @import("std");
const common = @import("../hal_common.zig");
const dmac = @import("dmac.zig");
const periph_dma = @import("../internal/periph_dma.zig");
const cmd = @import("../internal/xspi_cmd.zig");
const ev = @import("../internal/xspi_events.zig");
const rd = @import("../internal/xspi_read.zig");

const tag = "XSPI";
const Regs = struct {
    base: usize,

    fn ptr(self: Regs, off: usize) *volatile u32 {
        return @ptrFromInt(self.base + off);
    }
    pub fn read(self: Regs, off: usize) u32 {
        return self.ptr(off).*;
    }
    pub fn write(self: Regs, off: usize, v: u32) void {
        self.ptr(off).* = v;
    }
    pub fn poll(self: Regs, iter: u32, cond: bool) bool {
        return common.mmioPoll(self.ptr(cmd.off_ints), iter, cond);
    }
};

const DmaHw = struct {
    pub fn writePeriph32(_: DmaHw, addr: usize, val: u32) void {
        common.AbsMmio.write32(.{}, addr, val);
    }
    pub fn configureAndStartDmac(_: DmaHw, plan: periph_dma.TransferPlan) u16 {
        const cfg = periph_dma.toDmacConfig(plan);
        return dmac.ra8_dmac_any_start_triggered(plan.dmac_channel, &cfg, plan.elc_event);
    }
};

pub fn planReadDma(instance: u8, dmac_channel: u8, flash_addr: u32, buf_addr: usize, len: u32) ?periph_dma.TransferPlan {
    if (len == 0 or len > rd.max_xfer or (len & 3) != 0) return null;
    if (rd.rangeCheck(flash_addr, len) != 0) return null;
    const ep: periph_dma.Peripheral = switch (instance) {
        0 => .ospi0_rx,
        1 => .ospi1_rx,
        else => return null,
    };
    const words = len / 4;
    if (words > std.math.maxInt(u16)) return null;
    return periph_dma.buildPlan(ep, dmac_channel, buf_addr, @intCast(words)) catch null;
}

pub fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) u16 {
    const out = buf orelse {
        common.logError(tag, "buf must not be nullptr");
        return common.err_null_ptr;
    };
    if (len == 0 or len > rd.max_xfer) return common.err_invalid_arg;
    const base = ev.instanceBase(instance) orelse {
        common.logError(tag, "instance out of range");
        return common.err_null_ptr;
    };
    return rd.read(Regs{ .base = base }, flash_addr, out[0..len]);
}

/// Opt-in DMAC0/DMAC1-backed XSPI read transfer wired via `periph_dma`.
/// Arms DMAC channel (`0..7` DMAC0, `8..15` DMAC1) for word transfers from
/// OSPI0/1 FIFO (`0x4026_8054` / `0x4026_8454`) into `buf` (`len` must be a
/// non-zero multiple of 4 bytes within `rd.max_xfer`).
pub fn ra8_xspi_flash_read_dma(instance: u8, dmac_channel: u8, flash_addr: u32, buf: ?[*]u8, len: u32) u16 {
    const out = buf orelse {
        common.logError(tag, "buf must not be nullptr");
        return common.err_null_ptr;
    };
    const base = ev.instanceBase(instance) orelse {
        common.logError(tag, "instance out of range");
        return common.err_null_ptr;
    };
    const plan = planReadDma(instance, dmac_channel, flash_addr, @intFromPtr(out), len) orelse {
        return common.err_invalid_arg;
    };
    const regs = Regs{ .base = base };
    const hdr_bytes: u8 = @intCast(@min(len, rd.max_chunk));
    rd.chunkHeader(regs, rd.op_read, flash_addr, hdr_bytes, 0);
    return periph_dma.startTransfer(DmaHw{}, plan);
}

test "xspi_read DMA planner binds OSPI0/1 RX over DMAC0/1 and validates alignment" {
    const p0 = planReadDma(0, 1, 0x1000, 0x2200_1000, 256).?;
    try std.testing.expectEqual(@as(usize, 0x4026_8054), p0.src_addr);
    try std.testing.expectEqual(@as(usize, 0x2200_1000), p0.dst_addr);
    try std.testing.expectEqual(@as(u16, 64), p0.count);

    const p1 = planReadDma(1, 12, 0x2000, 0x2200_2000, 128).?;
    try std.testing.expectEqual(@as(usize, 0x4026_8454), p1.src_addr);
    try std.testing.expectEqual(@as(u8, 12), p1.dmac_channel);
    try std.testing.expectEqual(@as(u16, 32), p1.count);

    try std.testing.expectEqual(@as(?periph_dma.TransferPlan, null), planReadDma(0, 0, 0, 0x2200_1000, 3));
    try std.testing.expectEqual(@as(?periph_dma.TransferPlan, null), planReadDma(2, 0, 0, 0x2200_1000, 16));
    try std.testing.expectEqual(@as(?periph_dma.TransferPlan, null), planReadDma(0, 16, 0, 0x2200_1000, 16));
}
