//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 end-to-end Helium/MVE + Ethos-U55 Vela Conv2D verification.
//! Exercises:
//!  1. Helium/MVE preprocessing & requantization (`vqrshl.s32`): validates T2
//!     scalar saturating rounding shifts across positive saturation and negative
//!     round-half-up edges, then requantizes 256 Q8 input samples to int8.
//!  2. Real Ethos-U55 Vela command-stream inference (`Conv2D`): probes MMIO
//!     (`NPU_ID`, `NPU_CONFIG`, `NPU_PROT`, `QREAD`, `NPU_STATUS`), loads the
//!     distilled `.npub` container, submits, runs, waits, clears IRQ, and
//!     verifies all 256 output bytes against the TFLite-Micro golden.
//!  3. Helium/MVE post-processing (`vmladava.s8`): computes a 256-element
//!     signed int8 dot product over the NPU output activations and checks
//!     bit-exact parity against scalar reference and golden score `1240`.

const std = @import("std");
const data = @import("vela_conv_int8.zig");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;

const k_baud: u32 = 115_200;
const k_arena_bytes: u32 = 1024;
const k_arena_align: usize = 16;
const k_tensor_len: usize = 256;
const k_input_region: usize = 1;
const k_input_offset: usize = 256;
const k_output_region: usize = 1;
const k_output_offset: usize = 0;
const k_lanes_s32: usize = 4;
const k_lanes_s8: usize = 16;

const k_expect_id: u32 = 0x1006_0000;
const k_expect_cfg: u32 = 0x0000_3008;
const k_expect_prot: u32 = 0x0000_0000;
const k_fnv_offset: u32 = 0x811C_9DC5;
const k_fnv_prime: u32 = 0x0100_0193;
const k_expect_fnv: u32 = 0x54E8_D0A4;

const k_inp_step: u32 = 37;
const k_inp_bias: i32 = 128;
const k_q8_scale: i32 = 256;
const k_q8_shift: i32 = -8;
const k_q8_lo_off: i32 = -128;
const k_q8_hi_off: i32 = 127;
const k_i8_min: i32 = -128;
const k_i8_max: i32 = 127;
const k_rshift_edge: i32 = -3;
const k_lshift_edge: i32 = 4;
const k_sat_pos_in: i32 = 0x0800_0000;
const k_sat_neg_in: i32 = -0x0800_0001;
const k_mid_pos_in: i32 = 0x0123_4567;
const k_mid_neg_in: i32 = -0x0123_4567;
const k_mid_pos_out: i32 = 0x1234_5670;
const k_mid_neg_out: i32 = -0x1234_5670;
const k_tie_pos_hi: i32 = 4;
const k_tie_pos_lo: i32 = 3;
const k_tie_neg_hi: i32 = -4;
const k_tie_neg_lo: i32 = -5;
const k_w_mul: u32 = 11;
const k_w_add: u32 = 5;
const k_w_bias: i32 = 64;
const k_expect_dot: i32 = 1240;

const Ra8NpuRegionCount = 8;

const Ra8NpuJob = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [Ra8NpuRegionCount]u64 = @splat(0),
};

const Ra8NpuArena = extern struct {
    base: [*]u8,
    bytes: u32,
};

const Ra8NpuStatus = extern struct {
    raw: u32 = 0,
    running: bool = false,
    irq_raised: bool = false,
    cmd_end: bool = false,
    fault: bool = false,
};

const Report = struct {
    id: u32 = 0,
    cfg: u32 = 0,
    prot: u32 = 0,
    qread: u32 = 0,
    dot: u32 = 0,
    check: u32 = 0,
    mve_ok: bool = false,
    npu_ok: bool = false,
    pass: bool = false,
};

