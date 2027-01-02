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
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const data = @import("vela_conv_int8.zig");

pub const panic = std.debug.no_panic;

const baud: u32 = 115_200;
const arena_bytes: u32 = 1024;
const arena_align: usize = 16;
const tensor_len: usize = 256;
const input_region: usize = 1;
const input_offset: usize = 256;
const output_region: usize = 1;
const output_offset: usize = 0;
const lanes_s32: usize = 4;
const lanes_s8: usize = 16;

const expect_id: u32 = 0x1006_0000;
const expect_cfg: u32 = 0x0000_3008;
const expect_prot: u32 = 0x0000_0001; // Privileged Secure (CPL=1, CSL=0) per RA8FW-2466
const fnv_offset: u32 = 0x811C_9DC5;
const fnv_prime: u32 = 0x0100_0193;
const expect_fnv: u32 = 0x54E8_D0A4;

const inp_step: u32 = 37;
const inp_bias: i32 = 128;
const q8_scale: i32 = 256;
const q8_shift: i32 = -8;
const q8_lo_off: i32 = -128;
const q8_hi_off: i32 = 127;
const i8_min: i32 = -128;
const i8_max: i32 = 127;
const rshift_edge: i32 = -3;
const lshift_edge: i32 = 4;
const sat_pos_in: i32 = 0x0800_0000;
const sat_neg_in: i32 = -0x0800_0001;
const mid_pos_in: i32 = 0x0123_4567;
const mid_neg_in: i32 = -0x0123_4567;
const mid_pos_out: i32 = 0x1234_5670;
const mid_neg_out: i32 = -0x1234_5670;
const tie_pos_hi: i32 = 4;
const tie_pos_lo: i32 = 3;
const tie_neg_hi: i32 = -4;
const tie_neg_lo: i32 = -5;
const w_mul: u32 = 11;
const w_add: u32 = 5;
const w_bias: i32 = 64;
const expect_dot: i32 = 1240;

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

fn ra8_npu_read_config(out_config: *u32) u16 {
    return hal.abi.ra8_npu_read_config(out_config);
}
fn ra8_npu_read_prot(out_prot: *u32) u16 {
    return hal.abi.ra8_npu_read_prot(out_prot);
}
fn ra8_npu_read_qread(out_qread: *u32) u16 {
    return hal.abi.ra8_npu_read_qread(out_qread);
}
fn ra8_npu_read_status(out: *Ra8NpuStatus) u16 {
    return hal.abi.ra8_npu_read_status(out);
}
fn ra8_npu_clear_irq() u16 {
    return hal.abi.ra8_npu_clear_irq();
}
fn ra8_npu_arena_bytes(blob: [*]const u8, blob_bytes: u32, out_bytes: *u32) u16 {
    return hal.abi.ra8_npu_arena_bytes(@ptrCast(blob), blob_bytes, out_bytes);
}
fn ra8_npu_load(blob: [*]const u8, blob_bytes: u32, arena: *const Ra8NpuArena, out_job: *Ra8NpuJob) u16 {
    return hal.abi.ra8_npu_load(@ptrCast(blob), blob_bytes, arena, out_job);
}

var npu_arena: [arena_bytes]u8 align(arena_align) = @splat(0);
var raw_q8_input: [tensor_len]i32 align(arena_align) = @splat(0);
var post_weights: [tensor_len]i8 align(arena_align) = @splat(0);

/// Final verdict (1 = PASS, 0 = FAIL) for external debugger inspection.
pub export var g_npu_mve_e2e_pass: u32 = 0;

var vqrshl_shift_q8: i32 = q8_shift;
var vqrshl_shift_r3: i32 = rshift_edge;
var vqrshl_shift_l4: i32 = lshift_edge;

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
    if (hal.abi.ra8_cgc_init() != core.err.ok) panicHalt();
    if (board.console.init(baud) != core.err.ok) panicHalt();
}

fn clampI8(v: i32) i8 {
    if (v < i8_min) return @intCast(i8_min);
    if (v > i8_max) return @intCast(i8_max);
    return @intCast(v);
}

fn seedQ8AndWeights() void {
    for (0..tensor_len) |i| {
        const idx: u32 = @intCast(i);
        const target: i32 = @as(i32, @intCast((idx * inp_step) & 0xFF)) - inp_bias;
        const frac: i32 = if ((idx & 1) != 0) q8_hi_off else q8_lo_off;
        raw_q8_input[i] = (target * q8_scale) + frac;

        const w: i32 = @as(i32, @intCast(((idx * w_mul) + w_add) & 0x7F)) - w_bias;
        post_weights[i] = @intCast(w);
    }
}

noinline fn verifyVqrshlEdges() bool {
    const r_in align(arena_align) = [lanes_s32]i32{
        tie_pos_hi,
        tie_pos_lo,
        tie_neg_hi,
        tie_neg_lo,
    };
    const l_in align(arena_align) = [lanes_s32]i32{
        sat_pos_in,
        sat_neg_in,
        mid_pos_in,
        mid_neg_in,
    };
    var r_out: [lanes_s32]i32 align(arena_align) = @splat(0);
    var l_out: [lanes_s32]i32 align(arena_align) = @splat(0);

    mveVqrshlS32(&r_in, &r_out, readVolatileI32(&vqrshl_shift_r3));
    mveVqrshlS32(&l_in, &l_out, readVolatileI32(&vqrshl_shift_l4));

    const r_ok = r_out[0] == 1 and r_out[1] == 0 and r_out[2] == 0 and r_out[3] == -1;
    const l_ok = l_out[0] == std.math.maxInt(i32) and
        l_out[1] == std.math.minInt(i32) and
        l_out[2] == mid_pos_out and
        l_out[3] == mid_neg_out;
    return r_ok and l_ok;
}

