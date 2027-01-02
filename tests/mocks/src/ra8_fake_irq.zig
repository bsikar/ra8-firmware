// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-test interrupt-injection shim implementation.

const err = @import("fw_core").err;
const hal = @import("ra8_hal");

pub const Err = err.Err;
pub const isr_slot_none: u16 = 0xFFFF;

pub fn fire(event: u16) Err {
    var slot: u16 = isr_slot_none;
    const rc = hal.isr.lookupSlot(event, &slot);
    if (rc != err.ok) {
        return rc;
    }
    if (slot == isr_slot_none) {
        return err.not_found;
    }
    hal.isr.dispatch(slot);
    return err.ok;
}

pub const ra8_fake_irq_fire = fire;
