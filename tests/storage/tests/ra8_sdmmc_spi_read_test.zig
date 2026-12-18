//! SPDX-License-Identifier: MIT
//! Host unit tests for ra8_sdmmc_spi read paths (single and multi-block).

const std = @import("std");
const c = @import("storage_test_compat");
const sd_util = @import("sdmmc_spi_test_util.zig").forC(c);

const k_sdspi_rd_fill_poison: u8 = 0xA5;
const k_sdspi_rd_fill_expected: u8 = 0xC5;

const k_sdmmc_spi_read_lit_7: u32 = 7;
const k_sdmmc_spi_read_lit_xff: u32 = 0xFF;
const k_sdmmc_spi_read_lit_xde: u8 = 0xDE;
const k_sdmmc_spi_read_lit_xad: u8 = 0xAD;
const k_sdmmc_spi_read_lit_5: usize = 5;
const k_sdmmc_spi_read_lit_x9: u8 = 0x09;
const k_sdmmc_spi_read_lit_xc0: u8 = 0xC0;
const k_sdmmc_spi_read_lit_9: usize = 9;
const k_sdmmc_spi_read_lit_10: usize = 10;
const k_sdmmc_spi_read_lit_x80: u8 = 0x80;

const k_test_wire_cmd18: u8 = 0x52;
const k_test_wire_cmd12: u8 = 0x4C;
const k_block_size: usize = c.k_ra8_sdmmc_spi_block_size;

fn internalHostLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn internalBuildCsdV11Gib(out: *[c.k_ra8_sdmmc_spi_csd_response_len]u8) void {
    @memset(out, 0);
    out[0] = 0x00;
    out[k_sdmmc_spi_read_lit_5] = k_sdmmc_spi_read_lit_x9;
    out[6] = 0x03;
    out[7] = @truncate(k_sdmmc_spi_read_lit_xff);
    out[8] = k_sdmmc_spi_read_lit_xc0;
    out[k_sdmmc_spi_read_lit_9] = 0x03;
    out[k_sdmmc_spi_read_lit_10] = k_sdmmc_spi_read_lit_x80;
}

fn internalQueueFullInitSdv11Gib() void {
    sd_util.mock_queue_idle(@intCast(k_sdmmc_spi_read_lit_10));
    sd_util.queue_command_response_r1(sd_util.k_test_r1_idle);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_illegal_cmd);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_idle);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    var csd: [c.k_ra8_sdmmc_spi_csd_response_len]u8 = undefined;
    internalBuildCsdV11Gib(&csd);
    sd_util.queue_csd_read(&csd);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
}

fn internalTxLogFind(byte: u8, from: u32) u32 {
    var i: u32 = from;
    while (i < sd_util.s_mock.tx_len) : (i += 1) {
        if (sd_util.s_mock.tx_log[i] == byte) return i;
    }
    return std.math.maxInt(u32);
}

fn internalQueueMultiReadLead(cmd18_r1: u8) void {
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(cmd18_r1);
}

fn internalQueueMultiReadBlock(block: *const [k_block_size]u8) void {
    sd_util.mock_queue_byte(sd_util.k_test_data_token_start);
    sd_util.mock_queue_bytes(block, @intCast(k_block_size));
    const crc = c.ra8_sdmmc_spi_crc16(block, @intCast(k_block_size));
    sd_util.mock_queue_byte(@truncate((crc >> 8) & 0xFF));
    sd_util.mock_queue_byte(@truncate(crc & 0xFF));
}

fn internalQueueMultiReadBlockBadCrc(block: *const [k_block_size]u8) void {
    sd_util.mock_queue_byte(sd_util.k_test_data_token_start);
    sd_util.mock_queue_bytes(block, @intCast(k_block_size));
    const crc = c.ra8_sdmmc_spi_crc16(block, @intCast(k_block_size));
    sd_util.mock_queue_byte(@truncate((~(crc >> 8)) & 0xFF));
    sd_util.mock_queue_byte(@truncate(crc & 0xFF));
}

fn internalQueueMultiReadStop(cmd12_r1: u8) void {
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_byte(cmd12_r1);
    sd_util.mock_queue_byte(0x00);
    sd_util.mock_queue_byte(sd_util.k_test_busy_done);
    sd_util.mock_queue_idle(1);
}

