// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! ra8_io fabric over a fenced upper Code-MRAM scratch window.

const board = @import("ra8_board");
const core = @import("fw_core");
const io = @import("ra8_io");
const hal = @import("ra8_hal");

const k_ra8_flash_code_start: usize = 0x02000000;
const k_ra8_flash_code_size: usize = 0x00100000;
const k_ra8_mram_block_size_bytes: usize = 32;
const k_ra8_io_mram_scratch_start: usize = 0x02080000;
const k_demo_mram_window_bytes: usize = 0x00004000;
const k_demo_mram_base: usize = (k_ra8_flash_code_start + k_ra8_flash_code_size) - k_demo_mram_window_bytes;

const k_demo_uart_baud: u32 = 115200;
const k_demo_disk_blocks: u32 = 32;
const k_demo_test_lba: u32 = 0;
const k_demo_block_count: u32 = 1;
const k_demo_payload: usize = 512;
const k_demo_seed_mul_a: u32 = 5;
const k_demo_seed_add_a: u32 = 3;
const k_demo_seed_mul_b: u32 = 11;
const k_demo_seed_add_b: u32 = 0x5A;
const k_demo_mrcfreq_mhz: u16 = 250;
const k_demo_mrefreq_mhz: u8 = 125;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 260;
const k_ra8_err_out_of_range: u16 = 520;
const k_ra8_err_checksum_mismatch: u16 = 1282;
const k_ra8_io_erase_value_ones: u8 = 255;

comptime {
    if (k_demo_mram_base < k_ra8_io_mram_scratch_start) @compileError("scratch base too low");
    if ((k_demo_mram_base + k_demo_mram_window_bytes) > (k_ra8_flash_code_start + k_ra8_flash_code_size)) {
        @compileError("scratch exceeds Code MRAM");
    }
    if ((k_demo_mram_base % k_ra8_mram_block_size_bytes) != 0) @compileError("scratch base not 32-byte aligned");
    if ((k_demo_disk_blocks * k_demo_payload) != k_demo_mram_window_bytes) {
        @compileError("disk block count mismatch");
    }
}

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

const IoBlockdev = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const IoBlockdevMramState = extern struct {
    base: usize = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

extern const g_ra8_ls_etext: u8;
extern const g_ra8_ls_sdata: u8;
extern const g_ra8_ls_edata: u8;
extern const g_ra8_ls_sidata: u8;

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_console_stream(out: *IoStream) u16 {
    return board.console_stream.open(@ptrCast(@alignCast(out)));
}
const ra8_board_uart_console_flush = board.console.flush;
inline fn ra8_io_log_attach(s: *IoStream) u16 {
    return io.abi.ra8_io_log_attach(@ptrCast(@alignCast(s)));
}
inline fn ra8_io_stream_puts(s: *IoStream, str: [:0]const u8) u16 {
    return io.abi.ra8_io_stream_puts(@ptrCast(@alignCast(s)), str.ptr);
}
const ra8_flash_init = hal.abi.ra8_flash_init;
const ra8_flash_set_window = hal.abi.ra8_flash_set_window;
inline fn ra8_io_blockdev_mram_init(bd: *IoBlockdev, state: *IoBlockdevMramState, base_addr: usize, block_count: u32, read_only: bool) u16 {
    return io.abi.ra8_io_blockdev_mram_init(@ptrCast(@alignCast(bd)), state, base_addr, block_count, read_only);
}
inline fn ra8_io_blockdev_read(bd: *const IoBlockdev, lba: u32, count: u32, buf: [*]u8) u16 {
    return io.abi.ra8_io_blockdev_read(@ptrCast(@alignCast(bd)), lba, count, buf);
}
inline fn ra8_io_blockdev_write(bd: *const IoBlockdev, lba: u32, count: u32, buf: [*]const u8) u16 {
    return io.abi.ra8_io_blockdev_write(@ptrCast(@alignCast(bd)), lba, count, buf);
}
inline fn ra8_io_blockdev_erase(bd: *const IoBlockdev, lba: u32, count: u32) u16 {
    return io.abi.ra8_io_blockdev_erase(@ptrCast(@alignCast(bd)), lba, count);
}

var s_bd: IoBlockdev = .{};
var s_mstate: IoBlockdevMramState = .{};
var s_uart: IoStream = .{};

fn demoPrint(msg: [:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, msg);
}

fn demoSetupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_demo_uart_baud };
    var bringup_out = BringupOut{};
    if ((ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) or
        (ra8_board_console_stream(&s_uart) != k_ra8_ok))
    {
        while (true) {}
    }
}

