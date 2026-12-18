//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The request/answer pairing for the Wi-Fi calls that carry no body.
//!
//! Five of the co-processor's Wi-Fi requests are the same shape: an empty
//! body goes out, a bare result code comes back. What differs is only which
//! generated type the body has and which answer id the facade must then wait
//! on. The generated type is the protobuf layer's business and stays at the C
//! membrane; the pairing is a rule, and it lives here.

/// Request ids this host sends for the bare Wi-Fi calls.
///
/// The co-processor's numbering, mirrored from the generated `RpcId`, not
/// anything chosen here.
pub const Req = struct {
    pub const wifi_deinit: u32 = 279;
    pub const wifi_start: u32 = 280;
    pub const wifi_stop: u32 = 281;
    pub const wifi_connect: u32 = 282;
    pub const wifi_disconnect: u32 = 283;
};

/// Answer ids the co-processor sends back for those requests.
const Resp = struct {
    pub const wifi_deinit: u32 = 535;
    pub const wifi_start: u32 = 536;
    pub const wifi_stop: u32 = 537;
    pub const wifi_connect: u32 = 538;
    pub const wifi_disconnect: u32 = 539;
};

/// The answer id that pairs with `req_id`, or null when it is not a bare call.
///
/// Every arm names its answer outright. The two numberings happen to run a
/// fixed distance apart today, and a facade that quietly leaned on that
/// arithmetic would keep working right up until the co-processor renumbered
/// one message.
pub fn respFor(req_id: u32) ?u32 {
    return switch (req_id) {
        Req.wifi_deinit => Resp.wifi_deinit,
        Req.wifi_start => Resp.wifi_start,
        Req.wifi_stop => Resp.wifi_stop,
        Req.wifi_connect => Resp.wifi_connect,
        Req.wifi_disconnect => Resp.wifi_disconnect,
        else => null,
    };
}

/// Does `req_id` name a request whose body is empty?
fn isBare(req_id: u32) bool {
    return respFor(req_id) != null;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

const bare = [_]struct { req: u32, resp: u32 }{
    .{ .req = Req.wifi_deinit, .resp = Resp.wifi_deinit },
    .{ .req = Req.wifi_start, .resp = Resp.wifi_start },
    .{ .req = Req.wifi_stop, .resp = Resp.wifi_stop },
    .{ .req = Req.wifi_connect, .resp = Resp.wifi_connect },
    .{ .req = Req.wifi_disconnect, .resp = Resp.wifi_disconnect },
};

test "each bare request pairs with its own answer" {
    for (bare) |pair| {
        try std.testing.expectEqual(pair.resp, respFor(pair.req).?);
    }
}

test "the answers are the ids the co-processor sends" {
    try std.testing.expectEqual(@as(u32, 535), Resp.wifi_deinit);
    try std.testing.expectEqual(@as(u32, 536), Resp.wifi_start);
    try std.testing.expectEqual(@as(u32, 537), Resp.wifi_stop);
    try std.testing.expectEqual(@as(u32, 538), Resp.wifi_connect);
    try std.testing.expectEqual(@as(u32, 539), Resp.wifi_disconnect);
}

test "the requests are the ids this host sends" {
    try std.testing.expectEqual(@as(u32, 279), Req.wifi_deinit);
    try std.testing.expectEqual(@as(u32, 280), Req.wifi_start);
    try std.testing.expectEqual(@as(u32, 281), Req.wifi_stop);
    try std.testing.expectEqual(@as(u32, 282), Req.wifi_connect);
    try std.testing.expectEqual(@as(u32, 283), Req.wifi_disconnect);
}

test "no two bare requests share an answer" {
    for (bare, 0..) |a, i| {
        for (bare[i + 1 ..]) |b| {
            try std.testing.expect(a.req != b.req);
            try std.testing.expect(a.resp != b.resp);
        }
    }
}

test "the Wi-Fi requests that carry a body are not bare" {
    try std.testing.expectEqual(@as(?u32, null), respFor(260)); // Req_SetWifiMode
    try std.testing.expectEqual(@as(?u32, null), respFor(278)); // Req_WifiInit
    try std.testing.expectEqual(@as(?u32, null), respFor(284)); // Req_WifiSetConfig
}

test "an answer id is never mistaken for a request" {
    for (bare) |pair| {
        try std.testing.expectEqual(@as(?u32, null), respFor(pair.resp));
    }
}

test "zero is not a bare request" {
    try std.testing.expectEqual(@as(?u32, null), respFor(0));
}

test "exactly five ids in the whole message space are bare" {
    var found: usize = 0;
    var id: u32 = 0;
    while (id < 2048) : (id += 1) {
        if (respFor(id) != null) found += 1;
    }
    try std.testing.expectEqual(@as(usize, 5), found);
}

test "isBare agrees with respFor everywhere" {
    var id: u32 = 0;
    while (id < 2048) : (id += 1) {
        try std.testing.expectEqual(respFor(id) != null, isBare(id));
    }
}

test "isBare accepts the five and nothing beside them" {
    for (bare) |pair| {
        try std.testing.expect(isBare(pair.req));
    }
    try std.testing.expect(!isBare(Req.wifi_disconnect + 1));
    try std.testing.expect(!isBare(Req.wifi_deinit - 1));
}

test "the bare requests are one contiguous run" {
    var id: u32 = Req.wifi_deinit;
    while (id <= Req.wifi_disconnect) : (id += 1) {
        try std.testing.expect(isBare(id));
    }
}

test "the fixed distance between the numberings is a coincidence, not the rule" {
    // Every pair happens to sit 256 apart today. The map states each answer
    // outright so that renumbering one message breaks a test here rather than
    // silently sending the facade to wait on the wrong answer.
    for (bare) |pair| {
        try std.testing.expectEqual(pair.req + 256, pair.resp);
    }
}

test "the answer never collides with a request id" {
    for (bare) |a| {
        for (bare) |b| {
            try std.testing.expect(a.resp != b.req);
        }
    }
}
