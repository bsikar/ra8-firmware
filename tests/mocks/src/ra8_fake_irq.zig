// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-test interrupt-injection shim implementation.

const c = @import("mocks_src_compat");

export fn ra8_fake_irq_fire(event: c.ra8_elc_event_t) callconv(.c) c.ra8_err_t {
    var slot: u16 = @intCast(c.k_ra8_isr_slot_none);
    const err = c.ra8_isr_lookup_slot(event, &slot);
    if (err != c.k_ra8_ok) {
        return err;
    }
    if (slot == @as(u16, @intCast(c.k_ra8_isr_slot_none))) {
        return c.k_ra8_err_not_found;
    }
    c.ra8_isr_dispatch(slot);
    return c.k_ra8_ok;
}
