//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP32-C6 SDIO 4-bit host transport adapter (`RA8HW-A-58` / `RA8FW-2476`).
//! Implements ESP-Hosted OSI SDIO vtable slots (`_h_sdio_*`) using CMD52
//! register access, CMD53 multi-block transfers (512 B block alignment), and
//! ESP32-C6 SLCHOST register protocol over an injectable `SdioHostOps` backend.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");

/// ESP32-C6 SDIO function 1 SLCHOST register constants (ESP-Hosted SDIO spec).
pub const sdio_func_1: u8 = 1;
pub const sdio_block_size: u16 = 512;
pub const esp_slave_slchost_base: u32 = 0x3FF5_5000;
pub const esp_slave_int_raw_reg: u32 = 0x0050;
pub const esp_slave_int_clr_reg: u32 = 0x00D4;
pub const esp_slave_packet_len_reg: u32 = 0x0060;
pub const esp_slave_token_rdata: u32 = 0x0044;
pub const esp_slave_cmd53_end_addr: u32 = 0x1F800;

/// Injectable SDIO host controller operations (backed by `ra8_hal` SDHI or mock).
pub const SdioHostOps = struct {
    card_init: *const fn (ctx: ?*anyopaque, bus_width_4bit: bool) abi.Ra8Err,
    card_deinit: *const fn (ctx: ?*anyopaque) abi.Ra8Err,
    cmd52_read: *const fn (ctx: ?*anyopaque, func: u8, addr: u32, out_byte: *u8) abi.Ra8Err,
    cmd52_write: *const fn (ctx: ?*anyopaque, func: u8, addr: u32, byte: u8) abi.Ra8Err,
    cmd53_read: *const fn (ctx: ?*anyopaque, func: u8, addr: u32, dst: [*]u8, len: u16, block_mode: bool) abi.Ra8Err,
    cmd53_write: *const fn (ctx: ?*anyopaque, func: u8, addr: u32, src: [*]const u8, len: u16, block_mode: bool) abi.Ra8Err,
    wait_irq: *const fn (ctx: ?*anyopaque, timeout_ticks: u32) abi.Ra8Err,
};

pub const SdioContext = struct {
    ops: SdioHostOps,
    hw_ctx: ?*anyopaque = null,
    initialized: bool = false,
    bus_4bit: bool = true,
    tx_packets: u32 = 0,
    rx_packets: u32 = 0,
};

/// Compute ESP32-C6 CMD53 address for a transfer of `len` bytes (`END_ADDR - len`).
pub fn espCmd53Addr(len: u16) u32 {
    return esp_slave_cmd53_end_addr - @as(u32, len);
}

/// Round transfer length up to the next 4-byte or 512-byte SDIO block boundary.
pub fn padTransferLen(len: u16) u16 {
    if (len == 0) return 0;
    if (len <= sdio_block_size) {
        return (len + 3) & ~@as(u16, 3);
    }
    const rem = len % sdio_block_size;
    return if (rem == 0) len else len + (sdio_block_size - rem);
}

fn fromCtx(raw: ?*anyopaque) ?*SdioContext {
    const p = raw orelse return null;
    return @ptrCast(@alignCast(p));
}

fn sdioCardInit(raw_ctx: ?*anyopaque, show_config: bool) i32 {
    _ = show_config;
    const ctx = fromCtx(raw_ctx) orelse return abi.osiResult(error.InvalidArg);
    const err = ctx.ops.card_init(ctx.hw_ctx, ctx.bus_4bit);
    if (err == abi.ok) ctx.initialized = true;
    return abi.osiResult(abi.osiFromRa8Err(err));
}

fn sdioCardDeinit(raw_ctx: ?*anyopaque) i32 {
    const ctx = fromCtx(raw_ctx) orelse return abi.osiResult(error.InvalidArg);
    const err = ctx.ops.card_deinit(ctx.hw_ctx);
    ctx.initialized = false;
    return abi.osiResult(abi.osiFromRa8Err(err));
}