extern fn ra8_cgc_init() callconv(.c) u16;
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data_ptr: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data_ptr: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data_ptr, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_npu_init() callconv(.c) u16;
extern fn ra8_npu_read_id(out_id: *u32) callconv(.c) u16;
extern fn ra8_npu_read_config(out_config: *u32) callconv(.c) u16;
extern fn ra8_npu_read_prot(out_prot: *u32) callconv(.c) u16;
extern fn ra8_npu_read_qread(out_qread: *u32) callconv(.c) u16;
extern fn ra8_npu_read_status(out: *Ra8NpuStatus) callconv(.c) u16;
extern fn ra8_npu_submit(job: *const Ra8NpuJob) callconv(.c) u16;
extern fn ra8_npu_run() callconv(.c) u16;
extern fn ra8_npu_wait() callconv(.c) u16;
extern fn ra8_npu_clear_irq() callconv(.c) u16;
extern fn ra8_npu_arena_bytes(blob: [*]const u8, blob_bytes: u32, out_bytes: *u32) callconv(.c) u16;
extern fn ra8_npu_load(blob: [*]const u8, blob_bytes: u32, arena: *const Ra8NpuArena, out_job: *Ra8NpuJob) callconv(.c) u16;

var s_npu_arena: [k_arena_bytes]u8 align(k_arena_align) = @splat(0);
var s_raw_q8_input: [k_tensor_len]i32 align(k_arena_align) = @splat(0);
var s_post_weights: [k_tensor_len]i8 align(k_arena_align) = @splat(0);

/// Final verdict (1 = PASS, 0 = FAIL) for external debugger inspection.
pub export var g_npu_mve_e2e_pass: u32 = 0;

var s_vqrshl_shift_q8: i32 = k_q8_shift;
var s_vqrshl_shift_r3: i32 = k_rshift_edge;
var s_vqrshl_shift_l4: i32 = k_lshift_edge;

fn readVolatileI32(ptr: *const volatile i32) i32 {
    return ptr.*;
}

noinline fn mveVqrshlS32(src: [*]const i32, dst: [*]i32, shift: i32) void {
    asm volatile (
        \\.inst.w 0xed901f00
        \\.inst.w 0xee3b1ee2
        \\.inst.w 0xed811f00
        :
        : [src] "{r0}" (src),
          [dst] "{r1}" (dst),
          [shift] "{r2}" (shift),
        : .{ .d0 = true, .d1 = true, .memory = true });
}

noinline fn mveVmladavaS8(acc_in: i32, a: [*]const i8, b: [*]const i8) i32 {
    return asm volatile (
        \\.inst.w 0xed911e00
        \\.inst.w 0xed923e00
        \\.inst.w 0xeef00f22
        : [ret] "={r0}" (-> i32),
        : [acc] "{r0}" (acc_in),
          [a] "{r1}" (a),
          [b] "{r2}" (b),
        : .{ .d0 = true, .d1 = true, .d2 = true, .d3 = true, .memory = true });
}

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    if (ra8_cgc_init() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_baud) != k_ra8_ok) panicHalt();
}

fn clampI8(v: i32) i8 {
    if (v < k_i8_min) return @intCast(k_i8_min);
    if (v > k_i8_max) return @intCast(k_i8_max);
    return @intCast(v);
}

fn seedQ8AndWeights() void {
    for (0..k_tensor_len) |i| {
        const idx: u32 = @intCast(i);
        const target: i32 = @as(i32, @intCast((idx * k_inp_step) & 0xFF)) - k_inp_bias;
        const frac: i32 = if ((idx & 1) != 0) k_q8_hi_off else k_q8_lo_off;
        s_raw_q8_input[i] = (target * k_q8_scale) + frac;

        const w: i32 = @as(i32, @intCast(((idx * k_w_mul) + k_w_add) & 0x7F)) - k_w_bias;
        s_post_weights[i] = @intCast(w);
    }
}

