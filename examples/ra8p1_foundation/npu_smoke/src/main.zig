//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 Arm Ethos-U55 NPU foundation smoke: runs a checkable stand-in job.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_npu_region_count: usize = 8;

const k_ra8_npu_fake_magic: u32 = 0x5E55_0000;
const k_ra8_npu_fake_op_addk: u32 = 2;
const k_ra8_npu_fake_word_op: usize = 0;
const k_ra8_npu_fake_word_src: usize = 1;
const k_ra8_npu_fake_word_dst: usize = 2;
const k_ra8_npu_fake_word_count: usize = 3;
const k_ra8_npu_fake_word_const: usize = 4;
const k_ra8_npu_fake_word_num: usize = 5;

const k_npu_smoke_baud: u32 = 115200;
const k_npu_smoke_arena_bytes: usize = 64;
const k_npu_smoke_hex_digits: usize = 8;
const k_npu_smoke_hex_shift: u5 = 4;
const k_npu_smoke_hex_mask: u32 = 0x0F;

const k_npu_smoke_region_weights: usize = 0;
const k_npu_smoke_region_input: usize = 1;
const k_npu_smoke_region_output: usize = 2;
const k_npu_smoke_region_used: u8 = 3;

const k_npu_smoke_addk: u32 = 0x11;
const k_npu_smoke_seed_mul: u32 = 7;
const k_npu_smoke_seed_add: u32 = 3;
const k_npu_smoke_byte_mask: u32 = 0xFF;

const k_npu_smoke_fnv_offset: u32 = 0x811C_9DC5;
const k_npu_smoke_fnv_prime: u32 = 0x0100_0193;

const Ra8NpuJob = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [k_ra8_npu_region_count]u64 = @splat(0),
};

const Ra8NpuStatus = extern struct {
    raw: u32 = 0,
    running: bool = false,
    irq_raised: bool = false,
    cmd_end: bool = false,
    fault: bool = false,
};

extern fn ra8_npu_read_status(out: *Ra8NpuStatus) callconv(.c) u16;
extern fn ethosu_reserve_driver() callconv(.c) ?*anyopaque;
extern fn ethosu_invoke_v3(
    drv: ?*anyopaque,
    custom_data_ptr: ?*const anyopaque,
    custom_data_size: i32,
    base_addr: ?[*]const u64,
    base_addr_size: ?[*]const usize,
    num_base_addr: i32,
    user_arg: ?*anyopaque,
) callconv(.c) i32;
extern fn ethosu_release_driver(drv: ?*anyopaque) callconv(.c) void;

var s_npu_cmd_stream: [k_ra8_npu_fake_word_num]u32 = @splat(0);
var s_npu_weights: [k_npu_smoke_arena_bytes]u8 = @splat(0);
var s_npu_input: [k_npu_smoke_arena_bytes]u8 = @splat(0);
var s_npu_output: [k_npu_smoke_arena_bytes]u8 = @splat(0);

pub export var g_npu_smoke_id: u32 = 0;
pub export var g_npu_smoke_status: u32 = 0;
pub export var g_npu_smoke_check: u32 = 0;
pub export var g_npu_smoke_pass: u32 = 0;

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
    if (hal.abi.ra8_cgc_init() != k_ra8_ok) panicHalt();
    if (board.console.init(k_npu_smoke_baud) != k_ra8_ok) panicHalt();
}

fn buildStream() void {
    s_npu_cmd_stream[k_ra8_npu_fake_word_op] = k_ra8_npu_fake_magic | k_ra8_npu_fake_op_addk;
    s_npu_cmd_stream[k_ra8_npu_fake_word_src] = k_npu_smoke_region_input;
    s_npu_cmd_stream[k_ra8_npu_fake_word_dst] = k_npu_smoke_region_output;
    s_npu_cmd_stream[k_ra8_npu_fake_word_count] = k_npu_smoke_arena_bytes;
    s_npu_cmd_stream[k_ra8_npu_fake_word_const] = k_npu_smoke_addk;
}