fn sdioReadReg(raw_ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) i32 {
    _ = lock_required;
    const ctx = fromCtx(raw_ctx) orelse return abi.osiResult(error.InvalidArg);
    const dst = data orelse return abi.osiResult(error.InvalidArg);
    if (!ctx.initialized or size == 0) return abi.osiResult(error.InvalidArg);
    for (0..size) |i| {
        const err = ctx.ops.cmd52_read(ctx.hw_ctx, sdio_func_1, reg + @as(u32, @intCast(i)), &dst[i]);
        if (err != abi.ok) return abi.osiResult(abi.osiFromRa8Err(err));
    }
    return abi.osiResult({});
}

fn sdioWriteReg(raw_ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) i32 {
    _ = lock_required;
    const ctx = fromCtx(raw_ctx) orelse return abi.osiResult(error.InvalidArg);
    const src = data orelse return abi.osiResult(error.InvalidArg);
    if (!ctx.initialized or size == 0) return abi.osiResult(error.InvalidArg);
    for (0..size) |i| {
        const err = ctx.ops.cmd52_write(ctx.hw_ctx, sdio_func_1, reg + @as(u32, @intCast(i)), src[i]);
        if (err != abi.ok) return abi.osiResult(abi.osiFromRa8Err(err));
    }
    return abi.osiResult({});
}

fn sdioReadBlock(raw_ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) i32 {
    _ = lock_required;
    const ctx = fromCtx(raw_ctx) orelse return abi.osiResult(error.InvalidArg);
    const dst = data orelse return abi.osiResult(error.InvalidArg);
    if (!ctx.initialized or size == 0) return abi.osiResult(error.InvalidArg);
    const use_blocks = size >= sdio_block_size and (size % sdio_block_size) == 0;
    const err = ctx.ops.cmd53_read(ctx.hw_ctx, sdio_func_1, reg, dst, size, use_blocks);
    if (err == abi.ok) ctx.rx_packets += 1;
    return abi.osiResult(abi.osiFromRa8Err(err));
}

fn sdioWriteBlock(raw_ctx: ?*anyopaque, reg: u32, data: ?[*]u8, size: u16, lock_required: bool) i32 {
    _ = lock_required;
    const ctx = fromCtx(raw_ctx) orelse return abi.osiResult(error.InvalidArg);
    const src = data orelse return abi.osiResult(error.InvalidArg);
    if (!ctx.initialized or size == 0) return abi.osiResult(error.InvalidArg);
    const use_blocks = size >= sdio_block_size and (size % sdio_block_size) == 0;
    const err = ctx.ops.cmd53_write(ctx.hw_ctx, sdio_func_1, reg, src, size, use_blocks);
    if (err == abi.ok) ctx.tx_packets += 1;
    return abi.osiResult(abi.osiFromRa8Err(err));
}

fn sdioWaitIntr(raw_ctx: ?*anyopaque, ticks_to_wait: u32) i32 {
    const ctx = fromCtx(raw_ctx) orelse return abi.osiResult(error.InvalidArg);
    if (!ctx.initialized) return abi.osiResult(error.InvalidArg);
    return abi.osiResult(abi.osiFromRa8Err(ctx.ops.wait_irq(ctx.hw_ctx, ticks_to_wait)));
}

/// Bind all 7 SDIO transport slots in an ESP-Hosted OSI function table (`RA8FW-2476`).
pub fn sdioBind(out_opt: ?*abi.HostedOsiFuncs) abi.Ra8Err {
    const out = out_opt orelse return abi.null_ptr;
    out._h_sdio_card_init = sdioCardInit;
    out._h_sdio_card_deinit = sdioCardDeinit;
    out._h_sdio_read_reg = sdioReadReg;
    out._h_sdio_write_reg = sdioWriteReg;
    out._h_sdio_read_block = sdioReadBlock;
    out._h_sdio_write_block = sdioWriteBlock;
    out._h_sdio_wait_slave_intr = sdioWaitIntr;
    return abi.ok;
}

