//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for ra8_io_blockdev_sdspi.c.

const std = @import("std");
const c = @import("storage_test_compat");

const k_sdspi_cov_fill: u8 = 0xA5;
const k_sdspi_pattern_stride: u32 = 5;
const k_sdspi_wakeup_clocks: u32 = 10;
const k_sdspi_csd_v2_byte0: u8 = 0x40;
const k_shift_byte3: u5 = 24;
const k_sdspi_csd_off_c_size_hi: usize = 7;
const k_sdspi_csd_off_c_size_lo: usize = 9;
const k_byte_mask: u32 = 0xFF;

const k_cov_mock_buf_bytes: usize = 4096;
const k_cov_mock_idle_byte: u8 = 0xFF;

const k_cov_r1_idle: u8 = 0x01;
const k_cov_r1_ready: u8 = 0x00;
const k_cov_data_token_start: u8 = 0xFE;
const k_cov_data_resp_accept: u8 = 0x05;
const k_cov_busy_done: u8 = 0xFF;

const k_cov_cmd8_echo: u32 = 0x000001AA;
const k_cov_ocr_ccs_ready: u32 = 0xC0FF8000;
const k_cov_cmd_frame_len: u32 = 6;

const CovMockSpi = struct {
    rx_queue: [k_cov_mock_buf_bytes]u8 = @splat(0),
    rx_len: u32 = 0,
    rx_pos: u32 = 0,
    clock_hz: u32 = 0,
    cs_asserted: bool = false,
};

var s_mock: CovMockSpi = .{};

fn mockReset() void {
    s_mock = .{};
}

fn mockQueueByte(b: u8) void {
    if (s_mock.rx_len < k_cov_mock_buf_bytes) {
        s_mock.rx_queue[s_mock.rx_len] = b;
        s_mock.rx_len += 1;
    }
}

fn mockQueueBytes(data: []const u8) void {
    for (data) |b| {
        mockQueueByte(b);
    }
}

fn mockQueueIdle(count: u32) void {
    for (0..count) |_| {
        mockQueueByte(k_cov_mock_idle_byte);
    }
}

fn mockSetClock(ctx: ?*anyopaque, hz: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_mock.clock_hz = hz;
    return c.k_ra8_ok;
}

fn mockCs(ctx: ?*anyopaque, asserted: bool) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_mock.cs_asserted = asserted;
    return c.k_ra8_ok;
}

fn mockXfer(ctx: ?*anyopaque, tx: [*c]const u8, rx: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = tx;
    for (0..len) |i| {
        var in: u8 = k_cov_mock_idle_byte;
        if (s_mock.rx_pos < s_mock.rx_len) {
            in = s_mock.rx_queue[s_mock.rx_pos];
            s_mock.rx_pos += 1;
        }
        if (rx != null) {
            rx[i] = in;
        }
    }
    return c.k_ra8_ok;
}

const s_mock_transport: c.ra8_sdmmc_spi_transport_t = .{
    .set_clock = mockSetClock,
    .cs = mockCs,
    .xfer = mockXfer,
    .ctx = null,
};

fn queueCommandResponseR1(r1: u8) void {
    mockQueueIdle(1);
    mockQueueIdle(k_cov_cmd_frame_len);
    mockQueueByte(r1);
    mockQueueIdle(1);
}

fn queueCommandResponseR3OrR7(r1: u8, tail_word: u32) void {
    mockQueueIdle(1);
    mockQueueIdle(k_cov_cmd_frame_len);
    mockQueueByte(r1);
    mockQueueByte(@intCast((tail_word >> k_shift_byte3) & k_byte_mask));
    mockQueueByte(@intCast((tail_word >> 16) & k_byte_mask));
    mockQueueByte(@intCast((tail_word >> 8) & k_byte_mask));
    mockQueueByte(@intCast(tail_word & k_byte_mask));
    mockQueueIdle(1);
}

fn buildCsdV232Gib(out: []u8) void {
    @memset(out, 0);
    out[0] = k_sdspi_csd_v2_byte0;
    out[k_sdspi_csd_off_c_size_hi] = 0x00;
    out[8] = k_byte_mask;
    out[k_sdspi_csd_off_c_size_lo] = k_byte_mask;
}

fn queueCsdRead(csd: []const u8) void {
    mockQueueIdle(1);
    mockQueueIdle(k_cov_cmd_frame_len);
    mockQueueByte(k_cov_r1_ready);
    mockQueueByte(k_cov_data_token_start);
    mockQueueBytes(csd);
    mockQueueByte(0);
    mockQueueByte(0);
    mockQueueIdle(1);
}

fn queueFullInitSdhc32Gib() void {
    mockQueueIdle(k_sdspi_wakeup_clocks);
    queueCommandResponseR1(k_cov_r1_idle);
    queueCommandResponseR3OrR7(k_cov_r1_idle, k_cov_cmd8_echo);
    queueCommandResponseR1(k_cov_r1_idle);
    queueCommandResponseR1(k_cov_r1_ready);
    queueCommandResponseR3OrR7(k_cov_r1_ready, k_cov_ocr_ccs_ready);
    var csd: [c.k_ra8_sdmmc_spi_csd_response_len]u8 = @splat(0);
    buildCsdV232Gib(&csd);
    queueCsdRead(&csd);
    queueCommandResponseR1(k_cov_r1_ready);
}

