//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sample copy-to-run payload that runs a self-test and calls `ra8_dfu_confirm`.
//! Linked once at `k_ra8_dfu_run_base` (`0x22020000`, SRAM), executes a
//! bounded self-test, calls `ra8_dfu_confirm()` only after that self-test
//! passes, and latches the confirm status word and advancing heartbeat in the
//! bootloader-shared probe region (`0x22010000..0x2201000C`) before looping.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_err_validation_failed: u16 = 0x501;
const k_ra8_dfu_run_base: usize = 0x2202_0000;
const k_ra8_wdt0: u32 = 0;

const k_confirm_probe_sentinel: usize = 0x2201_0000;
const k_confirm_probe_counter: usize = 0x2201_0004;
const k_confirm_probe_err: usize = 0x2201_0008;

const k_confirm_sentinel_ok: u32 = 0xC0DF_124D;
const k_confirm_sentinel_fail: u32 = 0xFA11_DEAD;
const k_confirm_scratch_seed: u32 = 0xA55A_5AA5;
const k_confirm_stack_align: u32 = 0x7;

extern var g_ra8_ls_stack_top: u32;
extern var g_payload_sbss: u32;
extern var g_payload_ebss: u32;

extern fn ra8_dfu_confirm() callconv(.c) u16;
extern fn ra8_wdt_refresh_for(which: u32) callconv(.c) u16;

fn payloadZeroBss() void {
    const start: [*]u32 = @ptrCast(&g_payload_sbss);
    const end: [*]const u32 = @ptrCast(&g_payload_ebss);
    const count = (@intFromPtr(end) - @intFromPtr(start)) / @sizeOf(u32);
    for (0..count) |i| {
        start[i] = 0;
    }
}

fn payloadSelfTest() bool {
    const pc_hint = @intFromPtr(&payloadSelfTest);
    if (pc_hint < k_ra8_dfu_run_base) {
        return false;
    }
    const sp_val: u32 = @truncate(@intFromPtr(&pc_hint));
    if ((sp_val & k_confirm_stack_align) != 0) {
        return false;
    }
    var scratch: u32 = undefined;
    const scratch_ptr: *volatile u32 = &scratch;
    scratch_ptr.* = k_confirm_scratch_seed;
    if ((scratch_ptr.* ^ k_confirm_scratch_seed) != 0) {
        return false;
    }
    return true;
}

fn weakLogEmitError(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) void {
    _ = tag;
    _ = message;
}

fn weakLogEmitErrorVal(tag: ?[*:0]const u8, message: ?[*:0]const u8, val: u32) callconv(.c) void {
    _ = tag;
    _ = message;
    _ = val;
}

comptime {
    @export(&weakLogEmitError, .{ .name = "ra8_log_emit_error", .linkage = .weak });
    @export(&weakLogEmitErrorVal, .{ .name = "ra8_log_emit_error_val", .linkage = .weak });
}

pub export fn payload_reset() callconv(.c) noreturn {
    payloadZeroBss();

    const sentinel: *volatile u32 = @ptrFromInt(k_confirm_probe_sentinel);
    const counter: *volatile u32 = @ptrFromInt(k_confirm_probe_counter);
    const err_word: *volatile u32 = @ptrFromInt(k_confirm_probe_err);

    counter.* = 0;
    if (!payloadSelfTest()) {
        err_word.* = k_ra8_err_validation_failed;
        sentinel.* = k_confirm_sentinel_fail;
        while (true) {
            asm volatile ("wfi");
        }
    }

    const confirm_err = ra8_dfu_confirm();
    err_word.* = confirm_err;
    sentinel.* = if (confirm_err == k_ra8_ok) k_confirm_sentinel_ok else k_confirm_sentinel_fail;

    // NASA Rule 2 exemption: terminal leaf payload heartbeat loop; refreshes WDT0
    // if trial watchdog was armed by the bootloader before hand-off.
    while (true) {
        _ = ra8_wdt_refresh_for(k_ra8_wdt0);
        counter.* = counter.* +% 1;
    }
}

/// 2-entry vector table placed at `k_ra8_dfu_run_base`.
export const s_vectors: [2]*const anyopaque linksection(".vectors") = .{
    @ptrCast(&g_ra8_ls_stack_top),
    @ptrCast(&payload_reset),
};
