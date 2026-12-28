//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `ipc` (kept external symbols only; pure-Zig implementation in `direct/ipc.zig`).

const options = @import("ra8_hal_options");
const impl = @import("direct/ipc.zig").WithNs(options.periph_ns_alias);
const ipc = @import("internal/ipc.zig");

export fn ra8_ipc_init(cfg: ?*const ipc.Config) u16 {
    return impl.ra8_ipc_init(cfg);
}

export fn ra8_ipc_deinit(channel: u8) u16 {
    return impl.ra8_ipc_deinit(channel);
}

export fn ra8_ipc_channel_for_send(core: u8, pair: u8, out_channel: ?*u8) u16 {
    return impl.ra8_ipc_channel_for_send(core, pair, out_channel);
}

export fn ra8_ipc_channel_for_recv(core: u8, pair: u8, out_channel: ?*u8) u16 {
    return impl.ra8_ipc_channel_for_recv(core, pair, out_channel);
}

export fn ra8_ipc_send_event(channel: u8, event_id: u8) u16 {
    return impl.ra8_ipc_send_event(channel, event_id);
}

export fn ra8_ipc_send_message(channel: u8, message: u32) u16 {
    return impl.ra8_ipc_send_message(channel, message);
}

export fn ra8_ipc_send_message_retry(channel: u8, message: u32, max_retries: u16) u16 {
    return impl.ra8_ipc_send_message_retry(channel, message, max_retries);
}

export fn ra8_ipc_recv_message(channel: u8, out_msg: ?*u32) u16 {
    return impl.ra8_ipc_recv_message(channel, out_msg);
}

export fn ra8_ipc_attach_event_handler(channel: u8, event_id: u8, func: ?ipc.IrqFn, ctx: ?*anyopaque) u16 {
    return impl.ra8_ipc_attach_event_handler(channel, event_id, func, ctx);
}

export fn ra8_ipc_dispatch(channel: u8) void {
    impl.ra8_ipc_dispatch(channel);
}

export fn ra8_ipc_install_isr(unit: u8, priority: u8) u16 {
    return impl.ra8_ipc_install_isr(unit, priority);
}

export fn ra8_ipc_uninstall_isr(unit: u8) u16 {
    return impl.ra8_ipc_uninstall_isr(unit);
}

export fn ra8_ipc_reset_fifo(channel: u8) u16 {
    return impl.ra8_ipc_reset_fifo(channel);
}

export fn ra8_ipc_set_event_mask(channel: u8, mask: u32) u16 {
    return impl.ra8_ipc_set_event_mask(channel, mask);
}

export fn ra8_ipc_clear_event(channel: u8, event_id: u8) u16 {
    return impl.ra8_ipc_clear_event(channel, event_id);
}

export fn ra8_ipc_send_burst(channel: u8, data: ?[*]const u32, count: u32, out_written: ?*u32) u16 {
    return impl.ra8_ipc_send_burst(channel, data, count, out_written);
}

export fn ra8_ipc_recv_message_retry(channel: u8, out_msg: ?*u32, max_retries: u16) u16 {
    return impl.ra8_ipc_recv_message_retry(channel, out_msg, max_retries);
}

export fn ra8_ipc_recv_burst(channel: u8, out_data: ?[*]u32, capacity: u32, out_read: ?*u32) u16 {
    return impl.ra8_ipc_recv_burst(channel, out_data, capacity, out_read);
}

export fn ra8_ipc_get_status(channel: u8, out_sta: ?*u32) u16 {
    return impl.ra8_ipc_get_status(channel, out_sta);
}

export fn ra8_ipc_clear_status(channel: u8, mask: u32) u16 {
    return impl.ra8_ipc_clear_status(channel, mask);
}

export fn ra8_ipc_clear_errors(channel: u8) u16 {
    return impl.ra8_ipc_clear_errors(channel);
}

export fn ra8_ipc_can_send(channel: u8, out_can_send: ?*bool) u16 {
    return impl.ra8_ipc_can_send(channel, out_can_send);
}

export fn ra8_ipc_has_data(channel: u8, out_has_data: ?*bool) u16 {
    return impl.ra8_ipc_has_data(channel, out_has_data);
}

export fn ra8_ipc_get_attribution(channel: u8, out_attr: ?*ipc.Attr) u16 {
    return impl.ra8_ipc_get_attribution(channel, out_attr);
}
