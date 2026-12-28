//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `crc` forwarding to `direct/crc.zig`.

const impl = @import("direct/crc.zig");

export fn ra8_crc_init(poly: u8) u16 {
    return impl.ra8_crc_init(poly);
}

export fn ra8_crc_reset() void {
    impl.ra8_crc_reset();
}

export fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) u16 {
    return impl.ra8_crc_compute(data, len, out_crc);
}

export fn ra8_crc_deinit() u16 {
    return impl.ra8_crc_deinit();
}

export fn ra8_crc_set_poly(poly: u8) u16 {
    return impl.ra8_crc_set_poly(poly);
}

export fn ra8_crc_get_status(out_poly: ?*u8) u16 {
    return impl.ra8_crc_get_status(out_poly);
}

export fn ra8_crc_enter_stop() u16 {
    return impl.ra8_crc_enter_stop();
}

export fn ra8_crc_exit_stop() u16 {
    return impl.ra8_crc_exit_stop();
}
