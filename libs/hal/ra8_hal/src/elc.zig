//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `elc` forwarding to `direct/elc.zig`.

const impl = @import("direct/elc.zig");

export fn ra8_elc_init() u16 {
    return impl.ra8_elc_init();
}

export fn ra8_elc_deinit() u16 {
    return impl.ra8_elc_deinit();
}

export fn ra8_elc_link(elsr_index: u8, event: u16) u16 {
    return impl.ra8_elc_link(elsr_index, event);
}

export fn ra8_elc_unlink(elsr_index: u8) u16 {
    return impl.ra8_elc_unlink(elsr_index);
}

export fn ra8_elc_software_trigger(event_index: u8) u16 {
    return impl.ra8_elc_software_trigger(event_index);
}

export fn ra8_elc_is_enabled(out_enabled: ?*bool) u16 {
    return impl.ra8_elc_is_enabled(out_enabled);
}
