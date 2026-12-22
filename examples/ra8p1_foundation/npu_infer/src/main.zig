//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 Ethos-U55 inference runtime smoke: quantize + IRQ + TFLite-micro.

const k_ra8_ok: u16 = 0;
const k_ra8_isr_prio_default: u8 = 8;
const k_ra8_npu_event_irq: u16 = 0x067;
const k_ra8_npu_region_count: usize = 8;

const k_ra8_npu_fake_magic: u32 = 0x5E55_0000;
const k_ra8_npu_fake_op_addk: u32 = 2;
const k_ra8_npu_fake_word_op: usize = 0;
const k_ra8_npu_fake_word_src: usize = 1;
const k_ra8_npu_fake_word_dst: usize = 2;
const k_ra8_npu_fake_word_count: usize = 3;
const k_ra8_npu_fake_word_const: usize = 4;
const k_ra8_npu_fake_word_num: usize = 5;

const k_npu_infer_baud: u32 = 115200;
const k_npu_infer_arena_bytes: usize = 32;
const k_npu_infer_hex_digits: usize = 8;
const k_npu_infer_hex_shift: u5 = 4;
const k_npu_infer_hex_mask: u32 = 0x0F;

const k_npu_infer_region_weights: usize = 0;
const k_npu_infer_region_input: usize = 1;
const k_npu_infer_region_output: usize = 2;
const k_npu_infer_region_used: u8 = 3;

const k_npu_infer_zero_point: i32 = 4;
const k_npu_infer_addk: i32 = 0x10;
const k_npu_infer_seed_mask: i32 = 15;
const k_npu_infer_byte_mask: i32 = 0xFF;

const k_npu_infer_fnv_offset: u32 = 0x811C_9DC5;
const k_npu_infer_fnv_prime: u32 = 0x0100_0193;

const k_infer_scale: f32 = 0.5;
const k_infer_deq_tol: f32 = 0.001;

const Ra8NpuJob = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [k_ra8_npu_region_count]u64 = @splat(0),
};

const Ra8IsrHandler = ?*const fn (?*anyopaque) callconv(.c) void;

extern fn ra8_cgc_init() callconv(.c) u16;
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_isr_init() callconv(.c) u16;
extern fn ra8_isr_register(event: u16, handler: Ra8IsrHandler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn fw_npu_ethosu_available(has_hardware_npu: bool) callconv(.c) i32;
extern fn ra8_npu_init() callconv(.c) u16;
extern fn ra8_npu_read_id(out_id: *u32) callconv(.c) u16;
extern fn ra8_npu_submit(job: *const Ra8NpuJob) callconv(.c) u16;
extern fn ra8_npu_irq_arm() callconv(.c) u16;
extern fn ra8_npu_run() callconv(.c) u16;
extern fn ra8_npu_wait_irq() callconv(.c) u16;
extern fn ra8_npu_irq_handler(ctx: ?*anyopaque) callconv(.c) void;
extern fn ra8_npu_quantize_u8(in_f: [*]const f32, out_u8: [*]u8, count: usize, scale: f32, zp: i32) callconv(.c) u16;
extern fn ra8_npu_dequantize_u8(in_u8: [*]const u8, out_f: [*]f32, count: usize, scale: f32, zp: i32) callconv(.c) u16;

var s_npu_cmd_stream: [k_ra8_npu_fake_word_num]u32 = @splat(0);
var s_npu_weights: [k_npu_infer_arena_bytes]u8 = @splat(0);
var s_infer_input_f: [k_npu_infer_arena_bytes]f32 = @splat(0);
var s_npu_input: [k_npu_infer_arena_bytes]u8 = @splat(0);
var s_npu_output: [k_npu_infer_arena_bytes]u8 = @splat(0);
var s_infer_output_f: [k_npu_infer_arena_bytes]f32 = @splat(0);

pub export var g_npu_infer_pass: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn parkLoop() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    if (ra8_cgc_init() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_npu_infer_baud) != k_ra8_ok) panicHalt();
    if (ra8_isr_init() != k_ra8_ok) panicHalt();
}

fn buildStream() void {
    s_npu_cmd_stream[k_ra8_npu_fake_word_op] = k_ra8_npu_fake_magic | k_ra8_npu_fake_op_addk;
    s_npu_cmd_stream[k_ra8_npu_fake_word_src] = k_npu_infer_region_input;
    s_npu_cmd_stream[k_ra8_npu_fake_word_dst] = k_npu_infer_region_output;
    s_npu_cmd_stream[k_ra8_npu_fake_word_count] = k_npu_infer_arena_bytes;
    s_npu_cmd_stream[k_ra8_npu_fake_word_const] = @bitCast(k_npu_infer_addk);
}

