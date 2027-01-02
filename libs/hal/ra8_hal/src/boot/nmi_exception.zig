//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared RA `NMI_Handler` trampoline: latches ICU NMISR without clearing it
//! so the fault cause stays intact for debugger inspection. Parameterized via
//! `regs/device_map.zig` (`+0x6120` on RA8D2/RA8P1; `+0x0120` on RA8E1/RA4T1).
//! [Ring 1 / Boot] {World: S}

const builtin = @import("builtin");
const arch = @import("fw_arch_armv8m");
const ra8_hal = @import("ra8_hal");

const device_map = ra8_hal.regs.device_map;
pub const Ra8Device = device_map.Ra8Device;

/// Resolve the ICU `NMISR` register address for `dev`:
/// - `0x4000_C120` (`0x4000_6000 + 0x6120`) on RA8D2 / RA8P1
/// - `0x4000_6120` (`0x4000_6000 + 0x0120`) on RA8E1 / RA4T1
pub fn nmisrAddrFor(dev: Ra8Device) usize {
    const m = device_map.mapFor(dev);
    return m.icu_base + @as(usize, m.nmisr_off);
}

/// Active MCU `NMISR` address derived from `mcu_variant` build option.
pub const nmisr_addr: usize = nmisrAddrFor(ra8_hal.bus.active_device);
const nmisr: *const volatile u32 = @ptrFromInt(nmisr_addr);

fn nmiReport(frame: ?*const anyopaque) callconv(.c) noreturn {
    arch.exception.ra8_exception_report_nmi(@ptrCast(@alignCast(frame)), nmisr.*);
}

fn nmiHandler() callconv(.naked) noreturn {
    asm volatile (
        \\tst lr, #4
        \\ite eq
        \\mrseq r0, msp
        \\mrsne r0, psp
        \\b internal_ra8_board_nmi_report
    );
}

comptime {
    if (!builtin.is_test) {
        @export(&nmiReport, .{ .name = "internal_ra8_board_nmi_report", .visibility = .hidden });
        @export(&nmiHandler, .{ .name = "NMI_Handler" });
    }
}
