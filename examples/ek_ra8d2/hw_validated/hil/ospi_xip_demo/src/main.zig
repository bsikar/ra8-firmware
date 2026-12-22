// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Octo-SPI CS1 (0x90000000) Thumb-2 XIP validation demo for EK-RA8D2.

const std = @import("std");

const k_baud: u32 = 115200;
const k_ra8_ok_u16: u16 = 0;
const k_ra8_ok_u32: u32 = 0;
const k_xspi_inst: u8 = 0;
const k_xspi_lio_1s1s1s: u16 = 0;
const k_board_led1: u8 = 0;
const k_bringup_led1: u32 = 1;

const k_xip_flash_off: u32 = 0x0020_0000;
const k_xip_win_base: usize = 0x9000_0000;
const k_xip_win_size: u32 = 0x0400_0000;
const k_xip_fn_addr: usize = k_xip_win_base + k_xip_flash_off;
const k_xip_fn_limit: usize = k_xip_fn_addr + 0x1000;
const k_mram_base: usize = 0x0200_0000;
const k_mram_limit: usize = 0x0210_0000;

const k_xip_magic: u32 = 0x5849_5031; // "XIP1"
const k_xip_version: u32 = 1;
const k_xip_code_words: usize = 12;
const k_xip_code_bytes: usize = k_xip_code_words * 2;
const k_xip_image_bytes: usize = k_xip_code_bytes + 16;

const k_xip_seed: u32 = 0x1357_2468;
const k_xip_iters: u32 = 64;

const k_xspi0_base: usize = 0x4026_8000;
const k_off_cmcfg0cs1: usize = 0x020;
const k_off_cmcfg1cs1: usize = 0x024;
const k_off_bmctl0: usize = 0x060;
const k_off_cmctlch0: usize = 0x068;
const k_off_cmctlch1: usize = 0x06C;

// CMCFG0CS1: FFMT=0 (Normal), ADDSIZE=2 (3-byte address in bits [3:2]).
const k_cmcfg0cs1_3byte: u32 = 2 << 2;
// CMCFG1CS1: RDCMD[15:8]=0x03 (1S READ), RDLATE[20:16]=0 dummy cycles.
const k_cmcfg1cs1_read03: u32 = 0x03 << 8;
const k_bmctl0_read_only: u32 = 0x55;

const k_mpu_region_ospi: u8 = 5;
const k_mpu_perm_ro: u8 = 1;
const k_mpu_share_non: u8 = 0;
const k_mpu_attr_normal_wb: u8 = 0;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const MpuRegion = extern struct {
    base: usize = 0,
    size: u32 = 0,
    priv: u8 = 0,
    unpriv: u8 = 0,
    executable: bool = false,
    shareable: u8 = 0,
    attr_idx: u8 = 0,
};

const XipKernelFn = *const fn (seed: u32, iters: u32, out_pc: *u32) callconv(.c) u32;

// Position-independent Thumb-2 kernel (24 bytes):
//   mov r3, pc; str r3, [r2, #0]; nop
//   loop: cmp r1,#0; beq.n done; lsls r3,r0,#3; adds r0,r0,r1;
//         eors r0,r3; adds r0,#29; subs r1,#1; b.n loop
//   done: bx lr
const k_xip_code align(4) = [k_xip_code_words]u16{
    0x467B, 0x6013, 0xBF00, 0x2900,
    0xD005, 0x00C3, 0x1840, 0x4058,
    0x301D, 0x3901, 0xE7F7, 0x4770,
};

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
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
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_board_io_expander_set_octospi_active() callconv(.c) u32;
extern fn ra8_board_xspi_pins_init() callconv(.c) u32;
extern fn ra8_xspi_init(instance: u8, mode: u32) callconv(.c) u16;
extern fn ra8_xspi_flash_read_id(instance: u8, out_id: *u32) callconv(.c) u16;
extern fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) callconv(.c) u16;
extern fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: [*]const u8, len: u32) callconv(.c) u16;
extern fn ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: [*]u8, len: u32) callconv(.c) u16;
extern fn ra8_mpu_apply_boot_map() callconv(.c) u16;
extern fn ra8_mpu_set_region(region: u8, cfg: *const MpuRegion) callconv(.c) u16;
extern fn ra8_mpu_is_enabled() callconv(.c) u8;
extern fn ra8_cache_icache_enable() callconv(.c) void;
extern fn ra8_cache_icache_disable() callconv(.c) void;
extern fn ra8_dwt_cyccnt_enable() callconv(.c) void;
extern fn ra8_dwt_cyccnt_reset() callconv(.c) void;
extern fn ra8_dwt_cyccnt_read() callconv(.c) u32;

const RunReport = struct {
    cold: u32,
    pc: u32,
    mram_cyc: u32,
    xip_off_cyc: u32,
    xip_on_cyc: u32,
};

fn haltForever() noreturn {
    while (true) asm volatile ("wfi");
}

fn emit(s: []const u8) void {
    if (s.len == 0) return;
    _ = ra8_board_uart_console_write(s.ptr, s.len);
}

