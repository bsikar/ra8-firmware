//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the two field copies the RPC decoders use to lift a peer's
//! binary field into a fixed public struct: `copyStr` and
//! `copyMac`. The sizing decisions are in `field_copy.zig`.

const std = @import("std");
const field_copy = @import("internal/field_copy.zig");
pub const header = @import("c6link_api.zig");

/// The public `fw_c6link` type view, re-exported for the host test.
const c = header.c;
/// Length-prefixed binary field view.
const BinaryData = header.BinaryData;

comptime {
    if (@sizeOf(c.Mac) != field_copy.Bound.mac_octets) @compileError("Mac size drifted");
}

/// `copyStr`: copy a text field into `cap` octets, terminated.
///
/// Always leaves `dst` terminated when it has any room, truncates a long
/// field, and returns the octets copied.
pub fn copyStr(dst: ?[*]u8, cap: u8, src: ?*const BinaryData) u8 {
    const out = dst orelse return 0;
    if (cap == 0) return 0;
    out[0] = 0;
    const field = src orelse return 0;
    const data = field.data orelse return 0;

    const take = field_copy.strTake(field.len, cap);
    @memcpy(out[0..take], data[0..take]);
    out[take] = 0;
    return @intCast(take);
}

/// `copyMac`: copy a field that is exactly one hardware address.
///
/// Zeroes `dst` first, so a refused field never leaves a stale address.
pub fn copyMac(dst: ?*c.Mac, src: ?*const BinaryData) bool {
    const out = dst orelse return false;
    out.* = .{};
    const field = src orelse return false;
    const data = field.data orelse return false;
    if (!field_copy.macAcceptable(field.len)) return false;

    @memcpy(&out.octet, data[0..field_copy.Bound.mac_octets]);
    return true;
}

/// Copy a byte slice into a NUL-terminated fixed buffer, returning bytes copied.
pub fn copyStrSlice(dst: []u8, src: []const u8) u8 {
    if (dst.len == 0) return 0;
    const take = field_copy.strTake(src.len, @intCast(dst.len));
    @memcpy(dst[0..take], src[0..take]);
    dst[take] = 0;
    return @intCast(take);
}

/// Copy an exact 6-byte hardware address slice into `dst`; zeroes `dst` on mismatch.
pub fn copyMacSlice(dst: *c.Mac, src: []const u8) bool {
    dst.* = .{};
    if (!field_copy.macAcceptable(src.len)) return false;
    @memcpy(&dst.octet, src[0..field_copy.Bound.mac_octets]);
    return true;
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const field_abi = abi_self;

    const c6link_api = field_abi.header;
    const t_BinaryData = c6link_api.BinaryData;

    fn field(bytes: []const u8) t_BinaryData {
        return .{ .len = bytes.len, .data = bytes.ptr };
    }

    test "a text field that fits is copied whole and terminated" {
        var dst: [8]u8 = @splat(0xFF);
        const src = field("abc");
        try std.testing.expectEqual(@as(u8, 3), field_abi.copyStr(&dst, dst.len, &src));
        try std.testing.expectEqualSlices(u8, "abc\x00", dst[0..4]);
    }

    test "a long text field is truncated to leave room for the terminator" {
        var dst: [4]u8 = @splat(0xFF);
        const src = field("abcdefgh");
        try std.testing.expectEqual(@as(u8, 3), field_abi.copyStr(&dst, dst.len, &src));
        try std.testing.expectEqualSlices(u8, "abc\x00", &dst);
    }

    test "a missing field still terminates; no room or no destination copies nothing" {
        var dst: [4]u8 = @splat(0xFF);
        try std.testing.expectEqual(@as(u8, 0), field_abi.copyStr(&dst, dst.len, null));
        try std.testing.expectEqual(@as(u8, 0), dst[0]);

        dst[0] = 0xFF;
        const empty: t_BinaryData = .{ .len = 5, .data = null };
        try std.testing.expectEqual(@as(u8, 0), field_abi.copyStr(&dst, dst.len, &empty));
        try std.testing.expectEqual(@as(u8, 0), dst[0]);

        dst[0] = 0xFF;
        const src = field("abc");
        try std.testing.expectEqual(@as(u8, 0), field_abi.copyStr(&dst, 0, &src));
        try std.testing.expectEqual(@as(u8, 0xFF), dst[0]);
        try std.testing.expectEqual(@as(u8, 0), field_abi.copyStr(null, 4, &src));
    }

    test "an exact six-octet field is copied as an address" {
        var mac: c.Mac = .{};
        const src = field(&.{ 1, 2, 3, 4, 5, 6 });
        try std.testing.expect(field_abi.copyMac(&mac, &src));
        try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6 }, &mac.octet);
    }

    test "a short, long or missing address field is refused and zeroes the destination" {
        var mac: c.Mac = .{ .octet = .{ 9, 9, 9, 9, 9, 9 } };
        const short = field(&.{ 1, 2, 3 });
        try std.testing.expect(!field_abi.copyMac(&mac, &short));
        try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0, 0, 0 }, &mac.octet);

        mac.octet[0] = 9;
        const long = field(&.{ 1, 2, 3, 4, 5, 6, 7 });
        try std.testing.expect(!field_abi.copyMac(&mac, &long));
        try std.testing.expectEqual(@as(u8, 0), mac.octet[0]);

        mac.octet[0] = 9;
        try std.testing.expect(!field_abi.copyMac(&mac, null));
        try std.testing.expectEqual(@as(u8, 0), mac.octet[0]);
        try std.testing.expect(!field_abi.copyMac(null, &short));
    }
};
