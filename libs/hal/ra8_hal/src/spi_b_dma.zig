//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_spi_write_dma / ra8_spi_read_dma (RA8FW-576).
//! ra8_dma_request and D-cache maintenance live in dma.zig and cache.zig.

const common = @import("hal_common.zig");
const dma = @import("internal/spi_b_dma.zig");

const tag = "SPI_B";

var rx_ctx: [dma.channel_count]dma.RxCtx = @splat(.{});

extern fn ra8_dma_request(req: *const dma.Request, out_channel: *u8) u16;
extern fn ra8_cache_dcache_line_bytes() u32;
extern fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16;
extern fn ra8_cache_dcache_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16;

const Hw = struct {
    pub fn dcacheLineBytes(_: Hw) u32 {
        return ra8_cache_dcache_line_bytes();
    }
    pub fn dcacheClean(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub fn dcacheInvalidate(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_invalidate_by_addr(addr, size);
    }
    pub fn dmaRequest(_: Hw, req: *const dma.Request, out_channel: *u8) u16 {
        return ra8_dma_request(req, out_channel);
    }
    pub fn logError(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn logErrorVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

fn rxComplete(ctx: ?*anyopaque) callconv(.c) void {
    const rxc: *dma.RxCtx = @ptrCast(@alignCast(ctx orelse return));
    dma.finishRx(Hw{}, rxc);
}

export fn ra8_spi_write_dma(channel: u8, data: ?[*]const u8, len: u16, on_complete: ?dma.CompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return dma.writeDma(Hw{}, channel, data, len, on_complete, ctx, out_dma_channel);
}

export fn ra8_spi_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, on_complete: ?dma.CompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    if (!dma.argsOk(channel, len)) {
        if (out_buf == null) {
            common.ra8_log_emit_error(tag, "spi_read_dma: out_buf");
            return common.k_ra8_err_null_ptr;
        }
        if (out_dma_channel == null) {
            common.ra8_log_emit_error(tag, "spi_read_dma: out_dma_channel");
            return common.k_ra8_err_null_ptr;
        }
        return common.k_ra8_err_invalid_arg;
    }
    return dma.readDma(Hw{}, &rx_ctx[channel], channel, out_buf, len, on_complete, ctx, rxComplete, out_dma_channel);
}