fn emitHex32(val: u32) void {
    const hex = "0123456789abcdef";
    var buf: [10]u8 = undefined;
    buf[0] = '0';
    buf[1] = 'x';
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        buf[2 + i] = hex[(val >> shift) & 0xF];
    }
    emit(&buf);
}

fn emitU32(val_in: u32) void {
    var buf: [10]u8 = undefined;
    var idx: usize = buf.len;
    var v = val_in;
    if (v == 0) {
        idx -= 1;
        buf[idx] = '0';
    } else {
        while (v != 0) {
            idx -= 1;
            buf[idx] = '0' + @as(u8, @intCast(v % 10));
            v /= 10;
        }
    }
    emit(buf[idx..]);
}

fn failMsg(step: []const u8, code: u32) void {
    emit("ospi_xip: FAIL ");
    emit(step);
    emit(" code=");
    emitHex32(code);
    emit("\r\n");
    _ = ra8_board_uart_console_flush();
}

fn expectedResult(seed: u32, iters: u32) u32 {
    var val = seed;
    var i = iters;
    while (i != 0) : (i -= 1) {
        val = ((val +% i) ^ (val << 3)) +% 29;
    }
    return val;
}

fn buildExpectedImage(out: *[k_xip_image_bytes]u8) void {
    var i: usize = 0;
    while (i < k_xip_code_words) : (i += 1) {
        std.mem.writeInt(u16, out[i * 2 ..][0..2], k_xip_code[i], .little);
    }
    std.mem.writeInt(u32, out[k_xip_code_bytes..][0..4], k_xip_magic, .little);
    std.mem.writeInt(u32, out[k_xip_code_bytes + 4 ..][0..4], k_xip_version, .little);
    std.mem.writeInt(u32, out[k_xip_code_bytes + 8 ..][0..4], k_xip_code_bytes, .little);
    const crc = std.hash.Crc32.hash(out[0 .. k_xip_code_bytes + 12]);
    std.mem.writeInt(u32, out[k_xip_code_bytes + 12 ..][0..4], crc, .little);
}

fn ensureFlashPayload(cold_out: *u32) bool {
    var expected: [k_xip_image_bytes]u8 = undefined;
    var flash_buf: [k_xip_image_bytes]u8 = undefined;
    buildExpectedImage(&expected);

    const r_err = ra8_xspi_flash_read(k_xspi_inst, k_xip_flash_off, &flash_buf, k_xip_image_bytes);
    if (r_err != k_ra8_ok_u16) {
        failMsg("flash_read", r_err);
        return false;
    }
    if (std.mem.eql(u8, &flash_buf, &expected)) {
        cold_out.* = 1;
        return true;
    }
    cold_out.* = 0;

    const e_err = ra8_xspi_flash_erase_sector(k_xspi_inst, k_xip_flash_off);
    if (e_err != k_ra8_ok_u16) {
        failMsg("flash_erase", e_err);
        return false;
    }
    const p_err = ra8_xspi_flash_program(k_xspi_inst, k_xip_flash_off, &expected, k_xip_image_bytes);
    if (p_err != k_ra8_ok_u16) {
        failMsg("flash_program", p_err);
        return false;
    }
    const v_err = ra8_xspi_flash_read(k_xspi_inst, k_xip_flash_off, &flash_buf, k_xip_image_bytes);
    if (v_err != k_ra8_ok_u16 or !std.mem.eql(u8, &flash_buf, &expected)) {
        failMsg("flash_verify", v_err);
        return false;
    }
    return true;
}

fn configureMpuForOspiXip() bool {
    const boot_err = ra8_mpu_apply_boot_map();
    if (boot_err != k_ra8_ok_u16) {
        failMsg("mpu_boot", boot_err);
        return false;
    }
    const region = MpuRegion{
        .base = k_xip_win_base,
        .size = k_xip_win_size,
        .priv = k_mpu_perm_ro,
        .unpriv = k_mpu_perm_ro,
        .executable = true,
        .shareable = k_mpu_share_non,
        .attr_idx = k_mpu_attr_normal_wb,
    };
    const set_err = ra8_mpu_set_region(k_mpu_region_ospi, &region);
    if (set_err != k_ra8_ok_u16) {
        failMsg("mpu_ospi", set_err);
        return false;
    }
    asm volatile ("dsb sy\nisb sy" ::: .{ .memory = true });
    if (ra8_mpu_is_enabled() == 0) {
        failMsg("mpu_enable", 1);
        return false;
    }
    return true;
}

