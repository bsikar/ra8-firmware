//! SPDX-License-Identifier: MIT
//! Host unit tests for ra8_sdmmc_spi CRC, init, FS backend, and SCI transport factory.

const std = @import("std");
const c = @import("storage_test_compat");
const fw_core = @import("fw_core");
const sd_util = @import("sdmmc_spi_test_util.zig").forC(c);

const k_sd_core_block_bytes: usize = 512;
const k_sd_test_ten: u32 = 10;
const k_sd_csd_idx_bl_len: usize = 5;
const k_sd_csd_bl_len_512: u8 = 0x09;
const k_sd_csd_idx_csize_mid: usize = 7;
const k_sd_test_ff: u32 = 0xFF;
const k_sd_csd_csize_low: u8 = 0xC0;
const k_sd_csd_idx_csize_mult_hi: usize = 9;
const k_sd_csd_csize_mult_low: u8 = 0x80;
const k_sd_stamp_rdr: u32 = 0x5A;
const k_sd_test_stride_13: u32 = 13;

fn ra8Pin(port: u8, pin: u8) c.ra8_port_pin_t {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

const s_factory_pins: c.ra8_sdmmc_spi_sci_pins_t = .{
    .sck = ra8Pin(1, 0),
    .cipo = ra8Pin(1, 1),
    .copi = ra8Pin(1, 2),
    .cs = ra8Pin(1, 3),
};

fn internalHostLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

fn internalSciFactoryPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    fw_core.pin_validator.reset();
    _ = c.ra8_sdmmc_spi_deinit();
}

test "sdmmc spi mcdc validate transport or chain" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    var t = sd_util.s_mock_transport;
    try std.testing.expect(c.ra8_sdmmc_spi_init(&t) != c.k_ra8_err_invalid_arg);

    sd_util.per_test_setup();
    t = sd_util.s_mock_transport;
    t.set_clock = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_init(&t));

    sd_util.per_test_setup();
    t = sd_util.s_mock_transport;
    t.cs = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_init(&t));

    sd_util.per_test_setup();
    t = sd_util.s_mock_transport;
    t.xfer = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_init(&t));
}

test "sdmmc spi mcdc fs get capacity null or" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));
    var backend: c.ra8_fs_backend_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_bind_fs_backend(&backend));
    var bc: u64 = 0;
    var bs: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, backend.get_capacity.?(backend.ctx, &bc, &bs));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, backend.get_capacity.?(backend.ctx, null, &bs));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, backend.get_capacity.?(backend.ctx, &bc, null));
}

test "sdmmc spi crc7 published vectors" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    const cmd0_frame = [_]u8{ 0x40, 0x00, 0x00, 0x00, 0x00 };
    const expected_cmd0: u8 = 0x4A;
    try std.testing.expectEqual(expected_cmd0, c.ra8_sdmmc_spi_crc7(&cmd0_frame, 5));

    const cmd8_frame = [_]u8{ 0x48, 0x00, 0x00, 0x01, 0xAA };
    const expected_cmd8: u8 = 0x43;
    try std.testing.expectEqual(expected_cmd8, c.ra8_sdmmc_spi_crc7(&cmd8_frame, 5));

    try std.testing.expectEqual(@as(u8, 0), c.ra8_sdmmc_spi_crc7(null, 4));
}

test "sdmmc spi crc16 published vectors" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    try std.testing.expectEqual(@as(u16, 0), c.ra8_sdmmc_spi_crc16(null, 0));

    const zeros: [k_sd_core_block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), c.ra8_sdmmc_spi_crc16(&zeros, zeros.len));

    const msg = "123456789".*;
    try std.testing.expectEqual(@as(u16, 0x31C3), c.ra8_sdmmc_spi_crc16(&msg, msg.len));
}

test "sdmmc spi init null transport rejected" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    sd_util.per_test_setup();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdmmc_spi_init(null));
}

