//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 Ethos-U55 inference runtime smoke: quantize + IRQ + TFLite-micro.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const npu = @import("fw_npu");

const ra8_isr_prio_default: u8 = 8;
const ra8_npu_event_irq: u16 = 0x067;
const ra8_npu_region_count: usize = 8;

const ra8_npu_fake_magic: u32 = 0x5E55_0000;
const ra8_npu_fake_op_addk: u32 = 2;
const ra8_npu_fake_word_op: usize = 0;
const ra8_npu_fake_word_src: usize = 1;
const ra8_npu_fake_word_dst: usize = 2;
const ra8_npu_fake_word_count: usize = 3;
const ra8_npu_fake_word_const: usize = 4;
const ra8_npu_fake_word_num: usize = 5;

const npu_infer_baud: u32 = 115200;
const npu_infer_arena_bytes: usize = 32;
const npu_infer_hex_digits: usize = 8;
const npu_infer_hex_shift: u5 = 4;
const npu_infer_hex_mask: u32 = 0x0F;

const npu_infer_region_weights: usize = 0;
const npu_infer_region_input: usize = 1;
const npu_infer_region_output: usize = 2;
const npu_infer_region_used: u8 = 3;

const npu_infer_zero_point: i32 = 4;
const npu_infer_addk: i32 = 0x10;
const npu_infer_seed_mask: i32 = 15;
const npu_infer_byte_mask: i32 = 0xFF;

const npu_infer_fnv_offset: u32 = 0x811C_9DC5;
const npu_infer_fnv_prime: u32 = 0x0100_0193;

const infer_scale: f32 = 0.5;
const infer_deq_tol: f32 = 0.001;

const Ra8NpuJob = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [ra8_npu_region_count]u64 = @splat(0),
};

fn ra8_npu_irq_arm() u16 {
    return hal.abi.ra8_npu_irq_arm();
}
fn ra8_npu_wait_irq() u16 {
    return hal.abi.ra8_npu_wait_irq();
}
fn ra8_npu_irq_handler(ctx: ?*anyopaque) callconv(.c) void {
    hal.abi.ra8_npu_irq_handler(ctx);
}
fn ra8_npu_quantize_u8(in_f: [*]const f32, out_u8: [*]u8, count: usize, scale: f32, zp: i32) u16 {
    return hal.abi.ra8_npu_quantize_u8(@ptrCast(in_f), @ptrCast(out_u8), count, scale, zp);
}
fn ra8_npu_dequantize_u8(in_u8: [*]const u8, out_f: [*]f32, count: usize, scale: f32, zp: i32) u16 {
    return hal.abi.ra8_npu_dequantize_u8(@ptrCast(in_u8), @ptrCast(out_f), count, scale, zp);
}

var npu_cmd_stream: [ra8_npu_fake_word_num]u32 = @splat(0);
var npu_weights: [npu_infer_arena_bytes]u8 = @splat(0);
var infer_input_f: [npu_infer_arena_bytes]f32 = @splat(0);
var npu_input: [npu_infer_arena_bytes]u8 = @splat(0);
var npu_output: [npu_infer_arena_bytes]u8 = @splat(0);
var infer_output_f: [npu_infer_arena_bytes]f32 = @splat(0);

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
    if (hal.abi.ra8_cgc_init() != core.err.ok) panicHalt();
    if (board.console.init(npu_infer_baud) != core.err.ok) panicHalt();
    if (hal.isr.init() != core.err.ok) panicHalt();
}

fn buildStream() void {
    npu_cmd_stream[ra8_npu_fake_word_op] = ra8_npu_fake_magic | ra8_npu_fake_op_addk;
    npu_cmd_stream[ra8_npu_fake_word_src] = npu_infer_region_input;
    npu_cmd_stream[ra8_npu_fake_word_dst] = npu_infer_region_output;
    npu_cmd_stream[ra8_npu_fake_word_count] = npu_infer_arena_bytes;
    npu_cmd_stream[ra8_npu_fake_word_const] = @bitCast(npu_infer_addk);
}

fn prepareInput() u16 {
    for (0..npu_infer_arena_bytes) |i| {
        const idx_i32: i32 = @intCast(i);
        infer_input_f[i] = infer_scale * @as(f32, @floatFromInt(idx_i32 & npu_infer_seed_mask));
        npu_output[i] = 0;
    }
    return ra8_npu_quantize_u8(&infer_input_f, &npu_input, npu_infer_arena_bytes, infer_scale, npu_infer_zero_point);
}

fn runJobIrq() u16 {
    var job = Ra8NpuJob{
        .cmd_stream = &npu_cmd_stream,
        .cmd_stream_bytes = @sizeOf(@TypeOf(npu_cmd_stream)),
        .region_count = npu_infer_region_used,
    };
    job.region_base[npu_infer_region_weights] = @intFromPtr(&npu_weights);
    job.region_base[npu_infer_region_input] = @intFromPtr(&npu_input);
    job.region_base[npu_infer_region_output] = @intFromPtr(&npu_output);

    var err = hal.abi.ra8_npu_submit(&job);
    if (err != core.err.ok) return err;
    err = ra8_npu_irq_arm();
    if (err != core.err.ok) return err;
    err = hal.abi.ra8_npu_run();
    if (err != core.err.ok) return err;
    return ra8_npu_wait_irq();
}

fn verify(out_check: *u32) bool {
    var check = npu_infer_fnv_offset;
    var ok = true;
    for (0..npu_infer_arena_bytes) |i| {
        const idx_i32: i32 = @intCast(i);
        const expect_q = (idx_i32 & npu_infer_seed_mask) + npu_infer_zero_point;
        const expect_out = (expect_q + npu_infer_addk) & npu_infer_byte_mask;
        const expect_f = infer_scale * @as(f32, @floatFromInt(@as(i32, npu_output[i]) - npu_infer_zero_point));
        const diff = @abs(infer_output_f[i] - expect_f);
        if (@as(i32, npu_input[i]) != expect_q) ok = false;
        if (@as(i32, npu_output[i]) != expect_out) ok = false;
        if (diff > infer_deq_tol) ok = false;
        check = (check ^ npu_output[i]) *% npu_infer_fnv_prime;
    }
    out_check.* = check;
    return ok;
}

fn writeConsole(s: []const u8) void {
    _ = board.console.write(s);
}

fn writeHex32(value: u32) void {
    const hex = "0123456789ABCDEF";
    var digits: [npu_infer_hex_digits]u8 = @splat(0);
    for (0..npu_infer_hex_digits) |i| {
        const shift: u5 = @intCast((npu_infer_hex_digits - 1 - i) * npu_infer_hex_shift);
        digits[i] = hex[(value >> shift) & npu_infer_hex_mask];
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
    _ = board.console.flush();
}

fn execute(out_id: *u32, out_tflm: *bool, out_check: *u32) bool {
    out_id.* = 0;
    out_tflm.* = npu.ethosuAvailable(true);
    out_check.* = 0;
    if (hal.abi.ra8_npu_init() != core.err.ok) return false;
    _ = hal.abi.ra8_npu_read_id(out_id);
    if (hal.isr.register(ra8_npu_event_irq, @ptrCast(&ra8_npu_irq_handler), null, ra8_isr_prio_default, null) != core.err.ok) {
        return false;
    }
    hal.isr.enableGlobals();
    buildStream();
    if (prepareInput() != core.err.ok) return false;
    if (runJobIrq() != core.err.ok) return false;
    if (ra8_npu_dequantize_u8(&npu_output, &infer_output_f, npu_infer_arena_bytes, infer_scale, npu_infer_zero_point) != core.err.ok) {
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
