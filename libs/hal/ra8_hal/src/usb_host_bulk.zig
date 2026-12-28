//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB host bulk transfers via hw_usb_host_bulk.zig.

const hw = @import("hw_usb_host_bulk.zig");

export fn ra8_usb_host_set_target(speed: u8, dev_addr: u8) u16 {
    return hw.setTarget(speed, dev_addr);
}

export fn ra8_usb_host_pipe_setup(speed: u8, pipe_num: u8, dev_addr: u8, ep_num: u8, device_to_host: bool, max_packet: u16) u16 {
    return hw.pipeSetup(speed, pipe_num, dev_addr, ep_num, device_to_host, max_packet);
}

export fn ra8_usb_host_bulk_out(speed: u8, pipe_num: u8, data: ?[*]const u8, len: u16) u16 {
    return hw.bulkOut(speed, pipe_num, data, len);
}

export fn ra8_usb_host_bulk_in(speed: u8, pipe_num: u8, buf: ?[*]u8, max_len: u16, out_received: ?*u16) u16 {
    return hw.bulkIn(speed, pipe_num, buf, max_len, out_received);
}

export fn ra8_usb_host_line_state(speed: u8) u16 {
    return hw.lineState(speed);
}
