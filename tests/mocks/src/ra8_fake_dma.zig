// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-test DMA transfer fake implementation.

const c = @import("mocks_src_compat");

fn internalSizeBytes(width: c.ra8_dmac_width_t) u8 {
    if (width == c.k_ra8_dmac_width_byte) return 1;
    if (width == c.k_ra8_dmac_width_half) return 2;
    return 4;
}

export fn ra8_fake_dma_memcpy(channel: u8) callconv(.c) c.ra8_err_t {
    const req = c.ra8_dma_fake_peek_request(channel) orelse return c.k_ra8_err_invalid_arg;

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

    if (c.ra8_dmac(channel)) |reg| {
        const vreg: *volatile c.r_dmac_channel_regs_t = @volatileCast(reg);
        vreg.DMCRA = 0;
    }
    return c.k_ra8_ok;
}

export fn ra8_fake_dma_complete(channel: u8) callconv(.c) c.ra8_err_t {
    if (channel >= c.k_ra8_dma_channel_count) {
        return c.k_ra8_err_invalid_arg;
    }
    c.ra8_dma_dispatch_complete(channel);
    return c.k_ra8_ok;
}
