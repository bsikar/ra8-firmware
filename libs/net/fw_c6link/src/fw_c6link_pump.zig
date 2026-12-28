//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the poll pump: `priv_c6link_pump`, which
//! `src/fw_c6link_internal.h` declares and the C RPC layer calls.
//!
//! `Link` comes from the pure-Zig `c6link_h` ABI module, so the
//! transport, the two frame buffers and the staged-payload fields are read at
//! the offsets the C compiler gives them. Data frames go to the dispatcher in
//! `fw_c6link_dispatch.zig`.

const builtin = @import("builtin");
const pump = @import("internal/pump.zig");
const frame = @import("internal/frame.zig");
const Err = @import("abi_err.zig");
const header = @import("c6link_c.zig");
const dispatcher = @import("fw_c6link_dispatch.zig");

/// The public `fw_c6link.h` view of the handle and its counters.
const c = header.c;

comptime {
    if (@sizeOf(pump.Stats) != @sizeOf(c.Stats)) @compileError("Stats size drifted");
    for (@typeInfo(pump.Stats).@"struct".field_names) |name| {
        if (@offsetOf(pump.Stats, name) != @offsetOf(c.Stats, name)) {
            @compileError("Stats." ++ name ++ " offset drifted");
        }
    }
    if (frame.Frame.bytes != c.k_ra8_c6link_frame_bytes) @compileError("frame size drifted");
    if (pump.Timing.hs_wait_ms != c.k_ra8_c6link_hs_wait_ms) @compileError("hs_wait_ms drifted");
    if (pump.Timing.hs_poll_ms != c.k_ra8_c6link_hs_poll_ms) @compileError("hs_poll_ms drifted");
    if (pump.Timing.hs_giveup != c.k_ra8_c6link_hs_giveup) @compileError("hs_giveup drifted");
    if (pump.Timing.gap_ms != c.k_ra8_c6link_gap_ms) @compileError("gap_ms drifted");
    if (Err.spi_error != c.k_ra8_err_spi_error) @compileError("k_ra8_err_spi_error drifted");
    if (Err.hw_timeout != c.k_ra8_err_hw_timeout) @compileError("k_ra8_err_hw_timeout drifted");
}

/// The open handle seen as a pump port.
const LinkPort = struct {
    link: *c.Link,

    pub fn handshakeActive(self: LinkPort) bool {
        const sample = self.link.transport.handshake_active orelse return false;
        return sample(self.link.transport.ctx);
    }

    pub fn delayMs(self: LinkPort, ms: u16) void {
        const delay = self.link.transport.delay_ms orelse return;
        delay(self.link.transport.ctx, ms);
    }

    pub fn tx(self: LinkPort) []u8 {
        return &self.link.tx;
    }

    pub fn rx(self: LinkPort) []const u8 {
        return &self.link.rx;
    }

    pub fn takeStaged(self: LinkPort) ?pump.Staged {
        if (self.link.tx_len == 0) return null;
        const staged: pump.Staged = .{
            .if_type = self.link.tx_if,
            .len = self.link.tx_len,
            .pkt_type = self.link.tx_pkt_type,
        };
        self.link.tx_len = 0;
        self.link.tx_pkt_type = 0;
        return staged;
    }

    pub fn transfer(self: LinkPort) bool {
        const clock = self.link.transport.transfer orelse return false;
        return clock(self.link.transport.ctx, &self.link.tx, &self.link.rx, frame.Frame.bytes) == c.k_ra8_ok;
    }

    pub fn dispatch(self: LinkPort, view: frame.View) bool {
        return dispatcher.dispatch(self.link, .{ .offset = view.offset, .len = view.len, .if_type = view.if_type, .if_num = view.if_num });
    }
};

/// `priv_c6link_pump`: clock up to `max_transactions` transactions.
///
/// Publishes `stats` on the handle for the dispatcher while the run lasts and
/// clears it after. Returns `k_ra8_err_spi_error` when the transport faults and
/// `k_ra8_err_hw_timeout` when nothing was clocked at all.
pub const TestHook = *const fn (link: *c.Link, max_transactions: u16, stats: *c.Stats) u16;
pub var test_hook: ?TestHook = null;

/// Direct Zig entry point: clock up to `max_transactions` SPI transactions.
pub fn runPump(link: *c.Link, max_transactions: u16, stats: *c.Stats) u16 {
    if (comptime builtin.is_test) {
        if (test_hook) |hook| return hook(link, max_transactions, stats);
    }
    link.stats = stats;
    defer link.stats = null;

    return switch (pump.run(LinkPort{ .link = link }, max_transactions, @ptrCast(stats))) {
        .ok => Err.ok,
        .bus_fault => Err.spi_error,
        .timeout => Err.hw_timeout,
    };
}

pub export fn priv_c6link_pump(
    link: ?*c.Link,
    max_transactions: u16,
    stats: ?*c.Stats,
) callconv(.c) u16 {
    const handle = link orelse return Err.null_ptr;
    const counters = stats orelse return Err.null_ptr;
    return runPump(handle, max_transactions, counters);
}