fn queueWriteBlockTail(data_response: u8, busy_bytes: u32) void {
    mockQueueIdle(1);
    mockQueueIdle(c.k_ra8_sdmmc_spi_block_size);
    mockQueueIdle(2);
    mockQueueByte(data_response);
    for (0..busy_bytes) |_| {
        mockQueueByte(0x00);
    }
    mockQueueByte(k_cov_mock_idle_byte);
}

fn queueEraseBlocksOk() void {
    queueCommandResponseR1(k_cov_r1_ready);
    queueCommandResponseR1(k_cov_r1_ready);
    mockQueueIdle(1);
    mockQueueIdle(k_cov_cmd_frame_len);
    mockQueueByte(k_cov_r1_ready);
    mockQueueByte(k_cov_busy_done);
    mockQueueIdle(1);
}

fn queueReadBack(block: []const u8) void {
    mockQueueIdle(1);
    mockQueueIdle(k_cov_cmd_frame_len);
    mockQueueByte(k_cov_r1_ready);
    mockQueueByte(k_cov_data_token_start);
    mockQueueBytes(block);
    const crc = c.ra8_sdmmc_spi_crc16(block.ptr, @intCast(block.len));
    mockQueueByte(@intCast((crc >> 8) & k_byte_mask));
    mockQueueByte(@intCast(crc & k_byte_mask));
    mockQueueIdle(1);
}

fn queueMultiRead(blocks: []const []const u8) void {
    mockQueueIdle(1);
    mockQueueIdle(k_cov_cmd_frame_len);
    mockQueueByte(k_cov_r1_ready);
    for (blocks) |block| {
        mockQueueByte(k_cov_data_token_start);
        mockQueueBytes(block);
        const crc = c.ra8_sdmmc_spi_crc16(block.ptr, @intCast(block.len));
        mockQueueByte(@intCast((crc >> 8) & k_byte_mask));
        mockQueueByte(@intCast(crc & k_byte_mask));
    }
    mockQueueIdle(k_cov_cmd_frame_len);
    mockQueueIdle(1);
    mockQueueByte(k_cov_r1_ready);
    mockQueueByte(k_cov_busy_done);
    mockQueueIdle(1);
}

fn perTestSetup() void {
    mockReset();
    _ = c.ra8_sdmmc_spi_deinit();
}

fn fixtureCardUp(bd: *c.ra8_io_blockdev_t) !void {
    perTestSetup();
    queueFullInitSdhc32Gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&s_mock_transport));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdspi_init(bd));
}

test "sdspi_init NULL guard + bind" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_sdspi_init(null));

    var bd: c.ra8_io_blockdev_t = .{};
    try fixtureCardUp(&bd);
    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
}

test "sdspi_read CMD18 forward + driver error" {
    var bd: c.ra8_io_blockdev_t = .{};
    try fixtureCardUp(&bd);

    var block0: [c.k_ra8_sdmmc_spi_block_size]u8 = @splat(0);
    var block1: [c.k_ra8_sdmmc_spi_block_size]u8 = @splat(0);
    for (0..c.k_ra8_sdmmc_spi_block_size) |i| {
        block0[i] = @intCast((@as(u32, @intCast(i)) * 3) & k_byte_mask);
        block1[i] = @truncate((@as(u32, @intCast(i)) * k_sdspi_pattern_stride) + 1);
    }
    const blocks = [_][]const u8{ &block0, &block1 };
    queueMultiRead(&blocks);

    var buf: [2 * c.k_ra8_sdmmc_spi_block_size]u8 = @splat(k_sdspi_cov_fill);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_read(&bd, 0, 2, &buf));
    try std.testing.expectEqualSlices(u8, &block0, buf[0..c.k_ra8_sdmmc_spi_block_size]);
    try std.testing.expectEqualSlices(u8, &block1, buf[c.k_ra8_sdmmc_spi_block_size..]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_deinit());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_read(&bd, 0, 1, &buf));
}

test "sdspi_write forwards single block" {
    var bd: c.ra8_io_blockdev_t = .{};
    try fixtureCardUp(&bd);

    queueCommandResponseR1(k_cov_r1_ready);
    queueWriteBlockTail(k_cov_data_resp_accept, 1);

    var buf: [c.k_ra8_sdmmc_spi_block_size]u8 = @splat(0);
    for (0..buf.len) |i| {
        buf[i] = @intCast(i & k_byte_mask);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_write(&bd, 1, 1, &buf));
}

test "sdspi_erase forwards probe-and-verify" {
    var bd: c.ra8_io_blockdev_t = .{};
    try fixtureCardUp(&bd);

    const zeros: [c.k_ra8_sdmmc_spi_block_size]u8 = @splat(0);
    queueEraseBlocksOk();
    queueReadBack(&zeros);
    queueEraseBlocksOk();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_erase(&bd, 0, 64));
}

test "sdspi_get_caps snapshot + driver error" {
    var bd: c.ra8_io_blockdev_t = .{};
    try fixtureCardUp(&bd);

    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));
    try std.testing.expect(cap > 0);

    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(cap, caps.block_count);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u32, c.k_ra8_io_block_size_bytes), caps.program_size_bytes);
    try std.testing.expectEqual(@as(u16, c.k_ra8_io_block_size_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, c.k_ra8_io_erase_value_zero), caps.erase_value);
    try std.testing.expect(!caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_deinit());
    var caps2: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_get_caps(&bd, &caps2));
}
