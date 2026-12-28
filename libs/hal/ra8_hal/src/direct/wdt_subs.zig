//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the WDT subscriber table, ra8_wdt_dispatch, ra8_wdt_deinit,
//! the NMI wiring and the sleep-stop calls (RA8FW-890).
//! Same log text and error codes as the C. HUM Ch 27.2.3 "WDTSR" p 1260,
//! Ch 27.2.5 "WDTCSTPR" p 1262, Ch 14.2.14/15 "NMIER"/"NMICLR" pp 542-544.

const common = @import("../hal_common.zig");
const icu = @import("../internal/icu.zig");
const subs = @import("../internal/wdt_subs.zig");

const tag = "WDT";
const err_no_mem: u16 = 0x102;
const err_not_found: u16 = 0x106;

const wdt0_base: usize = 0x4020_2600;
const off_wdtsr: usize = 0x04;
const off_wdtcstpr: usize = 0x08;
const cstpr_slcstp: u8 = 0x80;
const status_all: u16 = 0xC000; // UNDFF bit 14 | REFEF bit 15
const nmier_wdten: u32 = 0x2;

pub const table_slot = common.SharedVar(subs.Table, "__ra8_hal_direct_wdt_subs_table", .{});

fn wdtsr() *volatile u16 {
    return @ptrFromInt(wdt0_base + off_wdtsr);
}

fn wdtcstpr() *volatile u8 {
    return @ptrFromInt(wdt0_base + off_wdtcstpr);
}

pub fn ra8_wdt_attach_handler(func: ?subs.EventFn, ctx: ?*anyopaque) u16 {
    table_slot.ptr().*.attach(func, ctx);
    return common.ok;
}

pub fn ra8_wdt_subscribe(func: ?subs.EventFn, ctx: ?*anyopaque, out_slot: ?*u8) u16 {
    const f = func orelse {
        common.logError(tag, "fn must not be nullptr");
        return common.err_null_ptr;
    };
    const slot = table_slot.ptr().*.subscribe(f, ctx) catch {
        common.logError(tag, "wdt_subscribe table full");
        return err_no_mem;
    };
    if (out_slot) |out| out.* = slot;
    return common.ok;
}

pub fn ra8_wdt_unsubscribe(slot: u8) u16 {
    table_slot.ptr().*.unsubscribe(slot) catch |err| return switch (err) {
        error.BadSlot => common.err_invalid_arg,
        else => err_not_found,
    };
    return common.ok;
}

pub fn ra8_wdt_subscriber_count() u8 {
    return table_slot.ptr().*.count();
}

/// Snapshot the flags, clear them (write-0-to-clear), then notify.
pub fn ra8_wdt_dispatch() void {
    const reg = wdtsr();
    const mask = reg.* & status_all;
    reg.* = reg.* & ~mask;
    table_slot.ptr().*.notify(mask);
}

/// The WDT cannot be disarmed once started; halting it in Sleep is the
/// strongest "off" available.
pub fn ra8_wdt_deinit() u16 {
    wdtcstpr().* = cstpr_slcstp;
    table_slot.ptr().*.clear();
    common.logInfo(tag, "wdt_deinit (sleep-stop set)");
    return common.ok;
}

/// Clear any stale WDT NMI flag before unmasking the source.
pub fn ra8_wdt_install_nmi() u16 {
    icu.nmiClear(icu.hardware(), nmier_wdten);
    icu.nmiEnable(icu.hardware(), nmier_wdten);
    return common.ok;
}

pub fn ra8_wdt_uninstall_nmi() u16 {
    icu.nmiDisable(icu.hardware(), nmier_wdten);
    icu.nmiClear(icu.hardware(), nmier_wdten);
    return common.ok;
}

pub fn ra8_wdt_enter_stop() u16 {
    wdtcstpr().* = cstpr_slcstp;
    return common.ok;
}

pub fn ra8_wdt_exit_stop() u16 {
    wdtcstpr().* = 0;
    return common.ok;
}