test "sdmmc spi read block rejects null" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdmmc_spi_read_block(0, null));
}

test "sdmmc spi read block rejects out of range" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));
    var buf: [k_block_size]u8 = undefined;
    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_read_block(cap, &buf));
}

test "sdmmc spi read block happy path" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));

    var expected: [k_block_size]u8 = undefined;
    for (0..k_block_size) |i| {
        expected[i] = @truncate((@as(u32, @intCast(i)) * k_sdmmc_spi_read_lit_7) & k_sdmmc_spi_read_lit_xff);
    }
    const crc16 = c.ra8_sdmmc_spi_crc16(&expected, @intCast(k_block_size));

    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.mock_queue_byte(sd_util.k_test_data_token_start);
    sd_util.mock_queue_bytes(&expected, @intCast(k_block_size));
    sd_util.mock_queue_byte(@truncate((crc16 >> 8) & 0xFF));
    sd_util.mock_queue_byte(@truncate(crc16 & 0xFF));

    var buf: [k_block_size]u8 = @splat(k_sdspi_rd_fill_poison);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_read_block(0, &buf));
    try std.testing.expectEqualSlices(u8, &expected, &buf);
}

test "sdmmc spi read block detects crc mismatch" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));

    const expected: [k_block_size]u8 = @splat(k_sdspi_rd_fill_expected);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.mock_queue_byte(sd_util.k_test_data_token_start);
    sd_util.mock_queue_bytes(&expected, @intCast(k_block_size));
    sd_util.mock_queue_byte(k_sdmmc_spi_read_lit_xde);
    sd_util.mock_queue_byte(k_sdmmc_spi_read_lit_xad);

    var buf: [k_block_size]u8 = undefined;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_sdmmc_spi_read_block(0, &buf));
}

test "sdmmc spi read block rejects uninit" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    sd_util.per_test_setup();
    var buf: [k_block_size]u8 = undefined;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_read_block(0, &buf));
}

test "sdmmc spi read block byte addressed v1" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    internalQueueFullInitSdv11Gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));

    var card_type: c.ra8_sdmmc_spi_card_type_t = c.k_ra8_sdmmc_spi_type_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_card_type(&card_type));
    try std.testing.expectEqual(c.k_ra8_sdmmc_spi_type_sdv1, card_type);

    var block: [k_block_size]u8 = undefined;
    for (0..k_block_size) |i| {
        block[i] = @truncate((@as(u32, @intCast(i)) * 3) & k_sdmmc_spi_read_lit_xff);
    }
    sd_util.queue_read_back(&block);

    var buf: [k_block_size]u8 = undefined;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_read_block(1, &buf));
    try std.testing.expectEqualSlices(u8, &block, &buf);
}

test "sdmmc spi read block error legs" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    var buf: [k_block_size]u8 = undefined;

    sd_util.init_sdhc_ok();
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(sd_util.k_test_r1_illegal_cmd);
    sd_util.mock_queue_idle(1);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_read_block(0, &buf));

    sd_util.init_sdhc_ok();
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(sd_util.k_test_r1_ready);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdmmc_spi_read_block(0, &buf));

    sd_util.init_sdhc_ok();
    sd_util.mock_arm_xfer_fail(2);
    try std.testing.expect(c.ra8_sdmmc_spi_read_block(0, &buf) != c.k_ra8_ok);

    sd_util.init_sdhc_ok();
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(sd_util.k_test_r1_ready);
    sd_util.mock_queue_byte(sd_util.k_test_data_token_start);
    sd_util.mock_arm_xfer_fail(@intCast(k_sdmmc_spi_read_lit_5));
    try std.testing.expect(c.ra8_sdmmc_spi_read_block(0, &buf) != c.k_ra8_ok);
}

