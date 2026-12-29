//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared RA8 `NMI_Handler` trampoline: latches ICU NMISR without clearing it
//! so the fault cause stays intact for debugger inspection.
//! [Ring 1 / Boot] {World: S}

const arch = @import("fw_arch_armv8m");

const icu_base: usize = 0x4000_6000;
const off_nmisr: usize = 0x6120;
const nmisr: *const volatile u32 = @ptrFromInt(icu_base + off_nmisr);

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
    @export(&nmiReport, .{ .name = "internal_ra8_board_nmi_report", .visibility = .hidden });
    @export(&nmiHandler, .{ .name = "NMI_Handler" });
}
