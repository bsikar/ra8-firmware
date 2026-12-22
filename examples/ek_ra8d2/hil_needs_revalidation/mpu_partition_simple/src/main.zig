//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single-region MPU read-only partition demo with fault recovery.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_hw_error: ra8_err_t = 0x204;
const k_ra8_board_bringup_leds_all: u32 = 0x7;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led3: u8 = 2;

const k_ra8_mpu_perm_ro: u8 = 1;
const k_ra8_mpu_share_inner: u8 = 3;
const k_ra8_mpu_attr_idx_0: u8 = 0;

const k_thumb_hi5_shift: u4 = 11;
const k_thumb_hi5_mask: u16 = 0x1F;
const k_thumb2_prefix_11101: u16 = 0x1D;
const k_thumb2_prefix_11110: u16 = 0x1E;
const k_thumb2_prefix_11111: u16 = 0x1F;

const k_mpu_simple_region_size: u32 = 32;
const k_mpu_simple_mair0_word: u32 = 0x000000FF;
const k_mpu_simple_probe_byte: u8 = 0x42;
const k_mpu_simple_period_ms: u32 = 1000;
const k_mpu_simple_baud: u32 = 115200;
const k_mpu_simple_frame_pc_idx: usize = 6;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_mpu_region_t = extern struct {
    base: usize,
    size: u32,
    priv: u8,
    unpriv: u8,
    executable: bool,
    shareable: u8,
    attr_idx: u8,
};
const ra8_mpu_cfg_t = extern struct {
    regions: [*]const ra8_mpu_region_t,
    region_count: u8,
    mair0: u32,
    mair1: u32,
    privdefena: bool,
    hfnmiena: bool,
};

comptime {
    if (@sizeOf(ra8_mpu_region_t) != 16) @compileError("ra8_mpu_region_t");
    if (@sizeOf(ra8_mpu_cfg_t) != 20) @compileError("ra8_mpu_cfg_t");
}

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(msg, len));
}
inline fn ra8_board_led_on(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_mpu_configure(cfg: *const ra8_mpu_cfg_t) callconv(.c) ra8_err_t;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

var s_ro_buffer: [k_mpu_simple_region_size]u8 align(32) = @splat(0);
var s_fault_pending: u8 = 0;

pub export var g_mpu_simple_match: u32 = 0;
pub export var g_mpu_simple_fault_count: u32 = 0;

const s_mpu_simple_banner = "mpu: fault handled, recovered\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{
        .console_baud = k_mpu_simple_baud,
        .leds_mask = k_ra8_board_bringup_leds_all,
    };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn probe() ra8_err_t {
    const p: *volatile u8 = @ptrCast(&s_ro_buffer[0]);
    p.* = k_mpu_simple_probe_byte;
    if (p.* == k_mpu_simple_probe_byte) return k_ra8_ok;
    return k_ra8_err_hw_error;
}

export fn internal_mpu_simple_fault_recover(frame: [*]u32) callconv(.c) void {
    const insn: *const u16 = @ptrFromInt(frame[k_mpu_simple_frame_pc_idx]);
    const first_halfwd = insn.*;
    const hi5: u16 = (first_halfwd >> k_thumb_hi5_shift) & k_thumb_hi5_mask;
    const is_thumb2_32b = (hi5 == k_thumb2_prefix_11101) or (hi5 == k_thumb2_prefix_11110) or (hi5 == k_thumb2_prefix_11111);
    frame[k_mpu_simple_frame_pc_idx] += if (is_thumb2_32b) 4 else 2;

    const fc: *volatile u32 = @ptrCast(&g_mpu_simple_fault_count);
    fc.* += 1;
    const fp: *volatile u8 = @ptrCast(&s_fault_pending);
    fp.* = 1;
}

pub export fn MemManage_Handler() callconv(.naked) void {
    asm volatile (
        \\tst lr, #4
        \\ite eq
        \\mrseq r0, msp
        \\mrsne r0, psp
        \\push {lr}
        \\bl internal_mpu_simple_fault_recover
        \\pop {lr}
        \\bx lr
    );
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    const regions = [_]ra8_mpu_region_t{.{
        .base = @intFromPtr(&s_ro_buffer),
        .size = k_mpu_simple_region_size,
        .priv = k_ra8_mpu_perm_ro,
        .unpriv = k_ra8_mpu_perm_ro,
        .executable = false,
        .shareable = k_ra8_mpu_share_inner,
        .attr_idx = k_ra8_mpu_attr_idx_0,
    }};
    const cfg: ra8_mpu_cfg_t = .{
        .regions = &regions,
        .region_count = 1,
        .mair0 = k_mpu_simple_mair0_word,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };

    if (ra8_mpu_configure(&cfg) != k_ra8_ok) panicHalt();

    if (probe() == k_ra8_ok) {
        _ = ra8_board_led_on(k_ra8_board_led3);
    } else {
        _ = ra8_board_led_on(k_ra8_board_led1);
    }

    while (true) {
        const fp: *volatile u8 = @ptrCast(&s_fault_pending);
        if (fp.* != 0) {
            fp.* = 0;
            _ = ra8_board_uart_console_write(s_mpu_simple_banner.ptr, s_mpu_simple_banner.len);
        }
        const m: *volatile u32 = @ptrCast(&g_mpu_simple_match);
        m.* += 1;
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_mpu_simple_period_ms);
    }
}
