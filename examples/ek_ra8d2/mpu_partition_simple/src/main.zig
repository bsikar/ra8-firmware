//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single-region MPU read-only partition demo with fault recovery.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const mpu = @import("ra8_mpu");

const Ra8Err = core.err.Err;
const hw_error: Ra8Err = 0x204;

const ra8_mpu_perm_ro: u8 = 1;
const ra8_mpu_share_inner: u8 = 3;
const ra8_mpu_attr_idx_0: u8 = 0;

const thumb_hi5_shift: u4 = 11;
const thumb_hi5_mask: u16 = 0x1F;
const thumb2_prefix_11101: u16 = 0x1D;
const thumb2_prefix_11110: u16 = 0x1E;
const thumb2_prefix_11111: u16 = 0x1F;

const mpu_simple_region_size: u32 = 32;
const mpu_simple_mair0_word: u32 = 0x000000FF;
const mpu_simple_probe_byte: u8 = 0x42;
const mpu_simple_period_ms: u32 = 1000;
const mpu_simple_baud: u32 = 115200;
const mpu_simple_frame_pc_idx: usize = 6;

var ro_buffer: [mpu_simple_region_size]u8 align(32) = @splat(0);
var fault_pending: u8 = 0;

pub export var g_mpu_simple_match: u32 = 0;
pub export var g_mpu_simple_fault_count: u32 = 0;
pub export var g_mpu_simple_mismatch: u32 = 0;

const mpu_simple_banner = "mpu: fault handled, recovered\r\n";
const mpu_simple_fail_banner = "mpu: FAIL write was not faulted\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{
        .console_baud = mpu_simple_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) panicHalt();
}

fn probe() Ra8Err {
    const p: *volatile u8 = @ptrCast(&ro_buffer[0]);
    p.* = mpu_simple_probe_byte;
    if (p.* == mpu_simple_probe_byte) return core.err.ok;
    return hw_error;
}

export fn internal_mpu_simple_fault_recover(frame: [*]u32) callconv(.c) void {
    const insn: *const u16 = @ptrFromInt(frame[mpu_simple_frame_pc_idx]);
    const first_halfwd = insn.*;
    const hi5: u16 = (first_halfwd >> thumb_hi5_shift) & thumb_hi5_mask;
    const is_thumb2_32b = (hi5 == thumb2_prefix_11101) or (hi5 == thumb2_prefix_11110) or (hi5 == thumb2_prefix_11111);
    frame[mpu_simple_frame_pc_idx] += if (is_thumb2_32b) 4 else 2;

    const fc: *volatile u32 = @ptrCast(&g_mpu_simple_fault_count);
    fc.* += 1;
    const fp: *volatile u8 = @ptrCast(&fault_pending);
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
        .base = @intFromPtr(&ro_buffer),
        .size = mpu_simple_region_size,
        .priv = ra8_mpu_perm_ro,
        .unpriv = ra8_mpu_perm_ro,
        .executable = false,
        .shareable = ra8_mpu_share_inner,
        .attr_idx = ra8_mpu_attr_idx_0,
    }};
    const cfg: mpu.Config = .{
        .regions = &regions,
        .region_count = 1,
        .mair0 = mpu_simple_mair0_word,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };

    if (mpu.abi.ra8_mpu_configure(&cfg) != core.err.ok) panicHalt();

    if (probe() == core.err.ok) {
        const mm: *volatile u32 = @ptrCast(&g_mpu_simple_mismatch);
        mm.* +%= 1;
        _ = board.console.write(mpu_simple_fail_banner);
        _ = board.leds.on(board.leds.led3);
    } else {
        _ = board.leds.on(board.leds.led1);
    }

    while (true) {
        const fp: *volatile u8 = @ptrCast(&fault_pending);
        if (fp.* != 0) {
            fp.* = 0;
            _ = board.console.write(mpu_simple_banner);
        }
        const m: *volatile u32 = @ptrCast(&g_mpu_simple_match);
        m.* += 1;
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(mpu_simple_period_ms);
    }
}
