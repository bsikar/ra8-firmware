//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for ra8_io_blockdev_sdspi.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const sdmmc = @import("ra8_sdmmc_spi");
const ra8_sdmmc_spi_block_size: u16 = 512;
const ra8_sdmmc_spi_csd_response_len: u16 = 16;

const sdspi_cov_fill: u8 = 0xA5;
const sdspi_pattern_stride: u32 = 5;
const sdspi_wakeup_clocks: u32 = 10;
const sdspi_csd_v2_byte0: u8 = 0x40;
const shift_byte3: u5 = 24;
const sdspi_csd_off_c_size_hi: usize = 7;
const sdspi_csd_off_c_size_lo: usize = 9;
const byte_mask: u32 = 0xFF;

const cov_mock_buf_bytes: usize = 4096;
const cov_mock_idle_byte: u8 = 0xFF;

const cov_r1_idle: u8 = 0x01;
const cov_r1_ready: u8 = 0x00;
const cov_data_token_start: u8 = 0xFE;
const cov_data_resp_accept: u8 = 0x05;
const cov_busy_done: u8 = 0xFF;

const cov_cmd8_echo: u32 = 0x000001AA;
const cov_ocr_ccs_ready: u32 = 0xC0FF8000;
const cov_cmd_frame_len: u32 = 6;

const CovMockSpi = struct {
    rx_queue: [cov_mock_buf_bytes]u8 = @splat(0),
    rx_len: u32 = 0,
    rx_pos: u32 = 0,
    clock_hz: u32 = 0,
    cs_asserted: bool = false,
};

var mock: CovMockSpi = .{};

fn mockReset() void {
    mock = .{};
}

fn mockQueueByte(b: u8) void {
    if (mock.rx_len < cov_mock_buf_bytes) {
        mock.rx_queue[mock.rx_len] = b;
        mock.rx_len += 1;
    }
}

fn mockQueueBytes(data: []const u8) void {
    for (data) |b| {
        mockQueueByte(b);
    }
}

fn mockQueueIdle(count: u32) void {
    for (0..count) |_| {
        mockQueueByte(cov_mock_idle_byte);
    }
}

fn mockSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) fw_core.err.Err {
    _ = ctx;
    mock.clock_hz = hz;
    return fw_core.err.ok;
}

fn mockCs(ctx: ?*anyopaque, asserted: bool) callconv(.c) fw_core.err.Err {
    _ = ctx;
    mock.cs_asserted = asserted;
    return fw_core.err.ok;
}

fn mockXfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) fw_core.err.Err {
    _ = ctx;
    _ = tx;
    for (0..len) |i| {
        var in: u8 = cov_mock_idle_byte;
        if (mock.rx_pos < mock.rx_len) {
            in = mock.rx_queue[mock.rx_pos];
            mock.rx_pos += 1;
        }
        if (rx != null) {
            rx.?[i] = in;
        }
    }
    return fw_core.err.ok;
}

const mock_transport: sdmmc.Transport = .{
    .set_clock = mockSetClock,
    .cs = mockCs,
    .xfer = mockXfer,
    .ctx = null,
};

fn queueCommandResponseR1(r1: u8) void {
    mockQueueIdle(1);
    mockQueueIdle(cov_cmd_frame_len);
    mockQueueByte(r1);
    mockQueueIdle(1);
}

fn queueCommandResponseR3OrR7(r1: u8, tail_word: u32) void {
    mockQueueIdle(1);
    mockQueueIdle(cov_cmd_frame_len);
    mockQueueByte(r1);
    mockQueueByte(@intCast((tail_word >> shift_byte3) & byte_mask));
    mockQueueByte(@intCast((tail_word >> 16) & byte_mask));
    mockQueueByte(@intCast((tail_word >> 8) & byte_mask));
    mockQueueByte(@intCast(tail_word & byte_mask));
    mockQueueIdle(1);
}

fn buildCsdV232Gib(out: []u8) void {
    @memset(out, 0);
    out[0] = sdspi_csd_v2_byte0;
    out[sdspi_csd_off_c_size_hi] = 0x00;
    out[8] = byte_mask;
    out[sdspi_csd_off_c_size_lo] = byte_mask;
}

fn queueCsdRead(csd: []const u8) void {
    mockQueueIdle(1);
    mockQueueIdle(cov_cmd_frame_len);
    mockQueueByte(cov_r1_ready);
    mockQueueByte(cov_data_token_start);
    mockQueueBytes(csd);
    mockQueueByte(0);
    mockQueueByte(0);
    mockQueueIdle(1);
}

fn queueFullInitSdhc32Gib() void {
    mockQueueIdle(sdspi_wakeup_clocks);
    queueCommandResponseR1(cov_r1_idle);
    queueCommandResponseR3OrR7(cov_r1_idle, cov_cmd8_echo);
    queueCommandResponseR1(cov_r1_idle);
    queueCommandResponseR1(cov_r1_ready);
    queueCommandResponseR3OrR7(cov_r1_ready, cov_ocr_ccs_ready);
    var csd: [ra8_sdmmc_spi_csd_response_len]u8 = @splat(0);
    buildCsdV232Gib(&csd);
    queueCsdRead(&csd);
    queueCommandResponseR1(cov_r1_ready);
}

