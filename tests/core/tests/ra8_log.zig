// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const mocks = @import("ra8_test_mocks");
const fw_core = @import("fw_core");

const log_val_small_signed: i32 = 42;
const log_val_single_digit: u32 = 7;
const log_val_positive_decimal: i32 = 12345;
const log_val_hex_small: u32 = 0x1234;
const log_val_hex_mid: u32 = 0x5678;
const log_err_code_unknown: u16 = 0xFFFF;

const log_val_mid_decimal: u32 = 1234567;
const log_val_hex_full: u32 = 0xDEADBEEF;
const log_val_u32_max: u32 = 0xFFFFFFFF;
const log_all_ones: u32 = 0xFFFFFFFF;
const log_val_i32_max: i32 = 2147483647;

const test_itm_stim0: usize = 0xE0000000;
const test_itm_tcr: usize = 0xE0000E80;
const test_itm_tenr: usize = 0xE0000E00;

const log_sink_cap: usize = 128;

const LogCapture = struct {
    text: [log_sink_cap]u8 = @splat(0),
    len: u32 = 0,
    dropped: u32 = 0,
};

var log_capture: LogCapture = .{};

fn captureByte(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    const cap: *LogCapture = @ptrCast(@alignCast(ctx.?));
    if (cap.len >= log_sink_cap - 1) {
        cap.dropped += 1;
        return;
    }
    cap.text[cap.len] = byte;
    cap.len += 1;
    cap.text[cap.len] = 0;
}

fn captureReset() void {
    log_capture = .{};
}

fn expectCapture(expected: []const u8) !void {
    try std.testing.expectEqual(@as(u32, 0), log_capture.dropped);
    try std.testing.expectEqualStrings(expected, log_capture.text[0..log_capture.len]);
}

