//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The host-capabilities announcement the co-processor expects first.
//!
//! Pure formatting: no hardware, no link state. Split out so the exact octets
//! can be compared against the protocol in a host test rather than only
//! against the code that wrote them.

/// Layout of the announcement and the five values this host declares.
const Caps = struct {
    /// Offset of the event-type octet.
    pub const type_at: u8 = 0;
    /// Offset of the event-length octet.
    pub const len_at: u8 = 1;
    /// Octets before the first TLV.
    pub const hdr: u8 = 2;
    /// TLVs this host emits.
    pub const tags: u8 = 5;
    /// Value width of every tag emitted.
    pub const value_len: u8 = 1;
    /// Octets one one-valued TLV occupies.
    pub const stride: u8 = 3;
    /// Whole frame: two header octets plus five three-octet TLVs.
    pub const bytes: u8 = hdr + (tags * stride);

    /// Host capability word. Zero, as upstream's own host sends.
    pub const host: u8 = 0;
    /// `ESP_PRIV_FIRMWARE_CHIP_ESP32C6`: the part this board carries.
    pub const chip: u8 = 0x0D;
    /// Raw-throughput test direction; disabled, matching `H_TEST_RAW_TP_DIR`.
    pub const raw_tp: u8 = 0;
    /// Flow-control high-water mark, `H_WIFI_TX_DATA_THROTTLE_HIGH_THRESHOLD`.
    pub const throttle_high: u8 = 80;
    /// Flow-control low-water mark, `H_WIFI_TX_DATA_THROTTLE_LOW_THRESHOLD`.
    pub const throttle_low: u8 = 60;

    comptime {
        if (throttle_high <= throttle_low) {
            @compileError("the co-processor requires a high-water mark above the low one");
        }
    }
};

/// Tag identifiers from the vendored `esp_hosted_transport.h`.
pub const Tag = struct {
    /// `ESP_PRIV_EVENT_INIT`, the event type of the whole announcement.
    pub const event_init: u8 = 0x22;

    /// `HOST_CAPABILITIES`, and the four tags the vendored enum continues with.
    pub const host_capabilities: u8 = 0x44;
    pub const chip_id: u8 = host_capabilities + 1;
    pub const test_raw_tp: u8 = host_capabilities + 2;
    pub const throttle_high: u8 = host_capabilities + 3;
    pub const throttle_low: u8 = host_capabilities + 4;
};

/// One one-octet TLV, in the order `send_slave_config()` composes them.
///
/// LEGACY-OK: send_slave_config() is the upstream esp-hosted symbol name
const emitted = [Caps.tags]struct { tag: u8, value: u8 }{
    .{ .tag = Tag.host_capabilities, .value = Caps.host },
    .{ .tag = Tag.chip_id, .value = Caps.chip },
    .{ .tag = Tag.test_raw_tp, .value = Caps.raw_tp },
    .{ .tag = Tag.throttle_high, .value = Caps.throttle_high },
    .{ .tag = Tag.throttle_low, .value = Caps.throttle_low },
};

/// Write the announcement into `out`, reporting its length.
///
/// Returns null when `out` is shorter than the frame, leaving it untouched.
pub fn write(out: []u8) ?u8 {
    if (out.len < Caps.bytes) return null;

    out[Caps.type_at] = Tag.event_init;
    out[Caps.len_at] = Caps.tags * Caps.stride;

    var at: u8 = Caps.hdr;
    for (emitted) |tlv| {
        out[at] = tlv.tag;
        out[at + 1] = Caps.value_len;
        out[at + 2] = tlv.value;
        at += Caps.stride;
    }
    return at;
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

test "the frame is two header octets and five three-octet tags" {
    try testing.expectEqual(@as(u8, 17), Caps.bytes);
    try testing.expectEqual(@as(u8, Caps.hdr + Caps.tags * Caps.stride), Caps.bytes);
}

test "a full-size buffer takes the whole announcement" {
    var out: [Caps.bytes]u8 = @splat(0);
    try testing.expectEqual(@as(?u8, Caps.bytes), write(&out));
}

test "a buffer one octet short is refused and left untouched" {
    var out: [Caps.bytes - 1]u8 = @splat(0xCC);
    try testing.expectEqual(@as(?u8, null), write(&out));
    for (out) |byte| try testing.expectEqual(@as(u8, 0xCC), byte);
}

test "the frame announces itself as an init event of the tag bytes that follow" {
    var out: [Caps.bytes]u8 = @splat(0);
    _ = write(&out).?;
    try testing.expectEqual(Tag.event_init, out[Caps.type_at]);
    try testing.expectEqual(@as(u8, 15), out[Caps.len_at]);
}

test "the five tags are emitted in upstream's order with their values" {
    var out: [Caps.bytes]u8 = @splat(0);
    _ = write(&out).?;

    const expected = [_][2]u8{
        .{ Tag.host_capabilities, Caps.host },
        .{ Tag.chip_id, Caps.chip },
        .{ Tag.test_raw_tp, Caps.raw_tp },
        .{ Tag.throttle_high, Caps.throttle_high },
        .{ Tag.throttle_low, Caps.throttle_low },
    };
    for (expected, 0..) |want, i| {
        const at = Caps.hdr + i * Caps.stride;
        try testing.expectEqual(want[0], out[at]);
        try testing.expectEqual(Caps.value_len, out[at + 1]);
        try testing.expectEqual(want[1], out[at + 2]);
    }
}

test "the tag identifiers are the vendored enum, consecutive from host capabilities" {
    try testing.expectEqual(@as(u8, 0x44), Tag.host_capabilities);
    try testing.expectEqual(@as(u8, 0x45), Tag.chip_id);
    try testing.expectEqual(@as(u8, 0x46), Tag.test_raw_tp);
    try testing.expectEqual(@as(u8, 0x47), Tag.throttle_high);
    try testing.expectEqual(@as(u8, 0x48), Tag.throttle_low);
    try testing.expectEqual(@as(u8, 0x22), Tag.event_init);
}

test "the part announced is the ESP32-C6 this board carries" {
    try testing.expectEqual(@as(u8, 0x0D), Caps.chip);
}

test "the flow-control marks leave the co-processor room to recover" {
    try testing.expect(Caps.throttle_high > Caps.throttle_low);
    try testing.expectEqual(@as(u8, 80), Caps.throttle_high);
    try testing.expectEqual(@as(u8, 60), Caps.throttle_low);
}

test "a longer buffer is written exactly as far as the frame reaches" {
    var out: [Caps.bytes + 8]u8 = @splat(0xEE);
    try testing.expectEqual(@as(?u8, Caps.bytes), write(&out));
    for (out[Caps.bytes..]) |byte| try testing.expectEqual(@as(u8, 0xEE), byte);
}
