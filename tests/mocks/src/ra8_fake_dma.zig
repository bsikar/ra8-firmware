// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-test DMA transfer fake implementation.

const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");

pub const Err = err.Err;
pub const channel_count: u8 = 8;

const dmac_width_byte: u8 = 0;
const dmac_width_half: u8 = 1;

fn internalSizeBytes(width: u8) u8 {
    if (width == dmac_width_byte) return 1;
    if (width == dmac_width_half) return 2;
    return 4;
}

pub fn memcpy(channel: u8) Err {
    const req = hal.abi.ra8_dma_fake_peek_request(channel) orelse return err.invalid_arg;

    const bpe = internalSizeBytes(req.*.width);
    var src_ptr: usize = @intCast(req.*.src_addr);
    var dst_ptr: usize = @intCast(req.*.dst_addr);

    var i: u32 = 0;
    while (i < req.*.count) : (i += 1) {
        if (bpe == 1) {
            const dst: *volatile u8 = @ptrFromInt(dst_ptr);
            const src: *const volatile u8 = @ptrFromInt(src_ptr);
            dst.* = src.*;
        } else if (bpe == 2) {
            const dst: *volatile u16 = @ptrFromInt(dst_ptr);
            const src: *const volatile u16 = @ptrFromInt(src_ptr);
            dst.* = src.*;
        } else {
            const dst: *volatile u32 = @ptrFromInt(dst_ptr);
            const src: *const volatile u32 = @ptrFromInt(src_ptr);
            dst.* = src.*;
        }
        if (req.*.src_inc) src_ptr +%= bpe;
        if (req.*.dst_inc) dst_ptr +%= bpe;
    }

    if (soc.dmac.ra8_dmac(channel)) |reg| {
        const vreg: *volatile soc.dmac.RDmacChannelRegs = @volatileCast(reg);
        vreg.DMCRA = 0;
    }
    return err.ok;
}

pub fn complete(channel: u8) Err {
    if (channel >= channel_count) {
        return err.invalid_arg;
    }
    hal.abi.ra8_dma_dispatch_complete(channel);
    return err.ok;
}

pub const ra8_fake_dma_memcpy = memcpy;
pub const ra8_fake_dma_complete = complete;
