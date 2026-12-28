//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the event fan-out: `priv_c6link_emit`, which every decoded
//! announcement from the co-processor passes through on its way to the
//! application's event callback.

const header = @import("c6link_c.zig");

/// The public `fw_c6link.h` view, re-exported for the host test.
const c = header.c;

/// `priv_c6link_emit`: record and deliver one announcement.
///
/// A boot announcement marks the handle as having seen the co-processor
/// start, the running pump (if any) counts it, then the callback (if any)
/// receives it.
/// Record and deliver one announcement directly without crossing the C ABI.
pub fn emit(link: *c.Link, event: *const c.Event) void {
    if (event.kind == c.k_ra8_c6link_event_boot) link.boot_seen = true;
    if (link.stats) |stats| stats.*.events +%= 1;
    if (link.event_cb) |deliver| deliver(link.cb_ctx, event);
}

pub export fn priv_c6link_emit(link: ?*c.Link, ev: ?*const c.Event) callconv(.c) void {
    const handle = link orelse return;
    const event = ev orelse return;
    emit(handle, event);
}
