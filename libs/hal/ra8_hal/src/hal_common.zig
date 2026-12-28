//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared by every ra8_hal unit: `ra8_err_t` status codes (`u16`) and the
//! `ra8_log` entry points. Declarations only, so it adds no code or strings
//! to any object.

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_fail: u16 = 0x101;
pub const k_ra8_err_no_mem: u16 = 0x102;
pub const k_ra8_err_invalid_arg: u16 = 0x103;
pub const k_ra8_err_invalid_size: u16 = 0x105;
pub const k_ra8_err_invalid_state: u16 = 0x104;
pub const k_ra8_err_not_supported: u16 = 0x107;
pub const k_ra8_err_exists: u16 = 0x10C;
pub const k_ra8_err_not_initialized: u16 = 0x10F;
pub const k_ra8_err_hw_init_failed: u16 = 0x201;
pub const k_ra8_err_hw_timeout: u16 = 0x203;
pub const k_ra8_err_hw_error: u16 = 0x204;
pub const k_ra8_err_out_of_range: u16 = 0x208;
pub const k_ra8_err_no_data: u16 = 0x10A;
pub const k_ra8_err_checksum_mismatch: u16 = 0x502;
pub const k_ra8_err_validation_failed: u16 = 0x501;
pub const k_ra8_err_null_ptr: u16 = 0x504;

pub extern fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) void;
pub extern fn ra8_log_emit_warn_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;
pub extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) void;
pub extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;
pub extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void;
pub extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;

pub extern fn ra8_mstp_enable(id: u16) u16;
pub extern fn ra8_mstp_disable(id: u16) u16;

pub inline fn logWarn(tag: [:0]const u8, message: [:0]const u8) void {
    ra8_log_emit_warn(tag.ptr, message.ptr);
}
pub inline fn logWarnVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    ra8_log_emit_warn_val(tag.ptr, message.ptr, value);
}
pub inline fn logInfo(tag: [:0]const u8, message: [:0]const u8) void {
    ra8_log_emit_info(tag.ptr, message.ptr);
}
pub inline fn logInfoVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    ra8_log_emit_info_val(tag.ptr, message.ptr, value);
}
pub inline fn logError(tag: [:0]const u8, message: [:0]const u8) void {
    ra8_log_emit_error(tag.ptr, message.ptr);
}
pub inline fn logErrorVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    ra8_log_emit_error_val(tag.ptr, message.ptr, value);
}

/// True when building host tests/simulators rather than freestanding Arm firmware.
const builtin = @import("builtin");
pub const hosted = builtin.os.tag != .freestanding;
pub const on_arm_target = builtin.os.tag == .freestanding and builtin.cpu.arch.isArm();

pub inline fn irqSave() u32 {
    if (comptime on_arm_target) {
        const saved = asm volatile ("mrs %[r], primask"
            : [r] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return saved;
    }
    return 0;
}

pub inline fn irqRestore(saved: u32) void {
    if (comptime on_arm_target) {
        asm volatile ("msr primask, %[s]"
            :
            : [s] "r" (saved),
            : .{ .memory = true });
    }
}

pub inline fn dsb() void {
    if (comptime on_arm_target) {
        asm volatile ("dsb sy" ::: .{ .memory = true });
    }
}

pub inline fn isb() void {
    if (comptime on_arm_target) {
        asm volatile ("isb" ::: .{ .memory = true });
    }
}

const seam = struct {
    extern fn ra8_fake_mmio_wait_eval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool;
    extern fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;
};

/// Evaluate a bounded MMIO wait poll via `ra8_fake_mmio_wait_eval` off-target,
/// or return `real_cond` directly on freestanding Arm targets.
pub fn waitEval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool {
    return if (hosted) seam.ra8_fake_mmio_wait_eval(reg, iter, real_cond) else real_cond;
}

/// Evaluate a bounded MMIO flag poll via `ra8_fake_mmio_poll` off-target,
/// or return `flag_set` directly on freestanding Arm targets.
pub fn mmioPoll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool {
    return if (hosted) seam.ra8_fake_mmio_poll(reg, iter, flag_set) else flag_set;
}
