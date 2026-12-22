//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 Ethos-U55 .npub container loader end-to-end.

const std = @import("std");

const k_ra8_ok: u16 = 0;
const k_ra8_err_no_mem: u16 = 258;
const k_ra8_npu_region_1: usize = 1;
const k_ra8_npu_region_2: usize = 2;
const k_ra8_npu_region_count: usize = 8;

const k_ra8_npu_fake_word_count: usize = 3;
const k_ra8_npu_fake_word_const: usize = 4;

const k_npu_vela_baud: u32 = 115200;
const k_npu_vela_arena: usize = 128;
const k_npu_vela_word_bytes: usize = 4;
const k_npu_vela_byte_mask: u32 = 0xFF;
const k_npu_vela_hex_digits: usize = 8;
const k_npu_vela_hex_shift: u5 = 4;
const k_npu_vela_hex_mask: u32 = 0x0F;

const k_npu_vela_fnv_offset: u32 = 0x811C_9DC5;
const k_npu_vela_fnv_prime: u32 = 0x0100_0193;

const s_addk_fake_data = [_]u8{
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
    region_base: [k_ra8_npu_region_count]u64 = @splat(0),
};

const Ra8NpuArena = extern struct {
    base: ?[*]u8 = null,
    bytes: u32 = 0,
};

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
extern fn ra8_npu_init() callconv(.c) u16;
extern fn ra8_npu_read_id(out_id: *u32) callconv(.c) u16;
extern fn ra8_npu_arena_bytes(blob: *const anyopaque, blob_bytes: u32, out_bytes: *u32) callconv(.c) u16;
extern fn ra8_npu_load(blob: *const anyopaque, blob_bytes: u32, arena: *const Ra8NpuArena, out_job: *Ra8NpuJob) callconv(.c) u16;
extern fn ra8_npu_submit(job: *const Ra8NpuJob) callconv(.c) u16;
extern fn ra8_npu_run() callconv(.c) u16;
extern fn ra8_npu_wait() callconv(.c) u16;

var s_npu_vela_arena: [k_npu_vela_arena]u8 = @splat(0);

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
    if (ra8_cgc_init() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_npu_vela_baud) != k_ra8_ok) panicHalt();
}

fn readCmdWord(job: *const Ra8NpuJob, widx: usize) u32 {
    const bytes: [*]const u8 = @ptrCast(job.cmd_stream.?);
    const off = widx * k_npu_vela_word_bytes;
    return std.mem.readInt(u32, bytes[off..][0..4], .little);
}

fn verify(job: *const Ra8NpuJob, out_check: *u32) bool {
    const input: [*]const u8 = @ptrFromInt(@as(usize, @intCast(job.region_base[k_ra8_npu_region_1])));
    const output: [*]const u8 = @ptrFromInt(@as(usize, @intCast(job.region_base[k_ra8_npu_region_2])));
    const konst = readCmdWord(job, k_ra8_npu_fake_word_const);
    const count = readCmdWord(job, k_ra8_npu_fake_word_count);
    var check = k_npu_vela_fnv_offset;
    var ok = true;
    for (0..count) |i| {
        const expected: u8 = @intCast((@as(u32, input[i]) + konst) & k_npu_vela_byte_mask);
        if (output[i] != expected) ok = false;
        check = (check ^ output[i]) *% k_npu_vela_fnv_prime;
    }
    out_check.* = check;
    return ok;
}

fn runJob(out_job: *Ra8NpuJob) u16 {
    var need: u32 = 0;
    var err = ra8_npu_arena_bytes(&s_addk_fake_data, s_addk_fake_data.len, &need);
    if (err != k_ra8_ok) return err;
    @as(*volatile u32, &g_npu_vela_arena_need).* = need;
    if (need > k_npu_vela_arena) return k_ra8_err_no_mem;
    const arena = Ra8NpuArena{ .base = &s_npu_vela_arena, .bytes = k_npu_vela_arena };
    err = ra8_npu_load(&s_addk_fake_data, s_addk_fake_data.len, &arena, out_job);
    if (err != k_ra8_ok) return err;
    err = ra8_npu_submit(out_job);
    if (err != k_ra8_ok) return err;
    err = ra8_npu_run();
    if (err != k_ra8_ok) return err;
    return ra8_npu_wait();
}

fn writeConsole(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn writeHex32(value: u32) void {
    const k_hex = "0123456789ABCDEF";
    var digits: [k_npu_vela_hex_digits]u8 = @splat(0);
    for (0..k_npu_vela_hex_digits) |i| {
        const shift: u5 = @intCast((k_npu_vela_hex_digits - 1 - i) * k_npu_vela_hex_shift);
        digits[i] = k_hex[(value >> shift) & k_npu_vela_hex_mask];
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
    _ = ra8_board_uart_console_flush();
}

pub fn main() void {
    setupOrHalt();
    var load_ok = false;
    var run_ok = false;
    var id: u32 = 0;
    var check: u32 = 0;
    var pass = false;

    if (ra8_npu_init() == k_ra8_ok) {
        _ = ra8_npu_read_id(&id);
        @as(*volatile u32, &g_npu_vela_id).* = id;
        var job = Ra8NpuJob{};
        const rc = runJob(&job);
        load_ok = (job.cmd_stream != null);
        run_ok = (rc == k_ra8_ok);
        const matched = run_ok and load_ok and verify(&job, &check);
        @as(*volatile u32, &g_npu_vela_check).* = check;
        pass = load_ok and run_ok and matched and (id != 0);
    }

    @as(*volatile u32, &g_npu_vela_pass).* = if (pass) 1 else 0;
    emit(id, load_ok, run_ok, check, pass);
    parkLoop();
}
