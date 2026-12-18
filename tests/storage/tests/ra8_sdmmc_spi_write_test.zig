//! SPDX-License-Identifier: MIT
//! Host unit tests for ra8_sdmmc_spi write and erase paths.

const std = @import("std");
const c = @import("storage_test_compat");
const sd_util = @import("sdmmc_spi_test_util.zig").forC(c);

const k_sdspi_wr_idle_byte: u8 = 0xFF;

const k_sdmmc_spi_write_lit_xff: u32 = 0xFF;
const k_sdmmc_spi_write_lit_xd: u8 = 0x0D;
const k_sdmmc_spi_write_lit_5: u32 = 5;
const k_sdmmc_spi_write_lit_11: u32 = 11;

const k_block_size: usize = c.k_ra8_sdmmc_spi_block_size;

fn internalHostLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn internalQueueEraseBlocksOk() void {
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(sd_util.k_test_r1_ready);
    sd_util.mock_queue_byte(sd_util.k_test_busy_done);
    sd_util.mock_queue_idle(1);
}

fn internalQueueMultiWriteLead(cmd25_r1: u8) void {
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(sd_util.k_test_r1_ready);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(sd_util.k_test_r1_ready);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(cmd25_r1);
}

fn internalQueueMultiDataBlock(data_response: u8) void {
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(c.k_ra8_sdmmc_spi_block_size);
    sd_util.mock_queue_idle(2);
    sd_util.mock_queue_byte(data_response);
    sd_util.mock_queue_byte(sd_util.k_mock_xfer_byte_idle);
}

fn internalQueueMultiStop() void {
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_byte(sd_util.k_mock_xfer_byte_idle);
    sd_util.mock_queue_idle(1);
}

fn internalQueueCmd38R1Error(r1: u8) void {
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(r1);
    sd_util.mock_queue_idle(1);
}

test "sdmmc spi write block happy path" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));

    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_write_block_tail(sd_util.k_test_data_response_accept, 1);

    var buf: [k_block_size]u8 = undefined;
    for (0..k_block_size) |i| {
        buf[i] = @truncate(@as(u32, @intCast(i)) & k_sdmmc_spi_write_lit_xff);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_write_block(1, &buf));
}

test "sdmmc spi write block detects write error" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));

    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_write_block_tail(k_sdmmc_spi_write_lit_xd, 0);

    const buf: [k_block_size]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_write_block(2, &buf));
}

test "sdmmc spi erase blocks verifies zero" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_erase_blocks(0, 64));

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));
    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_erase_blocks(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_erase_blocks(cap, 1));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_erase_blocks(cap - 1, 2));

    internalQueueEraseBlocksOk();
    const zeros: [k_block_size]u8 = @splat(0);
    sd_util.queue_read_back(&zeros);
    internalQueueEraseBlocksOk();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_erase_blocks(0, 64));

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));
    internalQueueEraseBlocksOk();
    const ones: [k_block_size]u8 = @splat(k_sdspi_wr_idle_byte);
    sd_util.queue_read_back(&ones);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_sdmmc_spi_erase_blocks(0, 64));
}

test "sdmmc spi write block rejects uninit and oor" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    const buf: [k_block_size]u8 = @splat(0);

    sd_util.per_test_setup();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_write_block(0, &buf));

    sd_util.init_sdhc_ok();
    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_write_block(cap, &buf));
}

test "sdmmc spi write block command errors" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    const buf: [k_block_size]u8 = @splat(0);

    sd_util.init_sdhc_ok();
    sd_util.queue_command_response_r1(sd_util.k_test_r1_illegal_cmd);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_write_block(1, &buf));

    sd_util.init_sdhc_ok();
    sd_util.mock_arm_xfer_fail(2);
    try std.testing.expect(c.ra8_sdmmc_spi_write_block(1, &buf) != c.k_ra8_ok);
}

test "sdmmc spi write block per byte fallback" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport_no_bulk));

    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_write_block_tail(sd_util.k_test_data_response_accept, 1);

    var buf: [k_block_size]u8 = undefined;
    for (0..k_block_size) |i| {
        buf[i] = @truncate((@as(u32, @intCast(i)) * k_sdmmc_spi_write_lit_5) & k_sdmmc_spi_write_lit_xff);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_write_block(1, &buf));
}

test "sdmmc spi write blocks arg guards" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    const buf: [k_block_size * 2]u8 = @splat(0);

    sd_util.init_sdhc_ok();
    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_write_blocks(0, &buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_write_blocks(cap, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdmmc_spi_write_blocks(cap - 1, &buf, 2));

    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_write_block_tail(sd_util.k_test_data_response_accept, 1);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_write_blocks(5, &buf, 1));
}

test "sdmmc spi write blocks multi happy" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.init_sdhc_ok();

    internalQueueMultiWriteLead(sd_util.k_test_r1_ready);
    internalQueueMultiDataBlock(sd_util.k_test_data_response_accept);
    internalQueueMultiDataBlock(sd_util.k_test_data_response_accept);
    internalQueueMultiStop();

    var buf: [k_block_size * 2]u8 = undefined;
    for (0..(k_block_size * 2)) |i| {
        buf[i] = @truncate((@as(u32, @intCast(i)) * k_sdmmc_spi_write_lit_11) & k_sdmmc_spi_write_lit_xff);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_write_blocks(2, &buf, 2));
}

test "sdmmc spi write blocks cmd25 rejected" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    const buf: [k_block_size * 2]u8 = @splat(0);

    sd_util.init_sdhc_ok();
    internalQueueMultiWriteLead(sd_util.k_test_r1_illegal_cmd);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_write_blocks(2, &buf, 2));

    sd_util.init_sdhc_ok();
    sd_util.mock_arm_xfer_fail(2);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdmmc_spi_write_blocks(2, &buf, 2));
}

test "sdmmc spi erase blocks error legs" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.init_sdhc_ok();
    sd_util.queue_command_response_r1(sd_util.k_test_r1_illegal_cmd);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_erase_blocks(0, 4));

    sd_util.init_sdhc_ok();
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_illegal_cmd);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_erase_blocks(0, 4));

    sd_util.init_sdhc_ok();
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    internalQueueCmd38R1Error(sd_util.k_test_r1_illegal_cmd);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_erase_blocks(0, 4));

    sd_util.init_sdhc_ok();
    internalQueueEraseBlocksOk();
    sd_util.mock_queue_idle(1);
    sd_util.mock_queue_idle(sd_util.k_test_cmd_frame_bytes);
    sd_util.mock_queue_byte(sd_util.k_test_r1_illegal_cmd);
    sd_util.mock_queue_idle(1);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_erase_blocks(0, 4));

    sd_util.init_sdhc_ok();
    internalQueueEraseBlocksOk();
    const zeros: [k_block_size]u8 = @splat(0);
    sd_util.queue_read_back(&zeros);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_illegal_cmd);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_sdmmc_spi_erase_blocks(0, 4));
}