noinline fn verifyVqrshlEdges() bool {
    const r_in align(k_arena_align) = [k_lanes_s32]i32{
        k_tie_pos_hi,
        k_tie_pos_lo,
        k_tie_neg_hi,
        k_tie_neg_lo,
    };
    const l_in align(k_arena_align) = [k_lanes_s32]i32{
        k_sat_pos_in,
        k_sat_neg_in,
        k_mid_pos_in,
        k_mid_neg_in,
    };
    var r_out: [k_lanes_s32]i32 align(k_arena_align) = @splat(0);
    var l_out: [k_lanes_s32]i32 align(k_arena_align) = @splat(0);

    mveVqrshlS32(&r_in, &r_out, readVolatileI32(&s_vqrshl_shift_r3));
    mveVqrshlS32(&l_in, &l_out, readVolatileI32(&s_vqrshl_shift_l4));

    const r_ok = r_out[0] == 1 and r_out[1] == 0 and r_out[2] == 0 and r_out[3] == -1;
    const l_ok = l_out[0] == std.math.maxInt(i32) and
        l_out[1] == std.math.minInt(i32) and
        l_out[2] == k_mid_pos_out and
        l_out[3] == k_mid_neg_out;
    return r_ok and l_ok;
}

noinline fn requantizeQ8ToI8(src_q8: [*]const i32, dst_i8: [*]i8) bool {
    const shift = readVolatileI32(&s_vqrshl_shift_q8);
    var ok = true;
    var i: usize = 0;
    while (i < k_tensor_len) : (i += k_lanes_s32) {
        var lanes: [k_lanes_s32]i32 align(k_arena_align) = @splat(0);
        mveVqrshlS32(src_q8 + i, &lanes, shift);
        for (0..k_lanes_s32) |lane| {
            const idx = i + lane;
            const val = clampI8(lanes[lane]);
            const expect: i8 = @intCast(@as(i32, @intCast((@as(u32, @intCast(idx)) * k_inp_step) & 0xFF)) - k_inp_bias);
            dst_i8[idx] = val;
            if (val != expect) ok = false;
        }
    }
    return ok;
}

noinline fn mveDotI8(a: [*]const i8, b: [*]const i8) i32 {
    var acc: i32 = 0;
    var i: usize = 0;
    while (i < k_tensor_len) : (i += k_lanes_s8) {
        acc = mveVmladavaS8(acc, a + i, b + i);
    }
    return acc;
}

fn scalarDotI8(a: [*]const i8, b: [*]const i8) i32 {
    var acc: i32 = 0;
    for (0..k_tensor_len) |i| {
        acc += @as(i32, a[i]) * @as(i32, b[i]);
    }
    return acc;
}

fn verifyConvOutput(output: [*]const i8, out_check: *u32) bool {
    var check: u32 = k_fnv_offset;
    var ok = true;
    for (0..k_tensor_len) |i| {
        if (output[i] != data.golden_output[i]) {
            ok = false;
        }
        const byte: u8 = @bitCast(output[i]);
        check = (check ^ @as(u32, byte)) *% k_fnv_prime;
    }
    out_check.* = check;
    return ok and (check == k_expect_fnv);
}

