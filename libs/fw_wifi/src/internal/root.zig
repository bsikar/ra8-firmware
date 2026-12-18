//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure core of the Wi-Fi facade: the value types the C ABI shares, the
//! lifecycle arithmetic (which state a link reading puts a handle in, when a
//! lease counts as bound, what a spent poll budget means) and the backend
//! table's row-by-row validation order.
//!
//! Nothing here dispatches through a function pointer or touches a radio, so
//! every rule the facade enforces is testable on its own.

const std = @import("std");

/// Octets in a station address (`k_ra8_wifi_mac_bytes`).
pub const mac_bytes: usize = 6;
/// Longest SSID the AP record carries (`k_ra8_wifi_ssid_max`).
pub const ssid_max: usize = 32;
/// Times `fw_wifi_connect` services the link (`k_ra8_wifi_join_polls`).
pub const join_polls: u16 = 200;
/// Milliseconds the facade idles between attempts (`k_ra8_wifi_poll_gap_ms`).
pub const poll_gap_ms: u16 = 50;

/// Lifecycle position of a handle (`fw_wifi_state_t`).
pub const State = enum(u8) {
    down = 0,
    associating = 1,
    associated = 2,
    ip_bound = 3,
};

/// Association reading from the backend (`fw_wifi_link_t`).
pub const Link = enum(u8) {
    down = 0,
    up = 1,
};

/// Subset of `ra8_err_t` the facade produces itself; backend codes pass through.
pub const err_ok: u16 = 0x0000;
pub const err_invalid_arg: u16 = 0x0103;
pub const err_invalid_state: u16 = 0x0104;
pub const err_timeout: u16 = 0x0108;
pub const err_not_initialized: u16 = 0x010F;
pub const err_null_ptr: u16 = 0x0504;

/// 48-bit station address (`fw_wifi_mac_t`).
pub const Mac = extern struct {
    octet: [mac_bytes]u8,

    /// The all-zero address the C returns on an unanswerable read.
    pub const zero: Mac = .{ .octet = @splat(0) };
};

/// What an IP provider handed back (`fw_wifi_lease_t`).
pub const Lease = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,

    /// A cleared lease, the C's `(fw_wifi_lease_t){}`.
    pub const empty: Lease = .{};
};

/// What the radio knows about the associated AP (`fw_wifi_ap_t`).
pub const Ap = extern struct {
    bssid: Mac = Mac.zero,
    ssid: [ssid_max + 1]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,

    /// A cleared record, the C's `(fw_wifi_ap_t){}`.
    pub const empty: Ap = .{};
};

/// Snapshot handed to `fw_wifi_status` (`fw_wifi_status_t`).
pub const Status = extern struct {
    state: u8 = 0,
    associated: bool = false,
    ip_bound: bool = false,
    rssi: i8 = 0,
    ip: Lease = .{},
};

comptime {
    std.debug.assert(@sizeOf(Mac) == 6);
    std.debug.assert(@sizeOf(Lease) == 20);
    std.debug.assert(@offsetOf(Lease, "bound") == 16);
    std.debug.assert(@sizeOf(Ap) == 48);
    std.debug.assert(@offsetOf(Ap, "ssid") == 6);
    std.debug.assert(@offsetOf(Ap, "ssid_len") == 39);
    std.debug.assert(@offsetOf(Ap, "channel") == 40);
    std.debug.assert(@offsetOf(Ap, "rssi") == 41);
    std.debug.assert(@offsetOf(Ap, "authmode") == 44);
    std.debug.assert(@sizeOf(Status) == 24);
    std.debug.assert(@offsetOf(Status, "ip") == 4);
}

/// A provider that answered with address 0.0.0.0 has not bound anything.
pub fn leaseBound(ip: u32) bool {
    return ip != 0;
}

/// `wifi->state >= k_ra8_wifi_state_associated`.
pub fn isAssociated(state: u8) bool {
    return state >= @backingInt(State.associated);
}

/// `wifi->state == k_ra8_wifi_state_ip_bound`.
pub fn isIpBound(state: u8) bool {
    return state == @backingInt(State.ip_bound);
}

/// Where one link reading leaves a polling handle.
pub fn stateForLink(link: u8) u8 {
    return if (link == @backingInt(Link.up))
        @backingInt(State.associated)
    else
        @backingInt(State.down);
}

/// Verdict once the whole join budget is spent.
///
/// Nothing answered across the entire budget means the radio is absent rather
/// than slow, so the fault it kept reporting is the honest answer; otherwise
/// the link simply never came up and that is a timeout.
pub fn waitVerdict(answered: bool, last_fault: u16) u16 {
    return if (!answered) last_fault else err_timeout;
}

/// The status record `fw_wifi_status` derives from a handle.
pub fn statusFrom(state: u8, rssi: i8, lease: Lease) Status {
    return .{
        .state = state,
        .associated = isAssociated(state),
        .ip_bound = isIpBound(state),
        .rssi = rssi,
        .ip = lease,
    };
}