fn enterOspiMemoryMappedRead() bool {
    const cmcfg0: *volatile u32 = @ptrFromInt(k_xspi0_base + k_off_cmcfg0cs1);
    const cmcfg1: *volatile u32 = @ptrFromInt(k_xspi0_base + k_off_cmcfg1cs1);
    const cmctl0: *volatile u32 = @ptrFromInt(k_xspi0_base + k_off_cmctlch0);
    const cmctl1: *volatile u32 = @ptrFromInt(k_xspi0_base + k_off_cmctlch1);
    const bmctl0: *volatile u32 = @ptrFromInt(k_xspi0_base + k_off_bmctl0);

    cmctl0.* = 0;
    cmctl1.* = 0;
    cmcfg0.* = k_cmcfg0cs1_3byte;
    cmcfg1.* = k_cmcfg1cs1_read03;
    bmctl0.* = k_bmctl0_read_only;
    _ = bmctl0.*;
    asm volatile ("dsb sy\nisb sy" ::: .{ .memory = true });

    const first_word = @as(*const volatile u32, @ptrFromInt(k_xip_fn_addr)).*;
    const want_word = @as(u32, k_xip_code[0]) | (@as(u32, k_xip_code[1]) << 16);
    if (first_word != want_word) {
        failMsg("memmap_word0", first_word);
        return false;
    }
    const magic_word = @as(*const volatile u32, @ptrFromInt(k_xip_fn_addr + k_xip_code_bytes)).*;
    if (magic_word != k_xip_magic) {
        failMsg("memmap_magic", magic_word);
        return false;
    }
    return true;
}

fn measureKernel(fn_addr: usize, out_pc: *u32, out_cyc: *u32) u32 {
    const f: XipKernelFn = @ptrFromInt(fn_addr | 1);
    ra8_dwt_cyccnt_reset();
    const res = f(k_xip_seed, k_xip_iters, out_pc);
    out_cyc.* = ra8_dwt_cyccnt_read();
    return res;
}

fn runXipChecks(report: *RunReport) bool {
    const want = expectedResult(k_xip_seed, k_xip_iters);
    var mram_pc: u32 = 0;
    var xip_pc_off: u32 = 0;
    var xip_pc_warm: u32 = 0;
    var xip_pc_on: u32 = 0;

    ra8_cache_icache_disable();
    const mram_res = measureKernel(@intFromPtr(&k_xip_code), &mram_pc, &report.mram_cyc);
    if (mram_res != want or mram_pc < k_mram_base or mram_pc >= k_mram_limit) {
        failMsg("mram_exec", mram_pc);
        return false;
    }

    const xip_res_off = measureKernel(k_xip_fn_addr, &xip_pc_off, &report.xip_off_cyc);
    if (xip_res_off != want or xip_pc_off < k_xip_fn_addr or xip_pc_off >= k_xip_fn_limit) {
        failMsg("xip_icache_off", xip_pc_off);
        return false;
    }

    ra8_cache_icache_enable();
    var fill_cyc: u32 = 0;
    const xip_res_warm = measureKernel(k_xip_fn_addr, &xip_pc_warm, &fill_cyc);
    const xip_res_on = measureKernel(k_xip_fn_addr, &xip_pc_on, &report.xip_on_cyc);
    if (xip_res_warm != want or xip_res_on != want or xip_pc_on != xip_pc_off) {
        failMsg("xip_icache_on", xip_pc_on);
        return false;
    }
    report.pc = xip_pc_on;
    return true;
}

fn initBoardAndOspi() bool {
    const cfg = BringupCfg{ .console_baud = k_baud, .leds_mask = k_bringup_led1 };
    var rates = BringupOut{};
    if (ra8_board_bringup(&cfg, &rates) != k_ra8_ok_u32) return false;
    ra8_dwt_cyccnt_enable();
    _ = ra8_board_io_expander_set_octospi_active();

    const pin_err = ra8_board_xspi_pins_init();
    if (pin_err != k_ra8_ok_u32) {
        failMsg("xspi_pins", pin_err);
        return false;
    }
    const init_err = ra8_xspi_init(k_xspi_inst, k_xspi_lio_1s1s1s);
    if (init_err != k_ra8_ok_u16) {
        failMsg("xspi_init", init_err);
        return false;
    }
    var jedec_id: u32 = 0;
    const id_err = ra8_xspi_flash_read_id(k_xspi_inst, &jedec_id);
    if (id_err != k_ra8_ok_u16 or jedec_id == 0 or jedec_id == 0x00FF_FFFF) {
        failMsg("jedec_id", jedec_id);
        return false;
    }
    return true;
}

fn emitPassBanner(r: *const RunReport) void {
    emit("ospi_xip: pc=");
    emitHex32(r.pc);
    emit(" cold=");
    emitU32(r.cold);
    emit(" icache_off=OK icache_on=OK mram_cyc=");
    emitU32(r.mram_cyc);
    emit(" xip_off_cyc=");
    emitU32(r.xip_off_cyc);
    emit(" xip_on_cyc=");
    emitU32(r.xip_on_cyc);
    emit(" PASS\r\n");
    _ = ra8_board_uart_console_flush();
}

pub fn main() void {
    var report = RunReport{ .cold = 0, .pc = 0, .mram_cyc = 0, .xip_off_cyc = 0, .xip_on_cyc = 0 };
    if (!initBoardAndOspi()) haltForever();
    if (!ensureFlashPayload(&report.cold)) haltForever();
    if (!enterOspiMemoryMappedRead()) haltForever();
    if (!configureMpuForOspiXip()) haltForever();
    if (!runXipChecks(&report)) haltForever();

    emitPassBanner(&report);
    _ = ra8_board_led_toggle(k_board_led1);
    haltForever();
}