fn queueWriteBlockTail(data_response: u8, busy_bytes: u32) void {
    mockQueueIdle(1);
    mockQueueIdle(ra8_sdmmc_spi_block_size);
    mockQueueIdle(2);
    mockQueueByte(data_response);
    for (0..busy_bytes) |_| {
        mockQueueByte(0x00);
    }
    mockQueueByte(cov_mock_idle_byte);
}

fn queueEraseBlocksOk() void {
    queueCommandResponseR1(cov_r1_ready);
    queueCommandResponseR1(cov_r1_ready);
    mockQueueIdle(1);
    mockQueueIdle(cov_cmd_frame_len);
    mockQueueByte(cov_r1_ready);
    mockQueueByte(cov_busy_done);
    mockQueueIdle(1);
}

fn queueReadBack(block: []const u8) void {
    mockQueueIdle(1);
    mockQueueIdle(cov_cmd_frame_len);
    mockQueueByte(cov_r1_ready);
    mockQueueByte(cov_data_token_start);
    mockQueueBytes(block);
    const crc = sdmmc.crc16(block.ptr, @intCast(block.len));
    mockQueueByte(@intCast((crc >> 8) & byte_mask));
    mockQueueByte(@intCast(crc & byte_mask));
    mockQueueIdle(1);
}

fn queueMultiRead(blocks: []const []const u8) void {
    mockQueueIdle(1);
    mockQueueIdle(cov_cmd_frame_len);
    mockQueueByte(cov_r1_ready);
    for (blocks) |block| {
        mockQueueByte(cov_data_token_start);
        mockQueueBytes(block);
        const crc = sdmmc.crc16(block.ptr, @intCast(block.len));
        mockQueueByte(@intCast((crc >> 8) & byte_mask));
        mockQueueByte(@intCast(crc & byte_mask));
    }
    mockQueueIdle(cov_cmd_frame_len);
    mockQueueIdle(1);
    mockQueueByte(cov_r1_ready);
    mockQueueByte(cov_busy_done);
    mockQueueIdle(1);
}

fn perTestSetup() void {
    mockReset();
    _ = sdmmc.deinit();
}

fn fixtureCardUp(bd: *ra8_io.blockdev.Device) !void {
    perTestSetup();
    queueFullInitSdhc32Gib();
    try std.testing.expectEqual(fw_core.err.ok, sdmmc.init(&mock_transport));
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdspi.ra8_io_blockdev_sdspi_init(bd));
}

test "sdspi_init NULL guard + bind" {
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_sdspi.ra8_io_blockdev_sdspi_init(null));

    var bd: ra8_io.blockdev.Device = .{};
    try fixtureCardUp(&bd);
    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
}

test "sdspi_read CMD18 forward + driver error" {
    var bd: ra8_io.blockdev.Device = .{};
    try fixtureCardUp(&bd);

    var block0: [ra8_sdmmc_spi_block_size]u8 = @splat(0);
    var block1: [ra8_sdmmc_spi_block_size]u8 = @splat(0);
    for (0..ra8_sdmmc_spi_block_size) |i| {
        block0[i] = @intCast((@as(u32, @intCast(i)) * 3) & byte_mask);
        block1[i] = @truncate((@as(u32, @intCast(i)) * sdspi_pattern_stride) + 1);
    }
    const blocks = [_][]const u8{ &block0, &block1 };
    queueMultiRead(&blocks);

    var buf: [2 * ra8_sdmmc_spi_block_size]u8 = @splat(sdspi_cov_fill);
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 2, &buf));
    try std.testing.expectEqualSlices(u8, &block0, buf[0..ra8_sdmmc_spi_block_size]);
    try std.testing.expectEqualSlices(u8, &block1, buf[ra8_sdmmc_spi_block_size..]);

    try std.testing.expectEqual(fw_core.err.ok, sdmmc.deinit());
    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &buf));
}

test "sdspi_write forwards single block" {
    var bd: ra8_io.blockdev.Device = .{};
    try fixtureCardUp(&bd);

    queueCommandResponseR1(cov_r1_ready);
    queueWriteBlockTail(cov_data_resp_accept, 1);

    var buf: [ra8_sdmmc_spi_block_size]u8 = @splat(0);
    for (0..buf.len) |i| {
        buf[i] = @intCast(i & byte_mask);
    }
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 1, 1, &buf));
}

test "sdspi_erase forwards probe-and-verify" {
    var bd: ra8_io.blockdev.Device = .{};
    try fixtureCardUp(&bd);

    const zeros: [ra8_sdmmc_spi_block_size]u8 = @splat(0);
    queueEraseBlocksOk();
    queueReadBack(&zeros);
    queueEraseBlocksOk();
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_erase(&bd, 0, 64));
}

test "sdspi_get_caps snapshot + driver error" {
    var bd: ra8_io.blockdev.Device = .{};
    try fixtureCardUp(&bd);

    var cap: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, sdmmc.getCapacity(&cap));
    try std.testing.expect(cap > 0);

    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(cap, caps.block_count);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u32, ra8_io.blockdev_sdhi.block_bytes), caps.program_size_bytes);
    try std.testing.expectEqual(@as(u16, ra8_io.blockdev_sdhi.block_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, ra8_io.blockdev_sdhi.erase_value_zero), caps.erase_value);
    try std.testing.expect(!caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);

    try std.testing.expectEqual(fw_core.err.ok, sdmmc.deinit());
    var caps2: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps2));
}