/// One row of `fw_wifi_backend_t`, in the order the C validates them.
pub const Row = enum {
    open,
    close,
    radio_up,
    radio_down,
    join,
    leave,
    service,
    get_mac,
    get_ap,
    scan,
    idle,

    /// The message `RA8_CHECK_NULL_PTR` logged for this row.
    pub fn message(self: Row) [*:0]const u8 {
        return switch (self) {
            .open => "backend.open",
            .close => "backend.close",
            .radio_up => "backend.radio_up",
            .radio_down => "backend.radio_down",
            .join => "backend.join",
            .leave => "backend.leave",
            .service => "backend.service",
            .get_mac => "backend.get_mac",
            .get_ap => "backend.get_ap",
            .scan => "backend.scan",
            .idle => "backend.idle",
        };
    }
};

/// Which rows of a candidate table are filled in.
pub const RowPresence = struct {
    open: bool = true,
    close: bool = true,
    radio_up: bool = true,
    radio_down: bool = true,
    join: bool = true,
    leave: bool = true,
    service: bool = true,
    get_mac: bool = true,
    get_ap: bool = true,
    scan: bool = true,
    idle: bool = true,
};

/// The first missing row, in the C's three role-sized passes: lifecycle, then
/// session, then query. Stopping at the first gap is what lets the error name
/// the row rather than only reporting that the table is wrong.
pub fn missingRow(present: RowPresence) ?Row {
    if (!present.open) return .open;
    if (!present.close) return .close;
    if (!present.radio_up) return .radio_up;
    if (!present.radio_down) return .radio_down;
    if (!present.join) return .join;
    if (!present.leave) return .leave;
    if (!present.service) return .service;
    if (!present.get_mac) return .get_mac;
    if (!present.get_ap) return .get_ap;
    if (!present.scan) return .scan;
    if (!present.idle) return .idle;
    return null;
}

// --- tests ---

test {
    _ = @import("c6link.zig");
}

test "budget constants match the header" {
    try std.testing.expectEqual(@as(u16, 200), join_polls);
    try std.testing.expectEqual(@as(u16, 50), poll_gap_ms);
    try std.testing.expect(join_polls != 0);
    try std.testing.expect(poll_gap_ms != 0);
}

test "limits match the header" {
    try std.testing.expectEqual(@as(usize, 6), mac_bytes);
    try std.testing.expectEqual(@as(usize, 32), ssid_max);
}

test "state enumerators are the C values" {
    try std.testing.expectEqual(@as(u8, 0), @backingInt(State.down));
    try std.testing.expectEqual(@as(u8, 1), @backingInt(State.associating));
    try std.testing.expectEqual(@as(u8, 2), @backingInt(State.associated));
    try std.testing.expectEqual(@as(u8, 3), @backingInt(State.ip_bound));
}

test "link enumerators are the C values" {
    try std.testing.expectEqual(@as(u8, 0), @backingInt(Link.down));
    try std.testing.expectEqual(@as(u8, 1), @backingInt(Link.up));
}

test "shared records keep their C layout" {
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(Mac));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(Lease));
    try std.testing.expectEqual(@as(usize, 48), @sizeOf(Ap));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(Status));
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(Lease, "bound"));
    try std.testing.expectEqual(@as(usize, 44), @offsetOf(Ap, "authmode"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(Status, "ip"));
}

test "zero mac and empty lease are all zeroes" {
    for (Mac.zero.octet) |octet| try std.testing.expectEqual(@as(u8, 0), octet);
    try std.testing.expectEqual(@as(u32, 0), Lease.empty.ip);
    try std.testing.expect(!Lease.empty.bound);
    try std.testing.expectEqual(@as(u8, 0), Ap.empty.rssi);
}

test "a zero address is not a bound lease" {
    try std.testing.expect(!leaseBound(0));
    try std.testing.expect(leaseBound(1));
    try std.testing.expect(leaseBound(0xC0A80164));
    try std.testing.expect(leaseBound(0xFFFFFFFF));
}

test "associated covers associated and ip_bound only" {
    try std.testing.expect(!isAssociated(@backingInt(State.down)));
    try std.testing.expect(!isAssociated(@backingInt(State.associating)));
    try std.testing.expect(isAssociated(@backingInt(State.associated)));
    try std.testing.expect(isAssociated(@backingInt(State.ip_bound)));
}

test "ip_bound is the topmost state alone" {
    try std.testing.expect(!isIpBound(@backingInt(State.associated)));
    try std.testing.expect(isIpBound(@backingInt(State.ip_bound)));
    try std.testing.expect(!isIpBound(@backingInt(State.down)));
}

test "a link reading maps onto associated or down" {
    try std.testing.expectEqual(
        @backingInt(State.associated),
        stateForLink(@backingInt(Link.up)),
    );
    try std.testing.expectEqual(
        @backingInt(State.down),
        stateForLink(@backingInt(Link.down)),
    );
}

test "any byte other than up polls down" {
    var raw: u8 = 2;
    while (raw < 255) : (raw += 1) {
        try std.testing.expectEqual(@backingInt(State.down), stateForLink(raw));
    }
}