test "sdmmc spi init validates callbacks" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    var t = sd_util.s_mock_transport;
    try std.testing.expect(c.ra8_sdmmc_spi_init(&t) != c.k_ra8_err_invalid_arg);

    sd_util.per_test_setup();
    t = sd_util.s_mock_transport;
    t.set_clock = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_init(&t));

    sd_util.per_test_setup();
    t = sd_util.s_mock_transport;
    t.cs = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_init(&t));

    sd_util.per_test_setup();
    t = sd_util.s_mock_transport;
    t.xfer = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_init(&t));
}

test "sdmmc spi init full sdhc path" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));

    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));
    try std.testing.expectEqual(@as(u32, (0xFFFF + 1) * 1024), cap);

    var card_type: c.ra8_sdmmc_spi_card_type_t = c.k_ra8_sdmmc_spi_type_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_card_type(&card_type));
    try std.testing.expectEqual(c.k_ra8_sdmmc_spi_type_sdhc, card_type);

    try std.testing.expectEqual(c.k_ra8_sdmmc_spi_clock_data_hz, sd_util.s_mock.clock_hz);
}

test "sdmmc spi init cmd8 classifies v1 card" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.mock_queue_idle(k_sd_test_ten);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_idle);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_illegal_cmd);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_idle);
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);

    var csd_v1: [c.k_ra8_sdmmc_spi_csd_response_len]u8 = @splat(0);
    csd_v1[0] = 0x00;
    csd_v1[k_sd_csd_idx_bl_len] = k_sd_csd_bl_len_512;
    csd_v1[6] = 0x03;
    csd_v1[k_sd_csd_idx_csize_mid] = @truncate(k_sd_test_ff);
    csd_v1[8] = k_sd_csd_csize_low;
    csd_v1[k_sd_csd_idx_csize_mult_hi] = 0x03;
    csd_v1[k_sd_test_ten] = k_sd_csd_csize_mult_low;
    sd_util.queue_csd_read(&csd_v1);

    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));

    var card_type: c.ra8_sdmmc_spi_card_type_t = c.k_ra8_sdmmc_spi_type_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_card_type(&card_type));
    try std.testing.expectEqual(c.k_ra8_sdmmc_spi_type_sdv1, card_type);
}

test "sdmmc spi bind fs backend populates struct" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));
    var backend: c.ra8_fs_backend_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_bind_fs_backend(&backend));
    try std.testing.expect(backend.read_block != null);
    try std.testing.expect(backend.write_block != null);
    try std.testing.expect(backend.get_capacity != null);
    try std.testing.expect(backend.erase_blocks != null);

    var blocks: u64 = 0;
    var bsize: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, backend.get_capacity.?(backend.ctx, &blocks, &bsize));
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdmmc_spi_block_size), bsize);
    try std.testing.expect(blocks > 0);
}

test "sdmmc spi bind fs backend uninitialized rejected" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    sd_util.per_test_setup();
    var backend: c.ra8_fs_backend_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_bind_fs_backend(&backend));
}

test "sdmmc spi transport sci factory and shims" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    internalSciFactoryPrep();

    var tr: c.ra8_sdmmc_spi_transport_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_transport_sci(0, 60000000, &s_factory_pins, &tr));
    try std.testing.expect(tr.set_clock != null);
    try std.testing.expect(tr.cs != null);
    try std.testing.expect(tr.xfer != null);
    try std.testing.expect(tr.ctx != null);

    try std.testing.expectEqual(c.k_ra8_ok, tr.set_clock.?(tr.ctx, 1000000));
    try std.testing.expectEqual(c.k_ra8_ok, tr.cs.?(tr.ctx, true));
    try std.testing.expectEqual(c.k_ra8_ok, tr.cs.?(tr.ctx, false));

    const reg = c.ra8_sci(0);
    reg.*.CSR = (@as(u32, 1) << c.k_ra8_sci_csr_bit_tdre) | (@as(u32, 1) << c.k_ra8_sci_csr_bit_rdrf);
    reg.*.RDR = k_sd_stamp_rdr;
    const tx = [_]u8{ 0xA5, 0x5A };
    var rx = [_]u8{ 0, 0 };
    try std.testing.expectEqual(c.k_ra8_ok, tr.xfer.?(tr.ctx, &tx, &rx, 2));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, tr.set_clock.?(null, 1000000));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, tr.cs.?(null, true));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, tr.xfer.?(null, &tx, &rx, 2));
}

