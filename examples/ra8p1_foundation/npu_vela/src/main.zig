//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 Ethos-U55 .npub container loader end-to-end.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const no_mem: u16 = 258;
const ra8_npu_region_1: usize = 1;
const ra8_npu_region_2: usize = 2;
const ra8_npu_region_count: usize = 8;

const ra8_npu_fake_word_count: usize = 3;
const ra8_npu_fake_word_const: usize = 4;

const npu_vela_baud: u32 = 115200;
const npu_vela_arena: usize = 128;
const npu_vela_word_bytes: usize = 4;
const npu_vela_byte_mask: u32 = 0xFF;
const npu_vela_hex_digits: usize = 8;
const npu_vela_hex_shift: u5 = 4;
const npu_vela_hex_mask: u32 = 0x0F;

const npu_vela_fnv_offset: u32 = 0x811C_9DC5;
const npu_vela_fnv_prime: u32 = 0x0100_0193;

const addk_fake_data = [_]u8{
    0x4E, 0x50, 0x55, 0x31, 0x01, 0x00, 0x00, 0x00, 0xE4, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00,
    0x50, 0x00, 0x00, 0x00, 0x14, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x47, 0x1D, 0x0E, 0x41,
    0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x64, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0xA4, 0x00, 0x00, 0x00,
    0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x55, 0x5E, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00,
    0x11, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x03, 0x0A, 0x11, 0x18, 0x1F, 0x26, 0x2D, 0x34, 0x3B, 0x42, 0x49, 0x50,
    0x57, 0x5E, 0x65, 0x6C, 0x73, 0x7A, 0x81, 0x88, 0x8F, 0x96, 0x9D, 0xA4, 0xAB, 0xB2, 0xB9, 0xC0,
    0xC7, 0xCE, 0xD5, 0xDC, 0xE3, 0xEA, 0xF1, 0xF8, 0xFF, 0x06, 0x0D, 0x14, 0x1B, 0x22, 0x29, 0x30,
    0x37, 0x3E, 0x45, 0x4C, 0x53, 0x5A, 0x61, 0x68, 0x6F, 0x76, 0x7D, 0x84, 0x8B, 0x92, 0x99, 0xA0,
    0xA7, 0xAE, 0xB5, 0xBC,
};

const Ra8NpuJob = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [ra8_npu_region_count]u64 = @splat(0),
};

const Ra8NpuArena = extern struct {
    base: ?[*]u8 = null,
    bytes: u32 = 0,
};

fn ra8_npu_arena_bytes(blob: *const anyopaque, blob_bytes: u32, out_bytes: *u32) u16 {
    return hal.abi.ra8_npu_arena_bytes(blob, blob_bytes, out_bytes);
}
fn ra8_npu_load(blob: *const anyopaque, blob_bytes: u32, arena: *const Ra8NpuArena, out_job: *Ra8NpuJob) u16 {
    return hal.abi.ra8_npu_load(blob, blob_bytes, arena, out_job);
}

var npu_vela_arena_state: [npu_vela_arena]u8 = @splat(0);

pub export var g_npu_vela_id: u32 = 0;
pub export var g_npu_vela_arena_need: u32 = 0;
pub export var g_npu_vela_check: u32 = 0;
pub export var g_npu_vela_pass: u32 = 0;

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
    if (board.console.init(npu_vela_baud) != core.err.ok) panicHalt();
}

fn readCmdWord(stream: *const anyopaque, widx: usize) u32 {
    const bytes: [*]const u8 = @ptrCast(stream);
    const off = widx * npu_vela_word_bytes;
    return std.mem.readInt(u32, bytes[off..][0..4], .little);
}

fn verify(job: *const Ra8NpuJob, out_check: *u32) bool {
    const stream = job.cmd_stream orelse return false;
    const input: [*]const u8 = @ptrFromInt(@as(usize, @intCast(job.region_base[ra8_npu_region_1])));
    const output: [*]const u8 = @ptrFromInt(@as(usize, @intCast(job.region_base[ra8_npu_region_2])));
    const konst = readCmdWord(stream, ra8_npu_fake_word_const);
    const count = readCmdWord(stream, ra8_npu_fake_word_count);
    var check = npu_vela_fnv_offset;
    var ok = true;
    for (0..count) |i| {
        const expected: u8 = @intCast((@as(u32, input[i]) + konst) & npu_vela_byte_mask);
        if (output[i] != expected) ok = false;
        check = (check ^ output[i]) *% npu_vela_fnv_prime;
    }
    out_check.* = check;
    return ok;
}

fn runJob(out_job: *Ra8NpuJob) u16 {
    var need: u32 = 0;
    var err = ra8_npu_arena_bytes(&addk_fake_data, addk_fake_data.len, &need);
    if (err != core.err.ok) return err;
    @as(*volatile u32, &g_npu_vela_arena_need).* = need;
    if (need > npu_vela_arena) return no_mem;
    const arena = Ra8NpuArena{ .base = &npu_vela_arena_state, .bytes = npu_vela_arena };
    err = ra8_npu_load(&addk_fake_data, addk_fake_data.len, &arena, out_job);
    if (err != core.err.ok) return err;
    err = hal.abi.ra8_npu_submit(out_job);
    if (err != core.err.ok) return err;
    err = hal.abi.ra8_npu_run();
    if (err != core.err.ok) return err;
    return hal.abi.ra8_npu_wait();
}

fn writeConsole(s: []const u8) void {
    _ = board.console.write(s);
}

fn writeHex32(value: u32) void {
    const hex = "0123456789ABCDEF";
    var digits: [npu_vela_hex_digits]u8 = @splat(0);
    for (0..npu_vela_hex_digits) |i| {
        const shift: u5 = @intCast((npu_vela_hex_digits - 1 - i) * npu_vela_hex_shift);
        digits[i] = hex[(value >> shift) & npu_vela_hex_mask];
    }
    writeConsole(&digits);
}

fn emit(id: u32, load_ok: bool, run_ok: bool, check: u32, pass: bool) void {
    writeConsole("npu-vela: id=0x");
    writeHex32(id);
    writeConsole(" load=");
    writeConsole(if (load_ok) "OK" else "FAIL");
    writeConsole(" run=");
    writeConsole(if (run_ok) "OK" else "FAIL");
    writeConsole(" out=0x");
    writeHex32(check);
    writeConsole(" verdict=");
    writeConsole(if (pass) "PASS" else "FAIL");
    writeConsole("\r\n");
    _ = board.console.flush();
}

pub fn main() void {
    setupOrHalt();
    var load_ok = false;
    var run_ok = false;
    var id: u32 = 0;
    var check: u32 = 0;
    var pass = false;

    if (hal.abi.ra8_npu_init() == core.err.ok) {
        _ = hal.abi.ra8_npu_read_id(&id);
        @as(*volatile u32, &g_npu_vela_id).* = id;
        var job = Ra8NpuJob{};
        const rc = runJob(&job);
        load_ok = (job.cmd_stream != null);
        run_ok = (rc == core.err.ok);
        const matched = run_ok and load_ok and verify(&job, &check);
        @as(*volatile u32, &g_npu_vela_check).* = check;
        pass = load_ok and run_ok and matched and (id != 0);
    }

    @as(*volatile u32, &g_npu_vela_pass).* = if (pass) 1 else 0;
    emit(id, load_ok, run_ok, check, pass);
    parkLoop();
}