test "RA8FW-2476: SDIO transport CMD52/CMD53/IRQ lifecycle and block padding" {
    const Mock = struct {
        regs: [256]u8 = @splat(0),
        last_block_mode: bool = false,
        irq_waits: u32 = 0,
        last_buf: [512]u8 = @splat(0),
        fn initFn(_: ?*anyopaque, _: bool) abi.Ra8Err {
            return abi.ok;
        }
        fn deinitFn(_: ?*anyopaque) abi.Ra8Err {
            return abi.ok;
        }
        fn r52(raw: ?*anyopaque, _: u8, addr: u32, out: *u8) abi.Ra8Err {
            const m: *@This() = @ptrCast(@alignCast(raw.?));
            out.* = m.regs[addr & 0xFF];
            return abi.ok;
        }
        fn w52(raw: ?*anyopaque, _: u8, addr: u32, byte: u8) abi.Ra8Err {
            const m: *@This() = @ptrCast(@alignCast(raw.?));
            m.regs[addr & 0xFF] = byte;
            return abi.ok;
        }
        fn r53(raw: ?*anyopaque, _: u8, _: u32, dst: [*]u8, len: u16, blk: bool) abi.Ra8Err {
            const m: *@This() = @ptrCast(@alignCast(raw.?));
            m.last_block_mode = blk;
            @memcpy(dst[0..len], m.last_buf[0..len]);
            return abi.ok;
        }
        fn w53(raw: ?*anyopaque, _: u8, _: u32, src: [*]const u8, len: u16, blk: bool) abi.Ra8Err {
            const m: *@This() = @ptrCast(@alignCast(raw.?));
            m.last_block_mode = blk;
            @memcpy(m.last_buf[0..len], src[0..len]);
            return abi.ok;
        }
        fn waitIrq(raw: ?*anyopaque, _: u32) abi.Ra8Err {
            const m: *@This() = @ptrCast(@alignCast(raw.?));
            m.irq_waits += 1;
            return abi.ok;
        }
    };

    try std.testing.expectEqual(@as(u16, 64), padTransferLen(61));
    try std.testing.expectEqual(@as(u16, 1024), padTransferLen(600));
    try std.testing.expectEqual(@as(u32, 0x1F600), espCmd53Addr(512));

    var mock = Mock{};
    var sctx = SdioContext{
        .ops = .{
            .card_init = Mock.initFn,
            .card_deinit = Mock.deinitFn,
            .cmd52_read = Mock.r52,
            .cmd52_write = Mock.w52,
            .cmd53_read = Mock.r53,
            .cmd53_write = Mock.w53,
            .wait_irq = Mock.waitIrq,
        },
        .hw_ctx = &mock,
    };
    var osi = abi.HostedOsiFuncs{};
    try std.testing.expectEqual(abi.ok, sdioBind(&osi));
    try std.testing.expectEqual(@as(i32, 0), osi._h_sdio_card_init.?(&sctx, true));
    try std.testing.expect(sctx.initialized);

    var wdata = [_]u8{ 0xDE, 0xAD };
    var rdata = [_]u8{ 0, 0 };
    try std.testing.expectEqual(@as(i32, 0), osi._h_sdio_write_reg.?(&sctx, esp_slave_int_clr_reg, &wdata, 2, true));
    try std.testing.expectEqual(@as(i32, 0), osi._h_sdio_read_reg.?(&sctx, esp_slave_int_clr_reg, &rdata, 2, true));
    try std.testing.expectEqualSlices(u8, &wdata, &rdata);

    var blk_tx: [512]u8 = @splat(0x5A);
    var blk_rx: [512]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, 0), osi._h_sdio_write_block.?(&sctx, espCmd53Addr(512), &blk_tx, 512, true));
    try std.testing.expect(mock.last_block_mode);
    try std.testing.expectEqual(@as(i32, 0), osi._h_sdio_read_block.?(&sctx, espCmd53Addr(512), &blk_rx, 512, true));
    try std.testing.expectEqualSlices(u8, &blk_tx, &blk_rx);
    try std.testing.expectEqual(@as(i32, 0), osi._h_sdio_wait_slave_intr.?(&sctx, 100));
    try std.testing.expectEqual(@as(u32, 1), mock.irq_waits);
    try std.testing.expectEqual(@as(i32, 0), osi._h_sdio_card_deinit.?(&sctx));
    try std.testing.expect(!sctx.initialized);
}