test "sdmmc spi transport sci factory rejects" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    internalSciFactoryPrep();

    var tr: c.ra8_sdmmc_spi_transport_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdmmc_spi_transport_sci(0, 60000000, null, &tr));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdmmc_spi_transport_sci(0, 60000000, &s_factory_pins, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdmmc_spi_transport_sci(0, 0, &s_factory_pins, &tr));

    const bad: c.ra8_sdmmc_spi_sci_pins_t = .{
        .sck = ra8Pin(99, 0),
        .cipo = ra8Pin(1, 1),
        .copi = ra8Pin(1, 2),
        .cs = ra8Pin(1, 3),
    };
    try std.testing.expect(c.ra8_sdmmc_spi_transport_sci(0, 60000000, &bad, &tr) != c.k_ra8_ok);
}

test "sdmmc spi init double rejected" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.init_sdhc_ok();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport));
}

test "sdmmc spi init finalize clock failure" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.per_test_setup();
    sd_util.s_setclk_calls = 0;
    sd_util.queue_full_init_sdhc_32gib();
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdmmc_spi_init(&sd_util.s_mock_transport_failclk));
    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_get_capacity(&cap));
}

test "sdmmc spi capacity type query guards" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    sd_util.per_test_setup();

    var cap: u32 = 0;
    var card_type: c.ra8_sdmmc_spi_card_type_t = c.k_ra8_sdmmc_spi_type_unknown;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdmmc_spi_get_capacity(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdmmc_spi_get_card_type(null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_get_capacity(&cap));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdmmc_spi_get_card_type(&card_type));
}

test "sdmmc spi fs backend shims" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer {
        _ = c.ra8_sdmmc_spi_deinit();
        c.ra8_log_set_byte_sink(null, null);
    }

    sd_util.init_sdhc_ok();

    var backend: c.ra8_fs_backend_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_bind_fs_backend(&backend));

    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_get_capacity(&cap));

    var buf: [c.k_ra8_sdmmc_spi_block_size]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, backend.read_block.?(backend.ctx, 0, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, backend.read_block.?(backend.ctx, cap, 1, &buf));

    var block: [c.k_ra8_sdmmc_spi_block_size]u8 = undefined;
    for (0..c.k_ra8_sdmmc_spi_block_size) |i| {
        block[i] = @truncate((@as(u32, @intCast(i)) * k_sd_test_stride_13) & k_sd_test_ff);
    }
    sd_util.queue_read_back(&block);
    try std.testing.expectEqual(c.k_ra8_ok, backend.read_block.?(backend.ctx, 0, 1, &buf));
    try std.testing.expectEqualSlices(u8, &block, &buf);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, backend.write_block.?(backend.ctx, 0, 1, null));
    sd_util.queue_command_response_r1(sd_util.k_test_r1_ready);
    sd_util.queue_write_block_tail(sd_util.k_test_data_response_accept, 1);
    try std.testing.expectEqual(c.k_ra8_ok, backend.write_block.?(backend.ctx, 3, 1, &block));

    const past_u32: u64 = @as(u64, std.math.maxInt(u32)) + 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, backend.erase_blocks.?(backend.ctx, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, backend.erase_blocks.?(backend.ctx, past_u32, 1));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, backend.erase_blocks.?(backend.ctx, 0, past_u32));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdmmc_spi_deinit());
    var bc: u64 = 0;
    var bs: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, backend.get_capacity.?(backend.ctx, &bc, &bs));
}
