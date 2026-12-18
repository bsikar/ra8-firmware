// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_log.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_log_val_small_signed: i32 = 42;
const k_log_val_single_digit: u32 = 7;
const k_log_val_positive_decimal: i32 = 12345;
const k_log_val_hex_small: u32 = 0x1234;
const k_log_val_hex_mid: u32 = 0x5678;
const k_log_err_code_unknown: u16 = 0xFFFF;

const k_log_val_mid_decimal: u32 = 1234567;
const k_log_val_hex_full: u32 = 0xDEADBEEF;
const k_log_val_u32_max: u32 = 0xFFFFFFFF;
const k_log_all_ones: u32 = 0xFFFFFFFF;
const k_log_val_i32_max: i32 = 2147483647;

const k_test_itm_stim0: usize = 0xE0000000;
const k_test_itm_tcr: usize = 0xE0000E80;
const k_test_itm_tenr: usize = 0xE0000E00;

const k_log_sink_cap: usize = 128;

const LogCapture = struct {
    text: [k_log_sink_cap]u8 = @splat(0),
    len: u32 = 0,
    dropped: u32 = 0,
};

var s_log_capture: LogCapture = .{};

fn internalCaptureByte(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    const cap: *LogCapture = @ptrCast(@alignCast(ctx.?));
    if (cap.len >= k_log_sink_cap - 1) {
        cap.dropped += 1;
        return;
    }
    cap.text[cap.len] = byte;
    cap.len += 1;
    cap.text[cap.len] = 0;
}

fn internalCaptureReset() void {
    s_log_capture = .{};
}

fn internalExpectCapture(expected: []const u8) !void {
    try std.testing.expectEqual(@as(u32, 0), s_log_capture.dropped);
    try std.testing.expectEqualStrings(expected, s_log_capture.text[0..s_log_capture.len]);
}