fn runPipeline(out: *Report) void {
    out.* = .{};
    seedQ8AndWeights();
    const edge_ok = verifyVqrshlEdges();

    if (ra8_npu_init() != k_ra8_ok) return;

    const id_ok = ra8_npu_read_id(&out.id) == k_ra8_ok and out.id == k_expect_id;
    const cfg_ok = ra8_npu_read_config(&out.cfg) == k_ra8_ok and out.cfg == k_expect_cfg;
    const prot_ok = ra8_npu_read_prot(&out.prot) == k_ra8_ok and out.prot == k_expect_prot;

    var need: u32 = 0;
    if (ra8_npu_arena_bytes(&data.model_bytes, data.model_bytes.len, &need) != k_ra8_ok or need > k_arena_bytes) {
        return;
    }

    const arena = Ra8NpuArena{ .base = &s_npu_arena, .bytes = k_arena_bytes };
    var job: Ra8NpuJob = .{};
    if (ra8_npu_load(&data.model_bytes, data.model_bytes.len, &arena, &job) != k_ra8_ok) {
        return;
    }
    if (job.region_count <= k_input_region) {
        return;
    }

    const input_addr: usize = @intCast(job.region_base[k_input_region] + k_input_offset);
    const output_addr: usize = @intCast(job.region_base[k_output_region] + k_output_offset);
    const input_tensor: [*]i8 = @ptrFromInt(input_addr);
    const output_tensor: [*]const i8 = @ptrFromInt(output_addr);

    const req_ok = requantizeQ8ToI8(&s_raw_q8_input, input_tensor);

    var qread_pre: u32 = std.math.maxInt(u32);
    var st_done: Ra8NpuStatus = .{};
    var st_clear: Ra8NpuStatus = .{};
    const sub_ok = ra8_npu_submit(&job) == k_ra8_ok and
        ra8_npu_read_qread(&qread_pre) == k_ra8_ok and qread_pre == 0;
    const run_ok = sub_ok and ra8_npu_run() == k_ra8_ok and ra8_npu_wait() == k_ra8_ok;
    const post_ok = run_ok and
        ra8_npu_read_status(&st_done) == k_ra8_ok and
        st_done.cmd_end and !st_done.running and !st_done.fault and
        ra8_npu_read_qread(&out.qread) == k_ra8_ok and
        out.qread == job.cmd_stream_bytes and
        ra8_npu_clear_irq() == k_ra8_ok and
        ra8_npu_read_status(&st_clear) == k_ra8_ok and !st_clear.irq_raised;

    const out_ok = post_ok and verifyConvOutput(output_tensor, &out.check);

    const mve_dot = mveDotI8(output_tensor, &s_post_weights);
    const ref_dot = scalarDotI8(output_tensor, &s_post_weights);
    out.dot = @bitCast(mve_dot);
    const dot_ok = mve_dot == ref_dot and mve_dot == k_expect_dot;

    out.mve_ok = edge_ok and req_ok and dot_ok;
    out.npu_ok = id_ok and cfg_ok and prot_ok and post_ok and out_ok;
    out.pass = out.mve_ok and out.npu_ok;
}

fn consoleWrite(text: []const u8) void {
    _ = ra8_board_uart_console_write(text.ptr, text.len);
}

fn consoleHex32(value: u32) void {
    const hex = "0123456789ABCDEF";
    var digits: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        digits[i] = hex[(value >> shift) & 0x0F];
    }
    consoleWrite(&digits);
}

fn emitReport(rep: *const Report) void {
    consoleWrite("npu-mve-e2e: id=0x");
    consoleHex32(rep.id);
    consoleWrite(" cfg=0x");
    consoleHex32(rep.cfg);
    consoleWrite(" prot=0x");
    consoleHex32(rep.prot);
    consoleWrite(" qread=0x");
    consoleHex32(rep.qread);
    consoleWrite(" mve=");
    consoleWrite(if (rep.mve_ok) "OK" else "FAIL");
    consoleWrite(" npu=");
    consoleWrite(if (rep.npu_ok) "OK" else "FAIL");
    consoleWrite(" dot=0x");
    consoleHex32(rep.dot);
    consoleWrite(" out=0x");
    consoleHex32(rep.check);
    consoleWrite(" verdict=");
    consoleWrite(if (rep.pass) "PASS" else "FAIL");
    consoleWrite("\r\n");
    _ = ra8_board_uart_console_flush();
}

pub fn main() void {
    setupOrHalt();

    var report: Report = .{};
    runPipeline(&report);

    const pass_ptr: *volatile u32 = &g_npu_mve_e2e_pass;
    pass_ptr.* = if (report.pass) 1 else 0;
    emitReport(&report);

    park();
}