test "a radio that never answered reports its own fault" {
    try std.testing.expectEqual(@as(u16, 0x0402), waitVerdict(false, 0x0402));
    try std.testing.expectEqual(@as(u16, 0x0203), waitVerdict(false, 0x0203));
}

test "a radio that answered but never associated times out" {
    try std.testing.expectEqual(err_timeout, waitVerdict(true, 0x0402));
    try std.testing.expectEqual(err_timeout, waitVerdict(true, err_ok));
}

test "status derives both flags from the state" {
    const lease: Lease = .{ .ip = 0xC0A80164, .bound = true };
    const down = statusFrom(@backingInt(State.down), -40, lease);
    try std.testing.expect(!down.associated);
    try std.testing.expect(!down.ip_bound);
    try std.testing.expectEqual(@as(i8, -40), down.rssi);
    try std.testing.expectEqual(@as(u32, 0xC0A80164), down.ip.ip);

    const assoc = statusFrom(@backingInt(State.associated), -56, lease);
    try std.testing.expect(assoc.associated);
    try std.testing.expect(!assoc.ip_bound);

    const bound = statusFrom(@backingInt(State.ip_bound), -56, lease);
    try std.testing.expect(bound.associated);
    try std.testing.expect(bound.ip_bound);
}

test "a complete table has no missing row" {
    try std.testing.expectEqual(@as(?Row, null), missingRow(.{}));
}

test "each dented row is named" {
    try std.testing.expectEqual(Row.open, missingRow(.{ .open = false }).?);
    try std.testing.expectEqual(Row.close, missingRow(.{ .close = false }).?);
    try std.testing.expectEqual(Row.radio_up, missingRow(.{ .radio_up = false }).?);
    try std.testing.expectEqual(Row.radio_down, missingRow(.{ .radio_down = false }).?);
    try std.testing.expectEqual(Row.join, missingRow(.{ .join = false }).?);
    try std.testing.expectEqual(Row.leave, missingRow(.{ .leave = false }).?);
    try std.testing.expectEqual(Row.service, missingRow(.{ .service = false }).?);
    try std.testing.expectEqual(Row.get_mac, missingRow(.{ .get_mac = false }).?);
    try std.testing.expectEqual(Row.get_ap, missingRow(.{ .get_ap = false }).?);
    try std.testing.expectEqual(Row.scan, missingRow(.{ .scan = false }).?);
    try std.testing.expectEqual(Row.idle, missingRow(.{ .idle = false }).?);
}

test "validation stops at the first gap in lifecycle, session, query order" {
    // Everything missing: the lifecycle rows are named first.
    const all_gone: RowPresence = .{
        .open = false,
        .close = false,
        .radio_up = false,
        .radio_down = false,
        .join = false,
        .leave = false,
        .service = false,
        .get_mac = false,
        .get_ap = false,
        .scan = false,
        .idle = false,
    };
    try std.testing.expectEqual(Row.open, missingRow(all_gone).?);
    // A whole lifecycle with a session gap reports the session row, not a query one.
    try std.testing.expectEqual(
        Row.leave,
        missingRow(.{ .leave = false, .get_ap = false }).?,
    );
    // Session intact: the query rows are the last pass.
    try std.testing.expectEqual(
        Row.service,
        missingRow(.{ .service = false, .idle = false }).?,
    );
}

test "row messages are the C's check strings" {
    try std.testing.expectEqualStrings("backend.open", std.mem.span(Row.open.message()));
    try std.testing.expectEqualStrings("backend.close", std.mem.span(Row.close.message()));
    try std.testing.expectEqualStrings("backend.radio_up", std.mem.span(Row.radio_up.message()));
    try std.testing.expectEqualStrings(
        "backend.radio_down",
        std.mem.span(Row.radio_down.message()),
    );
    try std.testing.expectEqualStrings("backend.join", std.mem.span(Row.join.message()));
    try std.testing.expectEqualStrings("backend.leave", std.mem.span(Row.leave.message()));
    try std.testing.expectEqualStrings("backend.service", std.mem.span(Row.service.message()));
    try std.testing.expectEqualStrings("backend.get_mac", std.mem.span(Row.get_mac.message()));
    try std.testing.expectEqualStrings("backend.get_ap", std.mem.span(Row.get_ap.message()));
    try std.testing.expectEqualStrings("backend.scan", std.mem.span(Row.scan.message()));
    try std.testing.expectEqualStrings("backend.idle", std.mem.span(Row.idle.message()));
}

test "error values are the ra8_err_t codes the facade returns" {
    try std.testing.expectEqual(@as(u16, 0x0000), err_ok);
    try std.testing.expectEqual(@as(u16, 0x0103), err_invalid_arg);
    try std.testing.expectEqual(@as(u16, 0x0104), err_invalid_state);
    try std.testing.expectEqual(@as(u16, 0x0108), err_timeout);
    try std.testing.expectEqual(@as(u16, 0x010F), err_not_initialized);
    try std.testing.expectEqual(@as(u16, 0x0504), err_null_ptr);
}
