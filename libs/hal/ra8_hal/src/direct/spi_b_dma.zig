//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_spi_write_dma / ra8_spi_read_dma (RA8FW-576).
//! ra8_dma_request and D-cache maintenance live in dma.zig and cache.zig.

const common = @import("../hal_common.zig");
const hw_cache = @import("../hw_cache.zig");
const dma = @import("../internal/spi_b_dma.zig");

const tag = "SPI_B";

pub const rx_ctx_slot = common.SharedVar([dma.channel_count]dma.RxCtx, "__ra8_hal_direct_spi_b_dma_rx_ctx", @splat(.{}));

inline fn ra8_dma_request(_p0: *const dma.Request, _p1: *u8) u16 {
    const target = @import("../dma.zig").ra8_dma_request;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
const ra8_cache_dcache_clean_by_addr = @import("cache.zig").ra8_cache_dcache_clean_by_addr;

const Hw = struct {
    pub fn dcacheLineBytes(_: Hw) u32 {
        return hw_cache.dcacheLineBytes();
    }
    pub fn dcacheClean(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub fn dcacheInvalidate(_: Hw, addr: ?*const anyopaque, size: u32) u16 {
        return hw_cache.dcacheInvalidateByAddr(addr, size);
    }
    pub fn dmaRequest(_: Hw, req: *const dma.Request, out_channel: *u8) u16 {
        return ra8_dma_request(req, out_channel);
    }
    pub const logError = common.Log(tag).logError;
    pub const logErrorVal = common.Log(tag).logErrorVal;
};

fn rxComplete(ctx: ?*anyopaque) callconv(.c) void {
    const rxc: *dma.RxCtx = @ptrCast(@alignCast(ctx orelse return));
    dma.finishRx(Hw{}, rxc);
}

pub fn ra8_spi_write_dma(channel: u8, data: ?[*]const u8, len: u16, on_complete: ?dma.CompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    return dma.writeDma(Hw{}, channel, data, len, on_complete, ctx, out_dma_channel);
}

pub fn ra8_spi_read_dma(channel: u8, out_buf: ?[*]u8, len: u16, on_complete: ?dma.CompleteFn, ctx: ?*anyopaque, out_dma_channel: ?*u8) u16 {
    if (!dma.argsOk(channel, len)) {
        if (out_buf == null) {
            common.logError(tag, "spi_read_dma: out_buf");
            return common.err_null_ptr;
        }
        if (out_dma_channel == null) {
            common.logError(tag, "spi_read_dma: out_dma_channel");
            return common.err_null_ptr;
        }
        return common.err_invalid_arg;
    }
    return dma.readDma(Hw{}, &rx_ctx_slot.ptr().*[channel], channel, out_buf, len, on_complete, ctx, rxComplete, out_dma_channel);
}
