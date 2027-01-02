//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Optional DMAC0/DMAC1 & DTC0/DTC1 peripheral transfer wiring for high-bandwidth
//! peripherals (`RA8FW-2471`): SDHI (`SD_DMAEN`), OSPI/xSPI, ADC16H, PDM-IF,
//! I2C, I3C, CANFD, and DAC12.

const std = @import("std");
const dma = @import("dma.zig");

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;

pub const Peripheral = enum(u8) {
    sdhi0_rx,
    sdhi0_tx,
    sdhi1_rx,
    sdhi1_tx,
    ospi0_rx,
    ospi0_tx,
    adc16h_scan,
    pdm0_rx,
    i2c0_tx,
    i2c0_rx,
    i3c0_tx,
    i3c0_rx,
    canfd0_rx,
    dac_b0_tx,
};

pub const TransferSize = enum(u8) {
    byte = 0,
    halfword = 1,
    word = 2,
};

pub const Direction = enum(u8) {
    periph_to_mem = 0,
    mem_to_periph = 1,
};

pub const Endpoint = struct {
    fifo_addr: usize,
    elc_event: u16,
    size: TransferSize,
    dir: Direction,
    /// Optional peripheral DMA-enable register + mask (e.g., SDHI `SD_DMAEN` @ +0x0D8).
    dma_en_addr: usize = 0,
    dma_en_mask: u32 = 0,
};

/// Canonical hardware register & ELC event binding per peripheral (`RA8FW-2471`).
pub fn endpointFor(p: Peripheral) Endpoint {
    return switch (p) {
        .sdhi0_rx => .{ .fifo_addr = 0x4025_2030, .elc_event = 0x093, .size = .word, .dir = .periph_to_mem, .dma_en_addr = 0x4025_20D8, .dma_en_mask = 0x02 },
        .sdhi0_tx => .{ .fifo_addr = 0x4025_2030, .elc_event = 0x093, .size = .word, .dir = .mem_to_periph, .dma_en_addr = 0x4025_20D8, .dma_en_mask = 0x02 },
        .sdhi1_rx => .{ .fifo_addr = 0x4025_2430, .elc_event = 0x097, .size = .word, .dir = .periph_to_mem, .dma_en_addr = 0x4025_24D8, .dma_en_mask = 0x02 },
        .sdhi1_tx => .{ .fifo_addr = 0x4025_2430, .elc_event = 0x097, .size = .word, .dir = .mem_to_periph, .dma_en_addr = 0x4025_24D8, .dma_en_mask = 0x02 },
        .ospi0_rx => .{ .fifo_addr = 0x4026_8054, .elc_event = 0x0D0, .size = .word, .dir = .periph_to_mem },
        .ospi0_tx => .{ .fifo_addr = 0x4026_8054, .elc_event = 0x0D0, .size = .word, .dir = .mem_to_periph },
        .adc16h_scan => .{ .fifo_addr = 0x4033_8300, .elc_event = 0x160, .size = .halfword, .dir = .periph_to_mem },
        .pdm0_rx => .{ .fifo_addr = 0x4025_61E8, .elc_event = 0x0BF, .size = .word, .dir = .periph_to_mem },
        .i2c0_tx => .{ .fifo_addr = 0x4025_E01C, .elc_event = 0x0A1, .size = .byte, .dir = .mem_to_periph },
        .i2c0_rx => .{ .fifo_addr = 0x4025_E01D, .elc_event = 0x0A0, .size = .byte, .dir = .periph_to_mem },
        .i3c0_tx => .{ .fifo_addr = 0x4025_F014, .elc_event = 0x0AB, .size = .word, .dir = .mem_to_periph },
        .i3c0_rx => .{ .fifo_addr = 0x4025_F014, .elc_event = 0x0AA, .size = .word, .dir = .periph_to_mem },
        .canfd0_rx => .{ .fifo_addr = 0x4038_00E0, .elc_event = 0x076, .size = .word, .dir = .periph_to_mem },
        .dac_b0_tx => .{ .fifo_addr = 0x4033_4000, .elc_event = 0x170, .size = .halfword, .dir = .mem_to_periph },
    };
}

pub const TransferPlan = struct {
    dmac_channel: u8, // 0..7 = CPU0 DMAC0, 8..15 = CPU1 DMAC1
    src_addr: usize,
    dst_addr: usize,
    src_increment: bool,
    dst_increment: bool,
    size: TransferSize,
    count: u16,
    elc_event: u16,
    dma_en_addr: usize,
    dma_en_mask: u32,
};