noinline fn requantizeQ8ToI8(src_q8: [*]const i32, dst_i8: [*]i8) bool {
    const shift = readVolatileI32(&vqrshl_shift_q8);
    var ok = true;
    var i: usize = 0;
    while (i < tensor_len) : (i += lanes_s32) {
        var lanes: [lanes_s32]i32 align(arena_align) = @splat(0);
        mveVqrshlS32(src_q8 + i, &lanes, shift);
        for (0..lanes_s32) |lane| {
            const idx = i + lane;
            const val = clampI8(lanes[lane]);
            const expect: i8 = @intCast(@as(i32, @intCast((@as(u32, @intCast(idx)) * inp_step) & 0xFF)) - inp_bias);
            dst_i8[idx] = val;
            if (val != expect) ok = false;
        }
    }
    return ok;
}

noinline fn mveDotI8(a: [*]const i8, b: [*]const i8) i32 {
    var acc: i32 = 0;
    var i: usize = 0;
    while (i < tensor_len) : (i += lanes_s8) {
        acc = mveVmladavaS8(acc, a + i, b + i);
    }
    return acc;
}

fn scalarDotI8(a: [*]const i8, b: [*]const i8) i32 {
    var acc: i32 = 0;
    for (0..tensor_len) |i| {
        acc += @as(i32, a[i]) * @as(i32, b[i]);
    }
    return acc;
}

fn verifyConvOutput(output: [*]const i8, out_check: *u32) bool {
    var check: u32 = fnv_offset;
    var ok = true;
    for (0..tensor_len) |i| {
        if (output[i] != data.golden_output[i]) {
            ok = false;
        }
        const byte: u8 = @bitCast(output[i]);
        check = (check ^ @as(u32, byte)) *% fnv_prime;
    }
    out_check.* = check;
    return ok and (check == expect_fnv);
}

fn runPipeline(out: *Report) void {
    out.* = .{};
    seedQ8AndWeights();
    const edge_ok = verifyVqrshlEdges();

    if (hal.abi.ra8_npu_init() != core.err.ok) return;

    const id_ok = hal.abi.ra8_npu_read_id(&out.id) == core.err.ok and out.id == expect_id;
    const cfg_ok = ra8_npu_read_config(&out.cfg) == core.err.ok and out.cfg == expect_cfg;
    const prot_ok = ra8_npu_read_prot(&out.prot) == core.err.ok and out.prot == expect_prot;

    var need: u32 = 0;
    if (ra8_npu_arena_bytes(&data.model_bytes, data.model_bytes.len, &need) != core.err.ok or need > arena_bytes) {
        return;
    }

    const arena = Ra8NpuArena{ .base = &npu_arena, .bytes = arena_bytes };
    var job: Ra8NpuJob = .{};
    if (ra8_npu_load(&data.model_bytes, data.model_bytes.len, &arena, &job) != core.err.ok) {
        return;
    }
    if (job.region_count <= input_region) {
        return;
    }

    const input_addr: usize = @intCast(job.region_base[input_region] + input_offset);
    const output_addr: usize = @intCast(job.region_base[output_region] + output_offset);
    const input_tensor: [*]i8 = @ptrFromInt(input_addr);
    const output_tensor: [*]const i8 = @ptrFromInt(output_addr);

    const req_ok = requantizeQ8ToI8(&raw_q8_input, input_tensor);

    var qread_pre: u32 = std.math.maxInt(u32);
    var st_done: Ra8NpuStatus = .{};
    var st_clear: Ra8NpuStatus = .{};
    const sub_ok = hal.abi.ra8_npu_submit(&job) == core.err.ok and
        ra8_npu_read_qread(&qread_pre) == core.err.ok and qread_pre == 0;
    const run_ok = sub_ok and hal.abi.ra8_npu_run() == core.err.ok and hal.abi.ra8_npu_wait() == core.err.ok;
    const post_ok = run_ok and
        ra8_npu_read_status(&st_done) == core.err.ok and
        st_done.cmd_end and !st_done.running and !st_done.fault and
        ra8_npu_read_qread(&out.qread) == core.err.ok and
        out.qread == job.cmd_stream_bytes and
        ra8_npu_clear_irq() == core.err.ok and
        ra8_npu_read_status(&st_clear) == core.err.ok and !st_clear.irq_raised;

    const out_ok = post_ok and verifyConvOutput(output_tensor, &out.check);

    const mve_dot = mveDotI8(output_tensor, &post_weights);
    const ref_dot = scalarDotI8(output_tensor, &post_weights);
    out.dot = @bitCast(mve_dot);
    const dot_ok = mve_dot == ref_dot and mve_dot == expect_dot;

    out.mve_ok = edge_ok and req_ok and dot_ok;
    out.npu_ok = id_ok and cfg_ok and prot_ok and post_ok and out_ok;
    out.pass = out.mve_ok and out.npu_ok;
}

fn consoleWrite(text: []const u8) void {
    _ = board.console.write(text);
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
    _ = board.console.flush();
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
