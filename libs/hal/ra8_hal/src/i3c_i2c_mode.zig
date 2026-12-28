//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `i3c_i2c_mode` (kept external symbols only; pure-Zig implementation in `direct/i3c_i2c_mode.zig`).

const impl = @import("direct/i3c_i2c_mode.zig");
const PeripheralCfg = impl.PeripheralCfg;

export fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: ?*bool) u16 {
    return impl.ra8_i3c_scan(channel, addr, out_acked);
}

export fn ra8_i3c_peripheral_open(channel: u8, cfg: ?*const PeripheralCfg) u16 {
    return impl.ra8_i3c_peripheral_open(channel, cfg);
}

export fn ra8_i3c_peripheral_send(channel: u8, data: ?[*]const u8, len: u32) u16 {
    return impl.ra8_i3c_peripheral_send(channel, data, len);
}

export fn ra8_i3c_peripheral_receive(channel: u8, buf: ?[*]u8, len: u32) u16 {
    return impl.ra8_i3c_peripheral_receive(channel, buf, len);
}

export fn ra8_i3c_peripheral_status(channel: u8, out_mask: ?*u8) u16 {
    return impl.ra8_i3c_peripheral_status(channel, out_mask);
}
