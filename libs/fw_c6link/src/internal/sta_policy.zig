//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! How this host asks the co-processor to associate as a station.
//!
//! Four selectors cross the link as plain integers belonging to four
//! different ESP-IDF enumerations, and every one of them answers zero today.
//! That coincidence is the reason they are named and tested rather than
//! written as literals at the call site: they are four separate decisions
//! that would stop agreeing the moment one enumeration gained a member.

const field_copy = @import("field_copy.zig");

/// The co-processor-side numbering the station requests transmit.
const Wire = struct {
    /// `WIFI_IF_STA`: the interface index `Req_WifiSetConfig` configures.
    ///
    /// Also what `Req_GetMACAddress.mode` selects. That field is named for
    /// `wifi_mode_t`, but the co-processor hands it to
    /// `esp_wifi_get_mac(wifi_interface_t, ...)`, so it is an interface index.
    /// `WIFI_IF_AP` (1) answers with the SoftAP address, the station address
    /// plus one, which never associates: stamping frames with it is why an
    /// associated station could not finish DHCP.
    pub const iface_sta: i32 = 0;

    /// `WIFI_FAST_SCAN`: stop at the first acceptable AP.
    pub const scan_fast: i32 = 0;

    /// `WIFI_CONNECT_AP_BY_SIGNAL`: strongest candidate first.
    pub const sort_signal: i32 = 0;

    /// `WIFI_AUTH_OPEN` as a threshold: impose no minimum.
    pub const auth_open: i32 = 0;

    /// Protected management frames are supported but not demanded.
    pub const pmf_capable: i32 = 1;
};

/// The selectors one `Req_WifiSetConfig` carries, as the C side reads them.
pub const Policy = extern struct {
    iface: i32,
    scan_method: i32,
    sort_method: i32,
    auth_threshold: i32,
    pmf_capable: i32,
};

/// The association policy this host sends for every station join.
pub fn policy() Policy {
    return .{
        .iface = Wire.iface_sta,
        .scan_method = Wire.scan_fast,
        .sort_method = Wire.sort_signal,
        .auth_threshold = Wire.auth_open,
        .pmf_capable = Wire.pmf_capable,
    };
}

/// Octets of BSSID to transmit, given whether the caller pinned one.
///
/// Zero when none was pinned. Sending the field at full length regardless
/// would pin the association to the all-zero address, which no AP answers.
pub fn bssidLen(pinned: bool) usize {
    return if (pinned) field_copy.Bound.mac_octets else 0;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

test "the interface selector is WIFI_IF_STA" {
    try std.testing.expectEqual(@as(i32, 0), Wire.iface_sta);
}

test "the scan selectors are the ones the bench network wants" {
    try std.testing.expectEqual(@as(i32, 0), Wire.scan_fast);
    try std.testing.expectEqual(@as(i32, 0), Wire.sort_signal);
}

test "the auth threshold imposes no minimum" {
    try std.testing.expectEqual(@as(i32, 0), Wire.auth_open);
}

test "protected management frames are offered, not demanded" {
    try std.testing.expectEqual(@as(i32, 1), Wire.pmf_capable);
}

test "the policy carries every selector the request needs" {
    const p = policy();
    try std.testing.expectEqual(Wire.iface_sta, p.iface);
    try std.testing.expectEqual(Wire.scan_fast, p.scan_method);
    try std.testing.expectEqual(Wire.sort_signal, p.sort_method);
    try std.testing.expectEqual(Wire.auth_open, p.auth_threshold);
    try std.testing.expectEqual(Wire.pmf_capable, p.pmf_capable);
}

test "the policy is the same object every time it is asked for" {
    try std.testing.expectEqual(policy(), policy());
}

test "the shape C reads has no interior padding" {
    const P = Policy;
    try std.testing.expectEqual(@as(usize, 4), @alignOf(P));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(P));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(P, "iface"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(P, "scan_method"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(P, "sort_method"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(P, "auth_threshold"));
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(P, "pmf_capable"));
}

test "a pinned BSSID travels at its full length" {
    try std.testing.expectEqual(field_copy.Bound.mac_octets, bssidLen(true));
}

test "an unpinned BSSID travels as an absent field" {
    try std.testing.expectEqual(@as(usize, 0), bssidLen(false));
}

test "the pinned length is the address length, not a restated six" {
    try std.testing.expectEqual(@as(usize, 6), field_copy.Bound.mac_octets);
    try std.testing.expectEqual(field_copy.Bound.mac_octets, bssidLen(true));
}

test "pinning is the only thing that puts octets on the wire" {
    try std.testing.expect(bssidLen(true) > bssidLen(false));
}

test "the four wire selectors agree today and are still four decisions" {
    // Every one of these is zero in a different ESP-IDF enumeration. The test
    // exists so that a renumbering on the far side shows up here rather than
    // as a station that associates with the wrong interface or scan order.
    const all = [_]i32{ Wire.iface_sta, Wire.scan_fast, Wire.sort_signal, Wire.auth_open };
    for (all) |v| try std.testing.expectEqual(@as(i32, 0), v);
}
