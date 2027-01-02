//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 Event Link Controller (ELC) GPT/AGT link + software trigger test.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const elc_event_gpt0_ovf: u16 = 0x0C1;
const elc_event_agt0_int: u16 = 0x040;
const elc_slot_gpt: u8 = 0;
const elc_slot_agt: u8 = 1;

const elc_mmio = hal.mmio.FixedMmio(hal.regs.elc.ra8_elc_base_addr){};

export var g_elc_pass: u32 = 0;
export var g_elc_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_elc_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("elc_event_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    if (hal.sys.elc.ra8_elc_init() != ok) failHalt("elc_event_fpb_ra8e1: FAIL init\r\n");

    var enabled = false;
    if (hal.sys.elc.ra8_elc_is_enabled(&enabled) != ok or !enabled) {
        failHalt("elc_event_fpb_ra8e1: FAIL not_enabled\r\n");
    }

    if (hal.sys.elc.ra8_elc_link(elc_slot_gpt, elc_event_gpt0_ovf) != ok) {
        failHalt("elc_event_fpb_ra8e1: FAIL link_gpt\r\n");
    }
    if (hal.sys.elc.ra8_elc_link(elc_slot_agt, elc_event_agt0_int) != ok) {
        failHalt("elc_event_fpb_ra8e1: FAIL link_agt\r\n");
    }

    const elsr0 = elc_mmio.read16(hal.regs.elc.ra8_elc_off_elsr0);
    const elsr1 = elc_mmio.read16(hal.regs.elc.ra8_elc_off_elsr0 + 4);
    if ((elsr0 & 0x03FF) != elc_event_gpt0_ovf or (elsr1 & 0x03FF) != elc_event_agt0_int) {
        failHalt("elc_event_fpb_ra8e1: FAIL elsr_mismatch\r\n");
    }

    if (hal.sys.elc.ra8_elc_software_trigger(0) != ok) {
        failHalt("elc_event_fpb_ra8e1: FAIL sw_trigger\r\n");
    }

    if (hal.sys.elc.ra8_elc_unlink(elc_slot_agt) != ok) {
        failHalt("elc_event_fpb_ra8e1: FAIL unlink\r\n");
    }
    const elsr1_after = elc_mmio.read16(hal.regs.elc.ra8_elc_off_elsr0 + 4);
    if ((elsr1_after & 0x03FF) != 0) {
        failHalt("elc_event_fpb_ra8e1: FAIL unlink_verify\r\n");
    }

    const pp: *volatile u32 = &g_elc_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("elc_event_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
