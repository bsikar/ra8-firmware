//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ra8_flash runtime state owned by ra8_flash,
//! shared by the flash *_abi.zig units. Declarations only.

const common = @import("hal_common.zig");
const flash = @import("internal/flash.zig");

const Callback = *const fn (?*const anyopaque) void;

/// ra8_flash_runtime_t.
pub const Runtime = extern struct {
    cb: ?Callback = null,
    user_ctx: ?*anyopaque = null,
    initialized: bool = false,
    prefetch_on: bool = false,
    win_low: usize = 0,
    win_high: usize = 0,
};

comptime {
    if (@offsetOf(Runtime, "initialized") != 2 * @sizeOf(usize)) @compileError("ra8_flash_runtime_t layout");
}

pub inline fn ra8_flash_rt_ptr() *Runtime {
    return @ptrCast(@alignCast(&@import("flash.zig").ra8_flash_rt));
}
pub const tag: [:0]const u8 = "FLASH";

/// RA8_VALIDATE_INIT: false (after logging) when ra8_flash_init has not run.
pub fn ready(msg: [:0]const u8) bool {
    if (ra8_flash_rt_ptr().*.initialized) return true;
    common.logError(tag, msg);
    return false;
}

/// RA8_CHECK_NULL_PTR: false (after logging) for a null pointer.
pub fn present(ptr: ?*const anyopaque, msg: [:0]const u8) bool {
    if (ptr != null) return true;
    common.logError(tag, msg);
    return false;
}

pub fn setPrefetch(enable: bool) void {
    @as(*volatile u8, @ptrFromInt(flash.regAddr(flash.off_mrcpfb))).* = if (enable) 1 else 0;
    ra8_flash_rt_ptr().*.prefetch_on = enable;
}

pub fn windowAllows(addr: usize, len: u32) bool {
    return flash.windowAllows(addr, len, ra8_flash_rt_ptr().*.win_low, ra8_flash_rt_ptr().*.win_high);
}