fn demoVerifyScratchFence() u16 {
    const etext_addr = @intFromPtr(&g_ra8_ls_etext);
    const sdata_addr = @intFromPtr(&g_ra8_ls_sdata);
    const edata_addr = @intFromPtr(&g_ra8_ls_edata);
    if (edata_addr < sdata_addr) return k_ra8_err_invalid_state;
    const idata_end = @intFromPtr(&g_ra8_ls_sidata) + (edata_addr - sdata_addr);
    const image_end = @max(idata_end, etext_addr);
    if (k_demo_mram_base < image_end) return k_ra8_err_out_of_range;
    return k_ra8_ok;
}

fn demoOpen() u16 {
    var err = demoVerifyScratchFence();
    if (err != k_ra8_ok) return err;
    const fcfg = FlashCfg{
        .mrcfreq_mhz = k_demo_mrcfreq_mhz,
        .mrefreq_mhz = k_demo_mrefreq_mhz,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
    err = ra8_flash_init(&fcfg);
    if (err != k_ra8_ok) return err;
    err = ra8_flash_set_window(k_demo_mram_base, k_demo_mram_base + k_demo_mram_window_bytes);
    if (err != k_ra8_ok) return err;
    return ra8_io_blockdev_mram_init(&s_bd, &s_mstate, k_demo_mram_base, k_demo_disk_blocks, false);
}

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (x != y) return false;
    }
    return true;
}

fn demoPass(seed_mul: u32, seed_add: u32) u16 {
    var err = ra8_io_blockdev_erase(&s_bd, k_demo_test_lba, k_demo_block_count);
    if (err != k_ra8_ok) return err;
    var got: [k_demo_payload]u8 = @splat(0);
    err = ra8_io_blockdev_read(&s_bd, k_demo_test_lba, k_demo_block_count, &got);
    if (err != k_ra8_ok) return err;
    for (got) |b| {
        if (b != k_ra8_io_erase_value_ones) return k_ra8_err_checksum_mismatch;
    }
    var data: [k_demo_payload]u8 = @splat(0);
    for (0..k_demo_payload) |i| {
        data[i] = @truncate((@as(u32, @intCast(i)) *% seed_mul) +% seed_add);
    }
    err = ra8_io_blockdev_write(&s_bd, k_demo_test_lba, k_demo_block_count, &data);
    if (err != k_ra8_ok) return err;
    err = ra8_io_blockdev_read(&s_bd, k_demo_test_lba, k_demo_block_count, &got);
    if (err != k_ra8_ok) return err;
    if (!bytesEqual(&got, &data)) return k_ra8_err_checksum_mismatch;
    return k_ra8_ok;
}

fn demoRoundtrip() u16 {
    const err = demoPass(k_demo_seed_mul_a, k_demo_seed_add_a);
    if (err != k_ra8_ok) return err;
    return demoPass(k_demo_seed_mul_b, k_demo_seed_add_b);
}

pub fn main() void {
    ra8_log_init();
    demoSetupOrHalt();
    _ = ra8_io_log_attach(&s_uart);
    demoPrint("ra8_io_mram_demo: boot\r\n");

    var e = demoOpen();
    if (e == k_ra8_ok) e = demoRoundtrip();
    if (e == k_ra8_ok) {
        demoPrint("ra8_io_mram_demo: 512-byte block erase/program/read on Code MRAM PASS\r\n");
    } else {
        demoPrint("ra8_io_mram_demo: FAIL\r\n");
    }
    _ = ra8_board_uart_console_flush();
    while (true) {}
}
