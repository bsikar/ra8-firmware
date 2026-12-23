//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single-region MPU read-only partition demo with fault recovery.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const mpu = @import("ra8_mpu");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;
const k_ra8_err_hw_error: ra8_err_t = 0x204;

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
    const cfg: board.bringup.Cfg = .{
        .console_baud = k_mpu_simple_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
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
    hal.isr.enableGlobals();

    const regions = [_]mpu.Region{.{
        .base = @intFromPtr(&s_ro_buffer),
        .size = k_mpu_simple_region_size,
        .priv = k_ra8_mpu_perm_ro,
        .unpriv = k_ra8_mpu_perm_ro,
        .executable = false,
        .shareable = k_ra8_mpu_share_inner,
        .attr_idx = k_ra8_mpu_attr_idx_0,
    }};
    const cfg: mpu.Config = .{
        .regions = &regions,
        .region_count = 1,
        .mair0 = k_mpu_simple_mair0_word,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };

    if (mpu.abi.ra8_mpu_configure(&cfg) != k_ra8_ok) panicHalt();

    if (probe() == k_ra8_ok) {
        _ = board.leds.on(board.leds.led3);
    } else {
        _ = board.leds.on(board.leds.led1);
    }

    while (true) {
        const fp: *volatile u8 = @ptrCast(&s_fault_pending);
        if (fp.* != 0) {
            fp.* = 0;
            _ = board.console.write(s_mpu_simple_banner);
        }
        const m: *volatile u32 = @ptrCast(&g_mpu_simple_match);
        m.* += 1;
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(k_mpu_simple_period_ms);
    }
}
