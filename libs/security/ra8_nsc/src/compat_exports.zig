//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A->W5C C-ABI compatibility bridge for `ra8_nsc_eth`:
//! - Weak `@extern` fallback to `ra8_io_netif_send` / `ra8_io_netif_poll`
//!   because `build/workspace/ra8_pkgs.zig` does not wire `ra8_io` into
//!   `ra8_nsc` yet.
//! - C-ABI export `ra8_nsc_eth_bind` required while `tests/support/zig/net_api.zig`
//!   still declares `pub extern fn ra8_nsc_eth_bind(...)`.
//!
//! W5C removal: wire `ra8_io` into `ra8_nsc` in `build/workspace/ra8_pkgs.zig`
//! (and `libs/security/ra8_nsc/build.zig`), switch `tests/net/tests/ra8_nsc.zig`
//! to `ra8_nsc`'s Zig `eth.bindNetif` DI seam after W5B retires `net_api.zig`,
//! and delete this file.

const abi = @import("internal/types.zig");
const eth = @import("ra8_nsc_eth.zig");

const NetifSendFn = fn (netif: ?*const anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) abi.Err;
const NetifPollFn = fn (netif: ?*const anyopaque, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) abi.Err;

const ra8_io_netif_send = @extern(?*const NetifSendFn, .{
    .name = "ra8_io_netif_send",
    .linkage = .weak,
});
const ra8_io_netif_poll = @extern(?*const NetifPollFn, .{
    .name = "ra8_io_netif_poll",
    .linkage = .weak,
});

pub fn hasLegacyNetifHooks() bool {
    return ra8_io_netif_send != null and ra8_io_netif_poll != null;
}

pub fn legacySend(netif: *const anyopaque, frame: [*]const u8, len: u16) ?abi.Err {
    const send_fn = ra8_io_netif_send orelse return null;
    return send_fn(netif, frame, len);
}

pub fn legacyPoll(netif: *const anyopaque, out_buf: [*]u8, inout_len: *u16) ?abi.Err {
    const poll_fn = ra8_io_netif_poll orelse return null;
    return poll_fn(netif, out_buf, inout_len);
}

fn cEthBind(netif: ?*const anyopaque) callconv(.c) abi.Err {
    return eth.bindLegacyNetif(netif);
}

comptime {
    @export(&cEthBind, .{ .name = "ra8_nsc_eth_bind" });
}
