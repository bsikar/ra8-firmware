//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_reset (RA8FW-752). The logic is in
//! internal/reset.zig; this file owns the boot-cause cache and the volatile
//! access at SYSC 0x4001E000 and SCB AIRCR 0xE000ED0C.

const builtin = @import("builtin");
const common = @import("../hal_common.zig");
const rs = @import("../internal/reset.zig");

const tag = "RESET";
const ok = rs.codes.ok;

const Hw = common.FixedMmio(rs.sysc_base);

pub const initialized_slot = common.SharedVar(bool, "__ra8_hal_direct_reset_initialized", false);
pub const cached_cause_slot = common.SharedVar(u8, "__ra8_hal_direct_reset_cached_cause", rs.cause.unknown);
pub const cached_raw_slot = common.SharedVar(rs.Raw, "__ra8_hal_direct_reset_cached_raw", .{});

fn nullOut(msg: [:0]const u8) u16 {
    common.logError(tag, msg);
    return rs.codes.null_ptr;
}

fn refresh() void {
    cached_raw_slot.ptr().* = rs.readRaw(Hw{});
    cached_cause_slot.ptr().* = rs.decode(cached_raw_slot.ptr().*);
}

pub fn ra8_reset_init() u16 {
    refresh();
    initialized_slot.ptr().* = true;
    common.logInfoVal(tag, "boot cause", cached_cause_slot.ptr().*);
    return ok;
}

pub fn ra8_reset_test_only_reset_state() void {
    initialized_slot.ptr().* = false;
    cached_cause_slot.ptr().* = rs.cause.unknown;
    cached_raw_slot.ptr().* = .{};
}

pub fn ra8_reset_get_cause(out: ?*u8) u16 {
    const o = out orelse return nullOut("out must not be nullptr");
    o.* = if (initialized_slot.ptr().*) cached_cause_slot.ptr().* else rs.decode(rs.readRaw(Hw{}));
    return ok;
}

pub fn ra8_reset_get_raw(out: ?*rs.Raw) u16 {
    const o = out orelse return nullOut("out must not be nullptr");
    o.* = if (initialized_slot.ptr().*) cached_raw_slot.ptr().* else rs.readRaw(Hw{});
    return ok;
}

pub fn ra8_reset_clear_cause(mask: u32) u16 {
    rs.clear(Hw{}, mask);
    if (initialized_slot.ptr().*) refresh();
    return ok;
}

pub fn ra8_reset_get_attribution(out: ?*u32) u16 {
    const o = out orelse return nullOut("out must not be nullptr");
    const hw = Hw{};
    o.* = hw.read32(rs.off.rstsar);
    return ok;
}

const on_target = builtin.os.tag == .freestanding;
const host = struct {
    const ra8_hw_wait_for_reset = common.hwWaitForReset;
};

pub fn ra8_reset_software_reset() void {
    common.logInfo(tag, "software reset");
    @as(*volatile u32, @ptrFromInt(rs.aircr_addr)).* = rs.aircr_reset;
    if (comptime on_target) {
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
        while (true) {}
    } else host.ra8_hw_wait_for_reset();
}

pub fn ra8_reset_set_source_mask(source: u8, disable: bool) u16 {
    const loc = rs.sourceLoc(source) orelse {
        common.logError(tag, "set_source_mask: invalid reset source");
        return rs.codes.invalid_arg;
    };
    rs.setSourceMask(Hw{}, loc, disable);
    return ok;
}

pub fn ra8_reset_get_source_mask(source: u8, disabled: ?*bool) u16 {
    const d = disabled orelse return nullOut("disabled must not be nullptr");
    const loc = rs.sourceLoc(source) orelse {
        common.logError(tag, "get_source_mask: invalid reset source");
        return rs.codes.invalid_arg;
    };
    d.* = rs.sourceMasked(Hw{}, loc);
    return ok;
}
