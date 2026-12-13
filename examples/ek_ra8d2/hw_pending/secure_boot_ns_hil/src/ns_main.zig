// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Non-Secure image: liveness beacon gated behind the Secure ECDSA root of trust.

pub export var g_sbns_ns_alive: u32 linksection(".ns_bss") = undefined;

extern var g_ra8_ls_ns_stack_top: u32;
extern var g_ra8_ls_ns_bss_start: u32;
extern var g_ra8_ls_ns_bss_end: u32;

export fn ns_nmi_halt() linksection(".ns_text") callconv(.c) noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub export fn ns_reset_handler() linksection(".ns_text") callconv(.c) noreturn {
    var dst: [*]volatile u32 = @ptrCast(&g_ra8_ls_ns_bss_start);
    const end_addr = @intFromPtr(&g_ra8_ls_ns_bss_end);
    while (@intFromPtr(dst) < end_addr) {
        dst[0] = 0;
        dst += 1;
    }

    const alive: *volatile u32 = &g_sbns_ns_alive;
    while (true) {
        alive.* = alive.* +% 1;
    }
}

export const g_ra8_ns_vector_table: [16]?*const anyopaque align(8) linksection(".ns_vectors") = .{
    @ptrCast(&g_ra8_ls_ns_stack_top),
    @ptrCast(&ns_reset_handler),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    null,
    null,
    null,
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    null,
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
};