fn seedArenas() void {
    for (0..k_npu_smoke_arena_bytes) |i| {
        const idx_u32: u32 = @intCast(i);
        s_npu_input[i] = @intCast(((idx_u32 * k_npu_smoke_seed_mul) + k_npu_smoke_seed_add) & k_npu_smoke_byte_mask);
        s_npu_output[i] = 0;
    }
}

fn runJob() u16 {
    var job = Ra8NpuJob{
        .cmd_stream = &s_npu_cmd_stream,
        .cmd_stream_bytes = @sizeOf(@TypeOf(s_npu_cmd_stream)),
        .region_count = k_npu_smoke_region_used,
    };
    job.region_base[k_npu_smoke_region_weights] = @intFromPtr(&s_npu_weights);
    job.region_base[k_npu_smoke_region_input] = @intFromPtr(&s_npu_input);
    job.region_base[k_npu_smoke_region_output] = @intFromPtr(&s_npu_output);

    var err = hal.abi.ra8_npu_submit(&job);
    if (err != k_ra8_ok) return err;
    err = hal.abi.ra8_npu_run();
    if (err != k_ra8_ok) return err;
    return hal.abi.ra8_npu_wait();
}

fn verify(out_check: *u32) bool {
    var check = k_npu_smoke_fnv_offset;
    var ok = true;
    for (0..k_npu_smoke_arena_bytes) |i| {
        const expected: u8 = @intCast((@as(u32, s_npu_input[i]) + k_npu_smoke_addk) & k_npu_smoke_byte_mask);
        if (s_npu_output[i] != expected) ok = false;
        check = (check ^ s_npu_output[i]) *% k_npu_smoke_fnv_prime;
    }
    out_check.* = check;
    return ok;
}

fn writeConsole(s: []const u8) void {
    _ = board.console.write(s);
}

fn writeHex32(value: u32) void {
    const k_hex = "0123456789ABCDEF";
    var digits: [k_npu_smoke_hex_digits]u8 = @splat(0);
    for (0..k_npu_smoke_hex_digits) |i| {
        const shift: u5 = @intCast((k_npu_smoke_hex_digits - 1 - i) * k_npu_smoke_hex_shift);
        digits[i] = k_hex[(value >> shift) & k_npu_smoke_hex_mask];
    }
    writeConsole(&digits);
}

fn emit(id: u32, run_ok: bool, check: u32, pass: bool) void {
    writeConsole("npu: id=0x");
    writeHex32(id);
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
    var run_ok = false;
    var id: u32 = 0;
    var check: u32 = 0;
    var pass = false;

    if (hal.abi.ra8_npu_init() == k_ra8_ok) {
        _ = hal.abi.ra8_npu_read_id(&id);
        @as(*volatile u32, &g_npu_smoke_id).* = id;
        buildStream();
        seedArenas();
        run_ok = (runJob() == k_ra8_ok);
        var st = Ra8NpuStatus{};
        if (ra8_npu_read_status(&st) == k_ra8_ok) {
            @as(*volatile u32, &g_npu_smoke_status).* = st.raw;
        }
        const matched = verify(&check);
        var ethosu_ok = false;
        if (run_ok and matched) {
            seedArenas();
            if (ethosu_reserve_driver()) |drv| {
                const bases = [_]u64{
                    @intFromPtr(&s_npu_weights),
                    @intFromPtr(&s_npu_input),
                    @intFromPtr(&s_npu_output),
                };
                const rc = ethosu_invoke_v3(
                    drv,
                    &s_npu_cmd_stream,
                    @sizeOf(@TypeOf(s_npu_cmd_stream)),
                    &bases,
                    null,
                    k_npu_smoke_region_used,
                    null,
                );
                ethosu_release_driver(drv);
                var check2: u32 = 0;
                ethosu_ok = (rc == 0) and verify(&check2) and (check2 == check);
            }
        }
        @as(*volatile u32, &g_npu_smoke_check).* = check;
        pass = run_ok and matched and ethosu_ok and (id != 0);
    }

    @as(*volatile u32, &g_npu_smoke_pass).* = if (pass) 1 else 0;
    emit(id, run_ok, check, pass);
    parkLoop();
}
