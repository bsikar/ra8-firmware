//! Non-Secure SysTick guard around NSC calls from ThreadX PSP threads.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const builtin = @import("builtin");

pub const syst_csr_addr: usize = 0xE000_E010;
pub const scb_icsr_addr: usize = 0xE000_ED04;
pub const tickint_mask: u32 = 1 << 1;
const pendstset_mask: u32 = 1 << 26;
const primask_pm: u32 = 1 << 0;

pub fn enter() u32 {
    if (builtin.cpu.arch != .thumb or builtin.os.tag != .freestanding) return 0;

    const syst_csr: *volatile u32 = @ptrFromInt(syst_csr_addr);
    const icsr: *volatile u32 = @ptrFromInt(scb_icsr_addr);

    while (true) {
        var primask: u32 = 0;
        asm volatile (
            \\mrs %[pm], primask
            \\cpsid i
            : [pm] "=r" (primask),
            :
            : .{ .memory = true });
        if ((syst_csr.* & tickint_mask) == 0) {
            asm volatile ("msr primask, %[pm]"
                :
                : [pm] "r" (primask),
                : .{ .memory = true });
            return 0;
        }
        syst_csr.* &= ~tickint_mask;
        asm volatile (
            \\dsb
            \\isb
            ::: .{ .memory = true });
        if ((icsr.* & pendstset_mask) == 0 or (primask & primask_pm) != 0) {
            asm volatile ("msr primask, %[pm]"
                :
                : [pm] "r" (primask),
                : .{ .memory = true });
            return tickint_mask;
        }
        syst_csr.* |= tickint_mask;
        asm volatile (
            \\msr primask, %[pm]
            \\isb
            :
            : [pm] "r" (primask),
            : .{ .memory = true });
    }
}

pub fn exit(saved_tickint: u32) void {
    if (builtin.cpu.arch != .thumb or builtin.os.tag != .freestanding) return;
    if (saved_tickint == 0) return;

    const syst_csr: *volatile u32 = @ptrFromInt(syst_csr_addr);
    var primask: u32 = 0;
    asm volatile (
        \\mrs %[pm], primask
        \\cpsid i
        : [pm] "=r" (primask),
        :
        : .{ .memory = true });
    syst_csr.* |= (saved_tickint & tickint_mask);
    asm volatile (
        \\dsb
        \\isb
        ::: .{ .memory = true });
    asm volatile ("msr primask, %[pm]"
        :
        : [pm] "r" (primask),
        : .{ .memory = true });
}
