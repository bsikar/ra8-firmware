// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_sdmmc_spi*`: mock SPI transport and SDHC init scripts.

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_sdmmc_spi_test_util_mock_queue_idle_10: u8 = 10;
        pub const k_sdmmc_spi_test_util_out_40: u8 = 0x40;
        pub const k_sdmmc_spi_test_util_tail_word_24: u8 = 24;
        pub const k_sdmmc_spi_test_util_csd_off_csize_hi: usize = 7;
        pub const k_sdmmc_spi_test_util_csd_off_csize_lo: usize = 9;
        pub const k_sdmmc_spi_test_util_byte_mask: u8 = 0xFF;

        pub const k_mock_buf_bytes: u32 = 4096;
        pub const k_mock_xfer_byte_idle: u8 = 0xFF;
        pub const k_mock_bulk_min_len: u32 = 256;

        pub const k_test_r1_idle: u8 = 0x01;
        pub const k_test_r1_ready: u8 = 0x00;
        pub const k_test_r1_illegal_cmd: u8 = 0x05;
        pub const k_test_data_token_start: u8 = 0xFE;
        pub const k_test_data_response_accept: u8 = 0x05;
        pub const k_test_busy_done: u8 = 0xFF;

        pub const k_test_cmd8_echo: u32 = 0x000001AA;
        pub const k_test_ocr_ccs_ready: u32 = 0xC0FF8000;
        pub const k_test_cmd_frame_bytes: u32 = 6;
        pub const k_test_r1_padding_bytes: u32 = 1;

        pub const mock_spi_t = extern struct {
            rx_queue: [k_mock_buf_bytes]u8 = @splat(0),
            rx_len: u32 = 0,
            rx_pos: u32 = 0,
            tx_log: [k_mock_buf_bytes]u8 = @splat(0),
            tx_len: u32 = 0,
            clock_hz: u32 = 0,
            cs_asserted: bool = false,
            cs_assert_count: u32 = 0,
            xfer_calls: u32 = 0,
            xfer_fail_at: u32 = 0,
        };

        pub var s_mock: mock_spi_t = .{};
        pub var s_setclk_calls: u32 = 0;

        pub fn mock_reset() void {
            s_mock = .{};
        }

        pub fn mock_queue_byte(b: u8) void {
            if (s_mock.rx_len < k_mock_buf_bytes) {
                s_mock.rx_queue[s_mock.rx_len] = b;
                s_mock.rx_len += 1;
            }
        }

        pub fn mock_queue_bytes(data: [*]const u8, len: u32) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                mock_queue_byte(data[i]);
            }
        }

        pub fn mock_queue_idle(count: u32) void {
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                mock_queue_byte(k_mock_xfer_byte_idle);
            }
        }

        pub fn mock_set_clock(ctx: ?*anyopaque, hz: u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            s_mock.clock_hz = hz;
            return C.k_ra8_ok;
        }

        pub fn mock_cs(ctx: ?*anyopaque, asserted: bool) callconv(.c) C.ra8_err_t {
            _ = ctx;
            s_mock.cs_asserted = asserted;
            if (asserted) {
                s_mock.cs_assert_count += 1;
            }
            return C.k_ra8_ok;
        }

        pub fn mock_xfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            s_mock.xfer_calls += 1;
            if (s_mock.xfer_fail_at != 0 and s_mock.xfer_calls >= s_mock.xfer_fail_at) {
                return C.k_ra8_err_hw_timeout;
            }
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                const out: u8 = if (tx) |t| t[i] else k_mock_xfer_byte_idle;
                if (s_mock.tx_len < k_mock_buf_bytes) {
                    s_mock.tx_log[s_mock.tx_len] = out;
                    s_mock.tx_len += 1;
                }
                var in: u8 = k_mock_xfer_byte_idle;
                if (s_mock.rx_pos < s_mock.rx_len) {
                    in = s_mock.rx_queue[s_mock.rx_pos];
                    s_mock.rx_pos += 1;
                }
                if (rx) |r| {
                    r[i] = in;
                }
            }
            return C.k_ra8_ok;
        }

        pub fn mock_xfer_no_bulk(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) C.ra8_err_t {
            if (len >= k_mock_bulk_min_len) {
                return C.k_ra8_err_not_supported;
            }
            return mock_xfer(ctx, tx, rx, len);
        }

        pub fn mock_set_clock_fail_second(ctx: ?*anyopaque, hz: u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            s_mock.clock_hz = hz;
            s_setclk_calls += 1;
            if (s_setclk_calls >= 2) {
                return C.k_ra8_err_hw_timeout;
            }
            return C.k_ra8_ok;
        }

        pub const s_mock_transport: C.ra8_sdmmc_spi_transport_t = .{
            .set_clock = mock_set_clock,
            .cs = mock_cs,
            .xfer = mock_xfer,
            .ctx = null,
        };

        pub const s_mock_transport_no_bulk: C.ra8_sdmmc_spi_transport_t = .{
            .set_clock = mock_set_clock,
            .cs = mock_cs,
            .xfer = mock_xfer_no_bulk,
            .ctx = null,
        };

        pub const s_mock_transport_failclk: C.ra8_sdmmc_spi_transport_t = .{
            .set_clock = mock_set_clock_fail_second,
            .cs = mock_cs,
            .xfer = mock_xfer,
            .ctx = null,
        };

        pub fn mock_arm_xfer_fail(nth: u32) void {
            s_mock.xfer_calls = 0;
            s_mock.xfer_fail_at = nth;
        }

        pub fn queue_command_response_r1(r1: u8) void {
            mock_queue_idle(1);
            mock_queue_idle(k_test_cmd_frame_bytes);
            mock_queue_byte(r1);
            mock_queue_idle(1);
        }

        pub fn queue_command_response_r3_or_r7(r1: u8, tail_word: u32) void {
            mock_queue_idle(1);
            mock_queue_idle(k_test_cmd_frame_bytes);
            mock_queue_byte(r1);
            mock_queue_byte(@intCast((tail_word >> k_sdmmc_spi_test_util_tail_word_24) & k_sdmmc_spi_test_util_byte_mask));
            mock_queue_byte(@intCast((tail_word >> 16) & k_sdmmc_spi_test_util_byte_mask));
            mock_queue_byte(@intCast((tail_word >> 8) & k_sdmmc_spi_test_util_byte_mask));
            mock_queue_byte(@intCast(tail_word & k_sdmmc_spi_test_util_byte_mask));
            mock_queue_idle(1);
        }

        pub fn build_csd_v2_32gib(out: [*]u8) void {
            @memset(out[0..C.k_ra8_sdmmc_spi_csd_response_len], 0);
            out[0] = k_sdmmc_spi_test_util_out_40;
            out[k_sdmmc_spi_test_util_csd_off_csize_hi] = 0x00;
            out[8] = k_sdmmc_spi_test_util_byte_mask;
            out[k_sdmmc_spi_test_util_csd_off_csize_lo] = k_sdmmc_spi_test_util_byte_mask;
        }

        pub fn queue_csd_read(csd: [*]const u8) void {
            mock_queue_idle(1);
            mock_queue_idle(k_test_cmd_frame_bytes);
            mock_queue_byte(k_test_r1_ready);
            mock_queue_byte(k_test_data_token_start);
            var i: usize = 0;
            while (i < C.k_ra8_sdmmc_spi_csd_response_len) : (i += 1) {
                mock_queue_byte(csd[i]);
            }
            mock_queue_byte(0);
            mock_queue_byte(0);
            mock_queue_idle(1);
        }

        pub fn queue_full_init_sdhc_32gib() void {
            mock_queue_idle(k_sdmmc_spi_test_util_mock_queue_idle_10);
            queue_command_response_r1(k_test_r1_idle);
            queue_command_response_r3_or_r7(k_test_r1_idle, k_test_cmd8_echo);
            queue_command_response_r1(k_test_r1_idle);
            queue_command_response_r1(k_test_r1_ready);
            queue_command_response_r3_or_r7(k_test_r1_ready, k_test_ocr_ccs_ready);
            var csd: [C.k_ra8_sdmmc_spi_csd_response_len]u8 = undefined;
            build_csd_v2_32gib(&csd);
            queue_csd_read(&csd);
            queue_command_response_r1(k_test_r1_ready);
        }

        pub fn per_test_setup() void {
            mock_reset();
            _ = C.ra8_sdmmc_spi_deinit();
        }

        pub fn queue_write_block_tail(data_response: u8, busy_bytes: u32) void {
            mock_queue_idle(1);
            mock_queue_idle(C.k_ra8_sdmmc_spi_block_size);
            mock_queue_idle(2);
            mock_queue_byte(data_response);
            var i: u32 = 0;
            while (i < busy_bytes) : (i += 1) {
                mock_queue_byte(0x00);
            }
            mock_queue_byte(k_mock_xfer_byte_idle);
        }

        pub fn queue_read_back(block: [*]const u8) void {
            mock_queue_idle(1);
            mock_queue_idle(k_test_cmd_frame_bytes);
            mock_queue_byte(k_test_r1_ready);
            mock_queue_byte(k_test_data_token_start);
            mock_queue_bytes(block, C.k_ra8_sdmmc_spi_block_size);
            const crc: u16 = C.ra8_sdmmc_spi_crc16(block, C.k_ra8_sdmmc_spi_block_size);
            mock_queue_byte(@intCast((crc >> 8) & k_sdmmc_spi_test_util_byte_mask));
            mock_queue_byte(@intCast(crc & k_sdmmc_spi_test_util_byte_mask));
            mock_queue_idle(1);
        }

        pub fn init_sdhc_ok() void {
            per_test_setup();
            queue_full_init_sdhc_32gib();
            if (C.ra8_sdmmc_spi_init(&s_mock_transport) != C.k_ra8_ok) {
                @panic("ra8_sdmmc_spi_init failed");
            }
        }
    };
}