fn internalItmArm() void {
    @as(*volatile u32, @ptrFromInt(k_test_itm_tcr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(k_test_itm_tenr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(k_test_itm_stim0)).* = k_log_all_ones;
}

const TestErrEntry = struct {
    code: c.ra8_err_t,
    text: []const u8,
};

const s_all_err_codes = [_]TestErrEntry{
    .{ .code = c.k_ra8_ok, .text = "ok" },
    .{ .code = c.k_ra8_fail, .text = "fail" },
    .{ .code = c.k_ra8_err_no_mem, .text = "no_mem" },
    .{ .code = c.k_ra8_err_invalid_arg, .text = "invalid_arg" },
    .{ .code = c.k_ra8_err_invalid_state, .text = "invalid_state" },
    .{ .code = c.k_ra8_err_invalid_size, .text = "invalid_size" },
    .{ .code = c.k_ra8_err_not_found, .text = "not_found" },
    .{ .code = c.k_ra8_err_not_supported, .text = "not_supported" },
    .{ .code = c.k_ra8_err_timeout, .text = "timeout" },
    .{ .code = c.k_ra8_err_busy, .text = "busy" },
    .{ .code = c.k_ra8_err_no_data, .text = "no_data" },
    .{ .code = c.k_ra8_err_would_block, .text = "would_block" },
    .{ .code = c.k_ra8_err_exists, .text = "exists" },
    .{ .code = c.k_ra8_err_empty, .text = "empty" },
    .{ .code = c.k_ra8_err_cancelled, .text = "cancelled" },
    .{ .code = c.k_ra8_err_not_initialized, .text = "not_initialized" },
    .{ .code = c.k_ra8_err_estop, .text = "estop" },
    .{ .code = c.k_ra8_err_not_empty, .text = "not_empty" },
    .{ .code = c.k_ra8_err_access_denied, .text = "access_denied" },
    .{ .code = c.k_ra8_err_hw_init_failed, .text = "hw_init_failed" },
    .{ .code = c.k_ra8_err_hw_not_ready, .text = "hw_not_ready" },
    .{ .code = c.k_ra8_err_hw_timeout, .text = "hw_timeout" },
    .{ .code = c.k_ra8_err_hw_error, .text = "hw_error" },
    .{ .code = c.k_ra8_err_gpio_conflict, .text = "gpio_conflict" },
    .{ .code = c.k_ra8_err_gpio_invalid_port, .text = "gpio_invalid_port" },
    .{ .code = c.k_ra8_err_gpio_invalid_pin, .text = "gpio_invalid_pin" },
    .{ .code = c.k_ra8_err_out_of_range, .text = "out_of_range" },
    .{ .code = c.k_ra8_err_hw_unmapped, .text = "hw_unmapped" },
    .{ .code = c.k_ra8_err_rtos_error, .text = "rtos_error" },
    .{ .code = c.k_ra8_err_rtos_thread_create, .text = "rtos_thread_create" },
    .{ .code = c.k_ra8_err_rtos_semaphore, .text = "rtos_semaphore" },
    .{ .code = c.k_ra8_err_rtos_mutex, .text = "rtos_mutex" },
    .{ .code = c.k_ra8_err_rtos_queue, .text = "rtos_queue" },
    .{ .code = c.k_ra8_err_rtos_timer, .text = "rtos_timer" },
    .{ .code = c.k_ra8_err_comm_error, .text = "comm_error" },
    .{ .code = c.k_ra8_err_spi_error, .text = "spi_error" },
    .{ .code = c.k_ra8_err_uart_error, .text = "uart_error" },
    .{ .code = c.k_ra8_err_i2c_error, .text = "i2c_error" },
    .{ .code = c.k_ra8_err_crc_mismatch, .text = "crc_mismatch" },
    .{ .code = c.k_ra8_err_protocol_error, .text = "protocol_error" },
    .{ .code = c.k_ra8_err_nack, .text = "nack" },
    .{ .code = c.k_ra8_err_conflict, .text = "conflict" },
    .{ .code = c.k_ra8_err_retry_limit, .text = "retry_limit" },
    .{ .code = c.k_ra8_err_validation_failed, .text = "validation_failed" },
    .{ .code = c.k_ra8_err_checksum_mismatch, .text = "checksum_mismatch" },
    .{ .code = c.k_ra8_err_range_check_failed, .text = "range_check_failed" },
    .{ .code = c.k_ra8_err_null_ptr, .text = "null_ptr" },
    .{ .code = c.k_ra8_err_decomp_output_cap, .text = "decomp_output_cap" },
    .{ .code = c.k_ra8_err_decomp_ratio, .text = "decomp_ratio" },
    .{ .code = c.k_ra8_err_decomp_entries, .text = "decomp_entries" },
    .{ .code = c.k_ra8_err_decomp_depth, .text = "decomp_depth" },
    .{ .code = c.k_ra8_err_decomp_iterations, .text = "decomp_iterations" },
};

test "ra8_log drops hosted output when no sink is bound" {
    c.ra8_log_set_byte_sink(null, null);
    c.ra8_log_emit_warn("HOST", "drop without ITM access");
}

test "ra8_log_init runs" {
    c.ra8_fake_mmap_reset();
    c.ra8_log_init();
}

test "ra8_log plain tag/message at every level" {
    c.ra8_fake_mmap_reset();
    c.ra8_log_init();

    c.ra8_log_emit_error("TAG", "error line");
    c.ra8_log_emit_warn("TAG", "warn line");
    c.ra8_log_emit_info("TAG", "info line");
    c.ra8_log_emit_debug("TAG", "debug line");
}

test "ra8_log with companion value at every level" {
    c.ra8_fake_mmap_reset();
    c.ra8_log_init();

    c.ra8_log_emit_error_val("TAG", "value", k_log_val_hex_small);
    c.ra8_log_emit_warn_val("TAG", "value", k_log_val_hex_mid);
    c.ra8_log_emit_info_val("TAG", "value", k_log_val_hex_full);
    c.ra8_log_emit_debug_val("TAG", "value", -k_log_val_small_signed);
}

test "ra8_log value edge cases" {
    c.ra8_fake_mmap_reset();
    c.ra8_log_init();

    c.ra8_log_emit_info_val("ZERO", "v", 0);
    c.ra8_log_emit_info_val("MAX", "v", k_log_val_u32_max);
    c.ra8_log_emit_debug_val("NEG", "v", -1);
    c.ra8_log_emit_debug_val("MIN", "v", -k_log_val_i32_max - 1);
    c.ra8_log_emit_debug_val("POS", "v", k_log_val_positive_decimal);
}

test "ra8_log_*_val macros through public header" {
    c.ra8_fake_mmap_reset();
    c.ra8_log_init();

    c.ra8_log_error("MAC", "err");
    c.ra8_log_warn("MAC", "warn");
    c.ra8_log_info("MAC", "info");
    c.ra8_log_debug("MAC", "dbg");
    c.ra8_log_error_val("MAC", "err", 1);
    c.ra8_log_warn_val("MAC", "warn", 2);
    c.ra8_log_info_val("MAC", "info", 3);
    c.ra8_log_debug_val("MAC", "dbg", -3);
}

test "ra8_log many calls do not crash" {
    c.ra8_fake_mmap_reset();
    c.ra8_log_init();
    for (0..32) |i| {
        c.ra8_log_emit_info_val("LOOP", "i", @intCast(i));
    }
}

test "ra8_log plain writes walk the ITM path when armed" {
    c.ra8_fake_mmap_reset();
    internalItmArm();
    c.ra8_log_emit_error("RDY", "error msg");
    c.ra8_log_emit_warn("RDY", "warn msg");
    c.ra8_log_emit_info("RDY", "info msg");
    c.ra8_log_emit_debug("RDY", "debug msg");
}

test "ra8_log unsigned-value writes walk the ITM path when armed" {
    c.ra8_fake_mmap_reset();
    internalItmArm();
    c.ra8_log_emit_info_val("RDY", "zero", 0);
    c.ra8_log_emit_info_val("RDY", "big", k_log_all_ones);
    c.ra8_log_emit_error_val("RDY", "mid", k_log_val_mid_decimal);
    c.ra8_log_emit_warn_val("RDY", "small", k_log_val_single_digit);
}

test "ra8_log signed-value writes walk the ITM path when armed" {
    c.ra8_fake_mmap_reset();
    internalItmArm();
    c.ra8_log_emit_debug_val("RDY", "neg", -k_log_val_small_signed);
    c.ra8_log_emit_debug_val("RDY", "pos", k_log_val_small_signed);
    c.ra8_log_emit_debug_val("RDY", "min", -k_log_val_i32_max - 1);
    c.ra8_log_emit_debug_val("RDY", "max", k_log_val_i32_max);
    c.ra8_log_emit_debug_val("RDY", "zero", 0);
}

test "ra8_log bails out when TCR.ITMENA is clear" {
    c.ra8_fake_mmap_reset();
    @as(*volatile u32, @ptrFromInt(k_test_itm_tcr)).* = 0x00000000;
    @as(*volatile u32, @ptrFromInt(k_test_itm_tenr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(k_test_itm_stim0)).* = k_log_all_ones;
    c.ra8_log_emit_info("OFF", "should drop");
}

test "ra8_log bails out when TENR port 0 is clear" {
    c.ra8_fake_mmap_reset();
    @as(*volatile u32, @ptrFromInt(k_test_itm_tcr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(k_test_itm_tenr)).* = 0x00000000;
    @as(*volatile u32, @ptrFromInt(k_test_itm_stim0)).* = k_log_all_ones;
    c.ra8_log_emit_info("OFF", "should drop");
}

test "ra8_log drops byte when STIM0 is zero for the full poll" {
    c.ra8_fake_mmap_reset();
    @as(*volatile u32, @ptrFromInt(k_test_itm_tcr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(k_test_itm_tenr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(k_test_itm_stim0)).* = 0x00000000;
    c.ra8_log_emit_info("FULL", "should drop");
}

test "ra8_err_to_str covers every enum value" {
    c.ra8_fake_mmap_reset();
    for (s_all_err_codes) |entry| {
        const actual_ptr = c.ra8_err_to_str(entry.code);
        try std.testing.expect(actual_ptr != null);
        const actual = std.mem.span(@as([*:0]const u8, @ptrCast(actual_ptr)));
        try std.testing.expectEqualStrings(entry.text, actual);
    }
}

test "ra8_err_to_str returns 'unknown' for out-of-enum value" {
    c.ra8_fake_mmap_reset();
    const s_ptr = c.ra8_err_to_str(@as(c.ra8_err_t, k_log_err_code_unknown));
    try std.testing.expect(s_ptr != null);
    const s = std.mem.span(@as([*:0]const u8, @ptrCast(s_ptr)));
    try std.testing.expectEqualStrings("unknown", s);
}

test "ra8_log put_u32 MC/DC: value!=0 && i<max_digits" {
    c.ra8_fake_mmap_reset();
    internalItmArm();
    c.ra8_log_init();

    c.ra8_log_emit_info_val("V1", "zero", 0);
    c.ra8_log_emit_info_val("V2", "one", 1);
    c.ra8_log_emit_info_val("V3", "max", k_log_val_u32_max);
}

test "ra8_log renders signed-value lines byte-for-byte into a sink" {
    c.ra8_fake_mmap_reset();
    c.ra8_log_set_byte_sink(internalCaptureByte, &s_log_capture);
    defer c.ra8_log_set_byte_sink(null, null);
    c.ra8_log_init();

    internalCaptureReset();
    c.ra8_log_emit_debug_val("SINK", "delta", -k_log_val_small_signed);
    try internalExpectCapture("[SINK] DEBUG: delta=-42\r\n");

    internalCaptureReset();
    c.ra8_log_emit_debug_val("SINK", "delta", k_log_val_small_signed);
    try internalExpectCapture("[SINK] DEBUG: delta=42\r\n");

    internalCaptureReset();
    c.ra8_log_emit_debug_val("SINK", "delta", 0);
    try internalExpectCapture("[SINK] DEBUG: delta=0\r\n");

    internalCaptureReset();
    c.ra8_log_emit_debug_val("SINK", "edge", -k_log_val_i32_max - 1);
    try internalExpectCapture("[SINK] DEBUG: edge=-2147483648\r\n");

    internalCaptureReset();
    c.ra8_log_emit_debug_val("SINK", "edge", k_log_val_i32_max);
    try internalExpectCapture("[SINK] DEBUG: edge=2147483647\r\n");

    internalCaptureReset();
    c.ra8_log_emit_info_val("SINK", "count", 0);
    try internalExpectCapture("[SINK] INFO: count=0\r\n");

    // Removing the sink must silence the hosted backend completely.
    c.ra8_log_set_byte_sink(null, null);
    internalCaptureReset();
    c.ra8_log_emit_debug_val("SINK", "delta", -k_log_val_small_signed);
    try std.testing.expectEqual(@as(u32, 0), s_log_capture.len);
    try std.testing.expectEqual(@as(u32, 0), s_log_capture.dropped);
}