fn prepareInput() u16 {
    for (0..k_npu_infer_arena_bytes) |i| {
        const idx_i32: i32 = @intCast(i);
        s_infer_input_f[i] = k_infer_scale * @as(f32, @floatFromInt(idx_i32 & k_npu_infer_seed_mask));
        s_npu_output[i] = 0;
    }
    return ra8_npu_quantize_u8(&s_infer_input_f, &s_npu_input, k_npu_infer_arena_bytes, k_infer_scale, k_npu_infer_zero_point);
}

fn runJobIrq() u16 {
    var job = Ra8NpuJob{
        .cmd_stream = &s_npu_cmd_stream,
        .cmd_stream_bytes = @sizeOf(@TypeOf(s_npu_cmd_stream)),
        .region_count = k_npu_infer_region_used,
    };
    job.region_base[k_npu_infer_region_weights] = @intFromPtr(&s_npu_weights);
    job.region_base[k_npu_infer_region_input] = @intFromPtr(&s_npu_input);
    job.region_base[k_npu_infer_region_output] = @intFromPtr(&s_npu_output);

    var err = ra8_npu_submit(&job);
    if (err != k_ra8_ok) return err;
    err = ra8_npu_irq_arm();
    if (err != k_ra8_ok) return err;
    err = ra8_npu_run();
    if (err != k_ra8_ok) return err;
    return ra8_npu_wait_irq();
}

fn verify(out_check: *u32) bool {
    var check = k_npu_infer_fnv_offset;
    var ok = true;
    for (0..k_npu_infer_arena_bytes) |i| {
        const idx_i32: i32 = @intCast(i);
        const expect_q = (idx_i32 & k_npu_infer_seed_mask) + k_npu_infer_zero_point;
        const expect_out = (expect_q + k_npu_infer_addk) & k_npu_infer_byte_mask;
        const expect_f = k_infer_scale * @as(f32, @floatFromInt(@as(i32, s_npu_output[i]) - k_npu_infer_zero_point));
        const diff = @abs(s_infer_output_f[i] - expect_f);
        if (@as(i32, s_npu_input[i]) != expect_q) ok = false;
        if (@as(i32, s_npu_output[i]) != expect_out) ok = false;
        if (diff > k_infer_deq_tol) ok = false;
        check = (check ^ s_npu_output[i]) *% k_npu_infer_fnv_prime;
    }
    out_check.* = check;
    return ok;
}

fn writeConsole(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn writeHex32(value: u32) void {
    const k_hex = "0123456789ABCDEF";
    var digits: [k_npu_infer_hex_digits]u8 = @splat(0);
    for (0..k_npu_infer_hex_digits) |i| {
        const shift: u5 = @intCast((k_npu_infer_hex_digits - 1 - i) * k_npu_infer_hex_shift);
        digits[i] = k_hex[(value >> shift) & k_npu_infer_hex_mask];
    }
    writeConsole(&digits);
}

fn emit(id: u32, tflm_ok: bool, run_ok: bool, check: u32, pass: bool) void {
    writeConsole("npu-infer: id=0x");
    writeHex32(id);
    writeConsole(" tflm=");
    writeConsole(if (tflm_ok) "OK" else "FAIL");
    writeConsole(" irq=");
    writeConsole(if (run_ok) "OK" else "FAIL");
    writeConsole(" out=0x");
    writeHex32(check);
    writeConsole(" verdict=");
    writeConsole(if (pass) "PASS" else "FAIL");
    writeConsole("\r\n");
    _ = ra8_board_uart_console_flush();
}

fn execute(out_id: *u32, out_tflm: *bool, out_check: *u32) bool {
    out_id.* = 0;
    out_tflm.* = (fw_npu_ethosu_available(true) == 1);
    out_check.* = 0;
    if (ra8_npu_init() != k_ra8_ok) return false;
    _ = ra8_npu_read_id(out_id);
    if (ra8_isr_register(k_ra8_npu_event_irq, ra8_npu_irq_handler, null, k_ra8_isr_prio_default, null) != k_ra8_ok) {
        return false;
    }
    ra8_isr_globals_enable();
    buildStream();
    if (prepareInput() != k_ra8_ok) return false;
    if (runJobIrq() != k_ra8_ok) return false;
    if (ra8_npu_dequantize_u8(&s_npu_output, &s_infer_output_f, k_npu_infer_arena_bytes, k_infer_scale, k_npu_infer_zero_point) != k_ra8_ok) {
        return false;
    }
    return verify(out_check);
}

pub fn main() void {
    setupOrHalt();
    var id: u32 = 0;
    var tflm: bool = false;
    var check: u32 = 0;
    const run_ok = execute(&id, &tflm, &check);
    const pass = run_ok and tflm and (id != 0);
    @as(*volatile u32, &g_npu_infer_pass).* = if (pass) 1 else 0;
    emit(id, tflm, run_ok, check, pass);
    parkLoop();
}
