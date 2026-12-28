//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `etha_tas` forwarding to `direct/etha_tas.zig`.

const impl = @import("direct/etha_tas.zig");
const tas = @import("internal/etha_tas.zig");

export fn ra8_etha_tas_ram_reset(p: u8) u16 {
    return impl.ra8_etha_tas_ram_reset(p);
}

export fn ra8_etha_set_tas_schedule(p: u8, queues: ?*const tas.Queues, igs: u8, cycle_ns: u32, start: u64) u16 {
    return impl.ra8_etha_set_tas_schedule(p, queues, igs, cycle_ns, start);
}

export fn ra8_etha_read_tas_entry(p: u8, address: u8, out: ?*tas.Entry) u16 {
    return impl.ra8_etha_read_tas_entry(p, address, out);
}

export fn ra8_etha_enable_tas(p: u8, on: u8) u16 {
    return impl.ra8_etha_enable_tas(p, on);
}
