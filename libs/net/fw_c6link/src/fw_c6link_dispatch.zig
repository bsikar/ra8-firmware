//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Frame dispatcher: hands one classified frame in `link.rx` to its consumer
//! according to `rx_route.routeFor`.

const std = @import("std");
const rx_route = @import("internal/rx_route.zig");
const frame = @import("internal/frame.zig");
const consume_mod = @import("fw_c6link_consume.zig");
const emit_mod = @import("fw_c6link_emit.zig");
pub const header = @import("c6link_c.zig");

const c = header.c;

fn bump(link: *c.Link, comptime field: []const u8) void {
    if (link.stats) |stats| @field(stats.*, field) +%= 1;
}

/// Route `view` in `link.rx`. True only when an RPC response satisfied the
/// wait slot and the pump should stop early.
pub fn dispatch(link: *c.Link, view: header.RxView) bool {
    if (@as(usize, view.offset) + view.len > frame.Frame.bytes) return false;
    const payload = link.rx[view.offset..][0..view.len];

    switch (rx_route.routeFor(view.if_type)) {
        .rpc => return consume_mod.consume(link, payload),
        .ethernet => {
            bump(link, "eth_in");
            if (link.rx_cb) |deliver| deliver(link.cb_ctx, payload.ptr, view.len);
        },
        .hci => {
            if (link.hci_rx_cb) |deliver| deliver(link.hci_ctx, payload.ptr, view.len);
        },
        .priv => {
            if (frame.isPrivInitPayload(payload)) {
                var ev = std.mem.zeroes(c.Event);
                ev.kind = c.k_ra8_c6link_event_boot;
                emit_mod.emit(link, &ev);
            } else {
                bump(link, "unrouted");
            }
        },
        .counted => bump(link, "unrouted"),
    }
    return false;
}

/// `priv_c6link_dispatch`: route the frame `view` describes in `link.rx`.
pub export fn priv_c6link_dispatch(link: ?*c.Link, view: ?*const header.RxView) callconv(.c) bool {
    const handle = link orelse return false;
    const where = view orelse return false;
    return dispatch(handle, where.*);
}