fn itmArm() void {
    @as(*volatile u32, @ptrFromInt(test_itm_tcr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(test_itm_tenr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(test_itm_stim0)).* = log_all_ones;
}

const TestErrEntry = struct {
    code: fw_core.err.Err,
    text: []const u8,
};

const all_err_codes = [_]TestErrEntry{
    .{ .code = fw_core.err.ok, .text = "ok" },
    .{ .code = fw_core.err.fail, .text = "fail" },
    .{ .code = fw_core.err.no_mem, .text = "no_mem" },
    .{ .code = fw_core.err.invalid_arg, .text = "invalid_arg" },
    .{ .code = fw_core.err.invalid_state, .text = "invalid_state" },
    .{ .code = fw_core.err.invalid_size, .text = "invalid_size" },
    .{ .code = fw_core.err.not_found, .text = "not_found" },
    .{ .code = fw_core.err.not_supported, .text = "not_supported" },
    .{ .code = fw_core.err.timeout, .text = "timeout" },
    .{ .code = fw_core.err.busy, .text = "busy" },
    .{ .code = fw_core.err.no_data, .text = "no_data" },
    .{ .code = fw_core.err.would_block, .text = "would_block" },
    .{ .code = fw_core.err.exists, .text = "exists" },
    .{ .code = fw_core.err.empty, .text = "empty" },
    .{ .code = fw_core.err.cancelled, .text = "cancelled" },
    .{ .code = fw_core.err.not_initialized, .text = "not_initialized" },
    .{ .code = fw_core.err.estop, .text = "estop" },
    .{ .code = fw_core.err.not_empty, .text = "not_empty" },
    .{ .code = fw_core.err.access_denied, .text = "access_denied" },
    .{ .code = fw_core.err.hw_init_failed, .text = "hw_init_failed" },
    .{ .code = fw_core.err.hw_not_ready, .text = "hw_not_ready" },
    .{ .code = fw_core.err.hw_timeout, .text = "hw_timeout" },
    .{ .code = fw_core.err.hw_error, .text = "hw_error" },
    .{ .code = fw_core.err.gpio_conflict, .text = "gpio_conflict" },
    .{ .code = fw_core.err.gpio_invalid_port, .text = "gpio_invalid_port" },
    .{ .code = fw_core.err.gpio_invalid_pin, .text = "gpio_invalid_pin" },
    .{ .code = fw_core.err.out_of_range, .text = "out_of_range" },
    .{ .code = fw_core.err.hw_unmapped, .text = "hw_unmapped" },
    .{ .code = fw_core.err.rtos_error, .text = "rtos_error" },
    .{ .code = fw_core.err.rtos_thread_create, .text = "rtos_thread_create" },
    .{ .code = fw_core.err.rtos_semaphore, .text = "rtos_semaphore" },
    .{ .code = fw_core.err.rtos_mutex, .text = "rtos_mutex" },
    .{ .code = fw_core.err.rtos_queue, .text = "rtos_queue" },
    .{ .code = fw_core.err.rtos_timer, .text = "rtos_timer" },
    .{ .code = fw_core.err.comm_error, .text = "comm_error" },
    .{ .code = fw_core.err.spi_error, .text = "spi_error" },
    .{ .code = fw_core.err.uart_error, .text = "uart_error" },
    .{ .code = fw_core.err.i2c_error, .text = "i2c_error" },
    .{ .code = fw_core.err.crc_mismatch, .text = "crc_mismatch" },
    .{ .code = fw_core.err.protocol_error, .text = "protocol_error" },
    .{ .code = fw_core.err.nack, .text = "nack" },
    .{ .code = fw_core.err.conflict, .text = "conflict" },
    .{ .code = fw_core.err.retry_limit, .text = "retry_limit" },
    .{ .code = fw_core.err.validation_failed, .text = "validation_failed" },
    .{ .code = fw_core.err.checksum_mismatch, .text = "checksum_mismatch" },
    .{ .code = fw_core.err.range_check_failed, .text = "range_check_failed" },
    .{ .code = fw_core.err.null_ptr, .text = "null_ptr" },
    .{ .code = fw_core.err.decomp_output_cap, .text = "decomp_output_cap" },
    .{ .code = fw_core.err.decomp_ratio, .text = "decomp_ratio" },
    .{ .code = fw_core.err.decomp_entries, .text = "decomp_entries" },
    .{ .code = fw_core.err.decomp_depth, .text = "decomp_depth" },
    .{ .code = fw_core.err.decomp_iterations, .text = "decomp_iterations" },
};

test "ra8_log drops hosted output when no sink is bound" {
    fw_core.log.setByteSink(null, null);
    fw_core.log.emitWarn("HOST", "drop without ITM access");
}

test "ra8_log_init runs" {
    mocks.ra8_fake_mmap_reset();
    fw_core.log.init();
}

test "ra8_log plain tag/message at every level" {
    mocks.ra8_fake_mmap_reset();
    fw_core.log.init();

    fw_core.log.emitError("TAG", "error line");
    fw_core.log.emitWarn("TAG", "warn line");
    fw_core.log.emitInfo("TAG", "info line");
    fw_core.log.emitDebug("TAG", "debug line");
}

test "ra8_log with companion value at every level" {
    mocks.ra8_fake_mmap_reset();
    fw_core.log.init();

    fw_core.log.emitErrorVal("TAG", "value", log_val_hex_small);
    fw_core.log.emitWarnVal("TAG", "value", log_val_hex_mid);
    fw_core.log.emitInfoVal("TAG", "value", log_val_hex_full);
    fw_core.log.emitDebugVal("TAG", "value", -log_val_small_signed);
}

test "ra8_log value edge cases" {
    mocks.ra8_fake_mmap_reset();
    fw_core.log.init();

    fw_core.log.emitInfoVal("ZERO", "v", 0);
    fw_core.log.emitInfoVal("MAX", "v", log_val_u32_max);
    fw_core.log.emitDebugVal("NEG", "v", -1);
    fw_core.log.emitDebugVal("MIN", "v", -log_val_i32_max - 1);
    fw_core.log.emitDebugVal("POS", "v", log_val_positive_decimal);
}

test "ra8_log_*_val macros through public header" {
    mocks.ra8_fake_mmap_reset();
    fw_core.log.init();

    fw_core.log.emitError("MAC", "err");
    fw_core.log.emitWarn("MAC", "warn");
    fw_core.log.emitInfo("MAC", "info");
    fw_core.log.emitDebug("MAC", "dbg");
    fw_core.log.emitErrorVal("MAC", "err", 1);
    fw_core.log.emitWarnVal("MAC", "warn", 2);
    fw_core.log.emitInfoVal("MAC", "info", 3);
    fw_core.log.emitDebugVal("MAC", "dbg", -3);
}

test "ra8_log many calls do not crash" {
    mocks.ra8_fake_mmap_reset();
    fw_core.log.init();
    for (0..32) |i| {
        fw_core.log.emitInfoVal("LOOP", "i", @intCast(i));
    }
}

test "ra8_log plain writes walk the ITM path when armed" {
    mocks.ra8_fake_mmap_reset();
    itmArm();
    fw_core.log.emitError("RDY", "error msg");
    fw_core.log.emitWarn("RDY", "warn msg");
    fw_core.log.emitInfo("RDY", "info msg");
    fw_core.log.emitDebug("RDY", "debug msg");
}

test "ra8_log unsigned-value writes walk the ITM path when armed" {
    mocks.ra8_fake_mmap_reset();
    itmArm();
    fw_core.log.emitInfoVal("RDY", "zero", 0);
    fw_core.log.emitInfoVal("RDY", "big", log_all_ones);
    fw_core.log.emitErrorVal("RDY", "mid", log_val_mid_decimal);
    fw_core.log.emitWarnVal("RDY", "small", log_val_single_digit);
}

test "ra8_log signed-value writes walk the ITM path when armed" {
    mocks.ra8_fake_mmap_reset();
    itmArm();
    fw_core.log.emitDebugVal("RDY", "neg", -log_val_small_signed);
    fw_core.log.emitDebugVal("RDY", "pos", log_val_small_signed);
    fw_core.log.emitDebugVal("RDY", "min", -log_val_i32_max - 1);
    fw_core.log.emitDebugVal("RDY", "max", log_val_i32_max);
    fw_core.log.emitDebugVal("RDY", "zero", 0);
}

test "ra8_log bails out when TCR.ITMENA is clear" {
    mocks.ra8_fake_mmap_reset();
    @as(*volatile u32, @ptrFromInt(test_itm_tcr)).* = 0x00000000;
    @as(*volatile u32, @ptrFromInt(test_itm_tenr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(test_itm_stim0)).* = log_all_ones;
    fw_core.log.emitInfo("OFF", "should drop");
}

test "ra8_log bails out when TENR port 0 is clear" {
    mocks.ra8_fake_mmap_reset();
    @as(*volatile u32, @ptrFromInt(test_itm_tcr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(test_itm_tenr)).* = 0x00000000;
    @as(*volatile u32, @ptrFromInt(test_itm_stim0)).* = log_all_ones;
    fw_core.log.emitInfo("OFF", "should drop");
}

test "ra8_log drops byte when STIM0 is zero for the full poll" {
    mocks.ra8_fake_mmap_reset();
    @as(*volatile u32, @ptrFromInt(test_itm_tcr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(test_itm_tenr)).* = 0x00000001;
    @as(*volatile u32, @ptrFromInt(test_itm_stim0)).* = 0x00000000;
    fw_core.log.emitInfo("FULL", "should drop");
}

test "ra8_err_to_str covers every enum value" {
    mocks.ra8_fake_mmap_reset();
    for (all_err_codes) |entry| {
        const actual_ptr = fw_core.errToStr(entry.code);
        const actual = std.mem.sliceTo(actual_ptr, 0);
        try std.testing.expectEqualStrings(entry.text, actual);
    }
}

test "ra8_err_to_str returns 'unknown' for out-of-enum value" {
    mocks.ra8_fake_mmap_reset();
    const ptr = fw_core.errToStr(@as(fw_core.err.Err, log_err_code_unknown));
    const s = std.mem.sliceTo(ptr, 0);
    try std.testing.expectEqualStrings("unknown", s);
}

test "ra8_log put_u32 MC/DC: value!=0 && i<max_digits" {
    mocks.ra8_fake_mmap_reset();
    itmArm();
    fw_core.log.init();

    fw_core.log.emitInfoVal("V1", "zero", 0);
    fw_core.log.emitInfoVal("V2", "one", 1);
    fw_core.log.emitInfoVal("V3", "max", log_val_u32_max);
}

test "ra8_log renders signed-value lines byte-for-byte into a sink" {
    mocks.ra8_fake_mmap_reset();
    fw_core.log.setByteSink(captureByte, &log_capture);
    defer fw_core.log.setByteSink(null, null);
    fw_core.log.init();

    captureReset();
    fw_core.log.emitDebugVal("SINK", "delta", -log_val_small_signed);
    try expectCapture("[SINK] DEBUG: delta=-42\r\n");

    captureReset();
    fw_core.log.emitDebugVal("SINK", "delta", log_val_small_signed);
    try expectCapture("[SINK] DEBUG: delta=42\r\n");

    captureReset();
    fw_core.log.emitDebugVal("SINK", "delta", 0);
    try expectCapture("[SINK] DEBUG: delta=0\r\n");

    captureReset();
    fw_core.log.emitDebugVal("SINK", "edge", -log_val_i32_max - 1);
    try expectCapture("[SINK] DEBUG: edge=-2147483648\r\n");

    captureReset();
    fw_core.log.emitDebugVal("SINK", "edge", log_val_i32_max);
    try expectCapture("[SINK] DEBUG: edge=2147483647\r\n");

    captureReset();
    fw_core.log.emitInfoVal("SINK", "count", 0);
    try expectCapture("[SINK] INFO: count=0\r\n");

    // Removing the sink must silence the hosted backend completely.
    fw_core.log.setByteSink(null, null);
    captureReset();
    fw_core.log.emitDebugVal("SINK", "delta", -log_val_small_signed);
    try std.testing.expectEqual(@as(u32, 0), log_capture.len);
    try std.testing.expectEqual(@as(u32, 0), log_capture.dropped);
}
