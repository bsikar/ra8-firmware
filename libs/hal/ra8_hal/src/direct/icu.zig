//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_icu_* (internal/icu.zig, RA8FW-538). Built as its own object in
//! libra8_hal.a (RA8FW-542) so an image links only the units it calls.

const std = @import("std");
const regs_icu = @import("ra8_regs").icu;
const common = @import("../hal_common.zig");
const icu = @import("../internal/icu.zig");

comptime {
    if (icu.base != regs_icu.ra8_icu_base_addr) @compileError("ICU base mismatch");
    if (icu.off_intselr != regs_icu.ra8_icu_off_intselr) @compileError("ICU INTSELR offset mismatch");
}
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const val_err_null_ptr = common.err_null_ptr;
const ra8_log_emit_info = common.logInfo;
const ra8_log_emit_info_val = common.logInfoVal;
const ra8_log_emit_error = common.logError;

const icu_tag = "ICU";

/// `ra8_err_t ra8_icu_init(void)`.
pub fn ra8_icu_init() u16 {
    ra8_log_emit_info(icu_tag, "ra8_icu_init");
    icu.init(icu.hardware());
    return val_ok;
}

/// `ra8_err_t ra8_icu_configure_irq_pin(uint8_t irq_num, const ra8_icu_irq_cfg_t* cfg)`.
pub fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const icu.Cfg) u16 {
    const config = cfg orelse {
        ra8_log_emit_error(icu_tag, "irq cfg");
        return val_err_null_ptr;
    };
    icu.configureIrqPin(icu.hardware(), irq_num, config.*) catch return val_err_invalid_arg;
    ra8_log_emit_info_val(icu_tag, "irqcr pin", irq_num);
    return val_ok;
}

/// `ra8_err_t ra8_icu_read_irqcr(uint8_t irq_num, uint8_t* out_val)`.
pub fn ra8_icu_read_irqcr(irq_num: u8, out_val: ?*u8) u16 {
    const out = out_val orelse {
        ra8_log_emit_error(icu_tag, "irqcr out");
        return val_err_null_ptr;
    };
    out.* = icu.readIrqcr(icu.hardware(), irq_num) catch return val_err_invalid_arg;
    return val_ok;
}

/// `ra8_err_t ra8_icu_nmi_enable(uint32_t mask)`.
pub fn ra8_icu_nmi_enable(mask: u32) u16 {
    icu.nmiEnable(icu.hardware(), mask);
    return val_ok;
}

/// `ra8_err_t ra8_icu_nmi_disable(uint32_t mask)`.
pub fn ra8_icu_nmi_disable(mask: u32) u16 {
    icu.nmiDisable(icu.hardware(), mask);
    return val_ok;
}

/// `ra8_err_t ra8_icu_nmi_clear(uint32_t mask)`.
pub fn ra8_icu_nmi_clear(mask: u32) u16 {
    icu.nmiClear(icu.hardware(), mask);
    return val_ok;
}

/// `ra8_err_t ra8_icu_nmi_status(uint32_t* out_status)`.
pub fn ra8_icu_nmi_status(out_status: ?*u32) u16 {
    const out = out_status orelse {
        ra8_log_emit_error(icu_tag, "nmi status out");
        return val_err_null_ptr;
    };
    out.* = icu.nmiStatus(icu.hardware());
    return val_ok;
}

/// Return the hardware `COMMON_ICU.INTSELRn` address for `event` (1..1023), or null if out of range.
pub fn intselrAddr(event: u16) ?usize {
    if (event == 0 or event > icu.max_event) return null;
    const reg = regs_icu.ra8_icu_intselr(@intCast(event / 32)) orelse return null;
    return @intFromPtr(reg);
}

/// Delegate ELC/ICU `event` (1..1023) from CPU0 to CPU1 via `COMMON_ICU.INTSELR` (`0x4000_6040`).
pub fn ra8_icu_route_event_to_cpu1(event: u16) u16 {
    icu.routeEventToCpu1(icu.hardware(), event) catch return val_err_invalid_arg;
    ra8_log_emit_info_val(icu_tag, "intselr cpu1", event);
    return val_ok;
}

/// Return ELC/ICU `event` (1..1023) back to CPU0 via `COMMON_ICU.INTSELR` (`0x4000_6040`).
pub fn ra8_icu_route_event_to_cpu0(event: u16) u16 {
    icu.routeEventToCpu0(icu.hardware(), event) catch return val_err_invalid_arg;
    ra8_log_emit_info_val(icu_tag, "intselr cpu0", event);
    return val_ok;
}

/// Query whether ELC/ICU `event` (1..1023) is delegated to CPU1 in `COMMON_ICU.INTSELR`.
pub fn ra8_icu_event_is_routed_to_cpu1(event: u16, out_cpu1: ?*bool) u16 {
    const out = out_cpu1 orelse {
        ra8_log_emit_error(icu_tag, "intselr out");
        return val_err_null_ptr;
    };
    out.* = icu.isEventRoutedToCpu1(icu.hardware(), event) catch return val_err_invalid_arg;
    return val_ok;
}

test "direct ICU INTSELR address and validation" {
    try std.testing.expectEqual(@as(?usize, 0x4000_6040), intselrAddr(0x001));
    try std.testing.expectEqual(@as(?usize, 0x4000_6058), intselrAddr(0x0C1));
    try std.testing.expectEqual(@as(?usize, 0x4000_60A4), intselrAddr(0x339));
    try std.testing.expectEqual(@as(?usize, 0x4000_60BC), intselrAddr(0x3FF));
    try std.testing.expectEqual(@as(?usize, null), intselrAddr(0));
    try std.testing.expectEqual(@as(?usize, null), intselrAddr(1024));

    try std.testing.expectEqual(val_err_invalid_arg, ra8_icu_route_event_to_cpu1(0));
    try std.testing.expectEqual(val_err_invalid_arg, ra8_icu_route_event_to_cpu0(1024));
    try std.testing.expectEqual(val_err_null_ptr, ra8_icu_event_is_routed_to_cpu1(0x0C1, null));
    var flag: bool = false;
    try std.testing.expectEqual(val_err_invalid_arg, ra8_icu_event_is_routed_to_cpu1(0, &flag));
}
