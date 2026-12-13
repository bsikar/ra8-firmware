// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! CPU0 (Cortex-M85 primary core) driver for the low-power hold-page demo.

const k_lowpower_mailbox_addr: usize = 0x22100000;
const k_lowpower_magic: u32 = 0x484F4C44;
const k_lowpower_core_m33: u32 = 1;
const k_m85_park_log_every: u32 = 240;
const k_ra8_ok: u16 = 0;

const LowpowerMailbox = extern struct {
    magic: u32,
    page_num: u32,
    active_core: u32,
    m33_heartbeat: u32,
    sw1_events: u32,
};

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
extern fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) callconv(.c) u16;

fn lowpowerMailbox() *volatile LowpowerMailbox {
    return @ptrFromInt(k_lowpower_mailbox_addr);
}

fn renderPage0(mb: *volatile LowpowerMailbox) void {
    mb.magic = 0;
    mb.page_num = 0;
    mb.active_core = k_lowpower_core_m33;
    mb.m33_heartbeat = 0;
    mb.sw1_events = 0;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.magic = k_lowpower_magic;
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn parkLowPower(mb: *volatile LowpowerMailbox) noreturn {
    var wakes: u32 = 0;
    while (true) {
        asm volatile ("wfi");
        wakes +%= 1;
        if ((wakes % k_m85_park_log_every) == 0) {
            ra8_log_emit_info_val("M85", "parked (WFI); M33 hold heartbeat", mb.m33_heartbeat);
        }
    }
}

fn parkForever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

pub export fn main() callconv(.c) void {
    ra8_log_init();
    ra8_log_emit_info("M85", "==== RA8D2 low-power hold-page demo ====");
    ra8_log_emit_info("M85", "Cortex-M85 primary core online");
    ra8_log_emit_info("M85", "mailbox in shared SRAM at 0x22100000");

    const mb = lowpowerMailbox();
    renderPage0(mb);
    ra8_log_emit_info("M85", "rendered page 0; handing the held page to the M33");

    ra8_log_emit_info("M85", "releasing Cortex-M33 secondary core ...");
    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        parkForever();
    }

    ra8_log_emit_info("M85", "low-power: page handed to M33; M85 parking (clock-gated posture)");
    parkLowPower(mb);
}
