//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-side `SecureFault_Handler` trampoline (overrides weak vector alias).
//! [Ring 1 / Boot] {World: S}
//!
//! Built as a standalone object (not in a static archive) so it overrides the
//! vector table's weak alias while still allowing app/board overrides.

/// Picks MSP/PSP from EXC_RETURN[2] and tail-calls `ra8_exception_report(_, 7)`.
fn secureFaultHandler() callconv(.naked) noreturn {
    asm volatile (
        \\tst lr, #4
        \\ite eq
        \\mrseq r0, msp
        \\mrsne r0, psp
        \\movs r1, #7
        \\b ra8_exception_report
    );
}

comptime {
    @export(&secureFaultHandler, .{ .name = "SecureFault_Handler" });
}