test "sdmmc spi read blocks arg guards" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    var buf: [k_block_size * 2]u8 = @splat(0);

    sd_util.per_test_setup();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_read_blocks(0, &buf, 1));

    sd_util.init_sdhc_ok();
    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdmmc_spi_read_blocks(0, null, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_read_blocks(0, &buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_read_blocks(cap, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_read_blocks(cap - 1, &buf, 2));

    var block: [k_block_size]u8 = undefined;
    for (0..k_block_size) |i| {
        block[i] = @truncate((@as(u32, @intCast(i)) * @as(u32, @intCast(k_sdmmc_spi_read_lit_9))) & k_sdmmc_spi_read_lit_xff);
    }
    sd_util.queue_read_back(&block);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_read_blocks(6, &buf, 1));
    try std.testing.expectEqualSlices(u8, &block, buf[0..k_block_size]);
}

test "sdmmc spi read blocks multi happy" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.init_sdhc_ok();

    var block0: [k_block_size]u8 = undefined;
    var block1: [k_block_size]u8 = undefined;
    for (0..k_block_size) |i| {
        block0[i] = @truncate((@as(u32, @intCast(i)) * 3) & k_sdmmc_spi_read_lit_xff);
        block1[i] = @truncate((@as(u32, @intCast(i)) * @as(u32, @intCast(k_sdmmc_spi_read_lit_5))) + 1);
    }
    internalQueueMultiReadLead(sd_util.k_test_r1_ready);
    internalQueueMultiReadBlock(&block0);
    internalQueueMultiReadBlock(&block1);
    internalQueueMultiReadStop(sd_util.k_test_r1_ready);

    var buf: [k_block_size * 2]u8 = @splat(k_sdspi_rd_fill_poison);
    const tx_start = sd_util.s_mock.tx_len;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_read_blocks(3, &buf, 2));
    try std.testing.expectEqualSlices(u8, &block0, buf[0..k_block_size]);
    try std.testing.expectEqualSlices(u8, &block1, buf[k_block_size..][0..k_block_size]);

    try std.testing.expectEqual(k_test_wire_cmd18, sd_util.s_mock.tx_log[tx_start + 1]);
    try std.testing.expect(internalTxLogFind(k_test_wire_cmd12, tx_start + 2) != std.math.maxInt(u32));
}

test "sdmmc spi read blocks cmd18 rejected" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    var buf: [k_block_size * 2]u8 = @splat(0);

    sd_util.init_sdhc_ok();
    internalQueueMultiReadLead(sd_util.k_test_r1_illegal_cmd);
    const tx_start = sd_util.s_mock.tx_len;
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_read_blocks(0, &buf, 2));
    try std.testing.expectEqual(std.math.maxInt(u32), internalTxLogFind(k_test_wire_cmd12, tx_start));

    sd_util.init_sdhc_ok();
    sd_util.mock_arm_xfer_fail(2);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdmmc_spi_read_blocks(0, &buf, 2));

    sd_util.init_sdhc_ok();
    sd_util.mock_arm_xfer_fail(1);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdmmc_spi_read_blocks(0, &buf, 2));
}

test "sdmmc spi read blocks stream error still stops" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    var buf: [k_block_size * 2]u8 = @splat(0);
    const block: [k_block_size]u8 = @splat(k_sdspi_rd_fill_expected);

    sd_util.init_sdhc_ok();
    internalQueueMultiReadLead(sd_util.k_test_r1_ready);
    internalQueueMultiReadBlock(&block);
    internalQueueMultiReadBlockBadCrc(&block);
    internalQueueMultiReadStop(sd_util.k_test_r1_ready);
    const tx_start = sd_util.s_mock.tx_len;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_sdmmc_spi_read_blocks(0, &buf, 2));
    try std.testing.expect(internalTxLogFind(k_test_wire_cmd12, tx_start) != std.math.maxInt(u32));

    sd_util.init_sdhc_ok();
    internalQueueMultiReadLead(sd_util.k_test_r1_ready);
    internalQueueMultiReadBlock(&block);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdmmc_spi_read_blocks(0, &buf, 2));

    sd_util.init_sdhc_ok();
    internalQueueMultiReadLead(sd_util.k_test_r1_ready);
    internalQueueMultiReadBlock(&block);
    internalQueueMultiReadBlock(&block);
    internalQueueMultiReadStop(sd_util.k_test_r1_illegal_cmd);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_read_blocks(0, &buf, 2));
}