/// Build a validated DMAC0/DMAC1 transfer plan for a peripheral endpoint.
pub fn buildPlan(periph: Peripheral, dmac_channel: u8, mem_addr: usize, count: u16) error{InvalidArg}!TransferPlan {
    if (dmac_channel >= 16 or mem_addr == 0 or count == 0) return error.InvalidArg;
    const ep = endpointFor(periph);
    const align_mask: usize = switch (ep.size) {
        .byte => 0,
        .halfword => 1,
        .word => 3,
    };
    if ((mem_addr & align_mask) != 0) return error.InvalidArg;
    return switch (ep.dir) {
        .periph_to_mem => .{
            .dmac_channel = dmac_channel,
            .src_addr = ep.fifo_addr,
            .dst_addr = mem_addr,
            .src_increment = false,
            .dst_increment = true,
            .size = ep.size,
            .count = count,
            .elc_event = ep.elc_event,
            .dma_en_addr = ep.dma_en_addr,
            .dma_en_mask = ep.dma_en_mask,
        },
        .mem_to_periph => .{
            .dmac_channel = dmac_channel,
            .src_addr = mem_addr,
            .dst_addr = ep.fifo_addr,
            .src_increment = true,
            .dst_increment = false,
            .size = ep.size,
            .count = count,
            .elc_event = ep.elc_event,
            .dma_en_addr = ep.dma_en_addr,
            .dma_en_mask = ep.dma_en_mask,
        },
    };
}

/// Convert a validated `TransferPlan` into a `dma.Config` for DMAC0/DMAC1.
pub fn toDmacConfig(plan: TransferPlan) dma.Config {
    return .{
        .src = @truncate(plan.src_addr),
        .dst = @truncate(plan.dst_addr),
        .count = plan.count,
        .width = @backingInt(plan.size),
        .src_inc = plan.src_increment,
        .dst_inc = plan.dst_increment,
        .enable_dtie = true,
    };
}

/// Arm peripheral DMA enable bit (if required, e.g., SDHI `SD_DMAEN`) and submit plan to DMAC0/1.
pub fn startTransfer(hw: anytype, plan: TransferPlan) u16 {
    if (plan.dma_en_addr != 0 and plan.dma_en_mask != 0) {
        hw.writePeriph32(plan.dma_en_addr, plan.dma_en_mask);
    }
    return hw.configureAndStartDmac(plan);
}

test "RA8FW-2471: peripheral DMA wiring covers SDHI, OSPI, ADC16H, PDM, and CPU1 DMAC1 channels 8..15" {
    const MockHw = struct {
        periph_addr: usize = 0,
        periph_val: u32 = 0,
        last_plan: ?TransferPlan = null,
        pub fn writePeriph32(self: *@This(), addr: usize, val: u32) void {
            self.periph_addr = addr;
            self.periph_val = val;
        }
        pub fn configureAndStartDmac(self: *@This(), plan: TransferPlan) u16 {
            self.last_plan = plan;
            return ok;
        }
    };

    var hw = MockHw{};
    try std.testing.expectError(error.InvalidArg, buildPlan(.sdhi0_rx, 16, 0x2200_0000, 128));
    try std.testing.expectError(error.InvalidArg, buildPlan(.sdhi0_rx, 0, 0x2200_0002, 128));

    // SDHI0 RX on CPU0 DMAC0 ch 2 enables SD_DMAEN @ 0x4025_20D8
    const sd_plan = try buildPlan(.sdhi0_rx, 2, 0x2200_1000, 128);
    try std.testing.expectEqual(ok, startTransfer(&hw, sd_plan));
    try std.testing.expectEqual(@as(usize, 0x4025_20D8), hw.periph_addr);
    try std.testing.expectEqual(@as(u32, 0x02), hw.periph_val);
    try std.testing.expect(!sd_plan.src_increment and sd_plan.dst_increment);

    // PDM0 RX on CPU1 DMAC1 ch 10
    const pdm_plan = try buildPlan(.pdm0_rx, 10, 0x2210_0000, 64);
    try std.testing.expectEqual(@as(u8, 10), pdm_plan.dmac_channel);
    try std.testing.expectEqual(ok, startTransfer(&hw, pdm_plan));

    // OSPI0 TX & ADC16H scan
    const ospi_plan = try buildPlan(.ospi0_tx, 12, 0x2200_2000, 256);
    try std.testing.expect(ospi_plan.src_increment and !ospi_plan.dst_increment);
    const adc_plan = try buildPlan(.adc16h_scan, 15, 0x2200_3000, 16);
    try std.testing.expectEqual(TransferSize.halfword, adc_plan.size);
}

test "periph_dma toDmacConfig maps DMAC0 and DMAC1 plans cleanly" {
    const sd_plan = try buildPlan(.sdhi0_rx, 2, 0x2200_1000, 128);
    const sd_cfg = toDmacConfig(sd_plan);
    try std.testing.expectEqual(@as(u32, 0x4025_2030), sd_cfg.src);
    try std.testing.expectEqual(@as(u32, 0x2200_1000), sd_cfg.dst);
    try std.testing.expectEqual(@as(u16, 128), sd_cfg.count);
    try std.testing.expectEqual(@as(u8, 2), sd_cfg.width);
    try std.testing.expect(!sd_cfg.src_inc and sd_cfg.dst_inc and sd_cfg.enable_dtie);

    const pdm_plan = try buildPlan(.pdm0_rx, 10, 0x2210_0000, 64);
    const pdm_cfg = toDmacConfig(pdm_plan);
    try std.testing.expectEqual(@as(u32, 0x4025_61E8), pdm_cfg.src);
    try std.testing.expectEqual(@as(u32, 0x2210_0000), pdm_cfg.dst);
    try std.testing.expectEqual(@as(u16, 64), pdm_cfg.count);
}
