//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reading the Non-Secure image's self-describing root-of-trust header.
//!
//! The NS linker emits the header at a fixed offset past the NS vector
//! table, so the Secure verifier learns the signed body length without a
//! hand-encoded trailer address.

const std = @import("std");
const regs = @import("regs.zig");

/// The 8-byte record the NS linker embeds.
pub const Header = extern struct {
    magic: u32,
    body_len: u32,
};

/// Minimum readable span needed to inspect the embedded NSR1 header.
pub const min_header_span: usize = regs.NsRot.header_offset + @sizeOf(Header);

/// Read the signed body length out of an NS image with explicit region bounds.
///
/// Returns 0 as the deny sentinel when the region cannot contain the header,
/// the magic does not match, or `body_len` exceeds `region_len`.
pub fn signedBodyLenBounded(ns_image: []const u8) u32 {
    if (ns_image.len < min_header_span) return 0;
    _ = std.math.add(usize, @intFromPtr(ns_image.ptr), min_header_span) catch return 0;
    const header: *align(1) const Header = @ptrCast(ns_image[regs.NsRot.header_offset..].ptr);
    if (header.magic != regs.NsRot.magic) return 0;
    if (header.body_len == 0 or @as(usize, header.body_len) > ns_image.len) return 0;
    return header.body_len;
}

/// Read the signed body length out of an NS image.
///
/// Returns 0 as the deny sentinel when the header is missing or carries the
/// wrong magic, which is what every caller treats as "do not branch".
pub fn signedBodyLen(ns_image: [*]const u8) u32 {
    const at = ns_image + regs.NsRot.header_offset;
    const header: *align(1) const Header = @ptrCast(at);
    if (header.magic != regs.NsRot.magic) return 0;
    return header.body_len;
}

test "signedBodyLenBounded rejects short regions and out-of-bounds body_len" {
    var img: [128]u8 = @splat(0);
    std.mem.writeInt(u32, img[regs.NsRot.header_offset..][0..4], regs.NsRot.magic, .little);
    std.mem.writeInt(u32, img[regs.NsRot.header_offset + 4 ..][0..4], 96, .little);
    try std.testing.expectEqual(@as(u32, 0), signedBodyLenBounded(img[0 .. min_header_span - 1]));
    try std.testing.expectEqual(@as(u32, 0), signedBodyLenBounded(img[0..64]));
    try std.testing.expectEqual(@as(u32, 96), signedBodyLenBounded(img[0..96]));
    try std.testing.expectEqual(@as(u32, 96), signedBodyLenBounded(&img));
    std.mem.writeInt(u32, img[regs.NsRot.header_offset + 4 ..][0..4], 0, .little);
    try std.testing.expectEqual(@as(u32, 0), signedBodyLenBounded(&img));
}

test "signedBodyLenBounded and signedBodyLen reject bad magic cleanly" {
    var img: [128]u8 = @splat(0);
    std.mem.writeInt(u32, img[regs.NsRot.header_offset..][0..4], 0xDEAD_BEEF, .little);
    std.mem.writeInt(u32, img[regs.NsRot.header_offset + 4 ..][0..4], 64, .little);
    try std.testing.expectEqual(@as(u32, 0), signedBodyLenBounded(&img));
    try std.testing.expectEqual(@as(u32, 0), signedBodyLen(&img));
}

test "nsimage: a well-formed header reports its body length" {
    var img: [0x80]u8 = @splat(0);
    placeNsHeader(&img, regs.NsRot.magic, 0x4000);
    try std.testing.expectEqual(@as(u32, 0x4000), signedBodyLen(&img));
}

test "nsimage: a wrong magic denies, whatever the length field says" {
    var img: [0x80]u8 = @splat(0);
    placeNsHeader(&img, 0xDEADBEEF, 0x4000);
    try std.testing.expectEqual(@as(u32, 0), signedBodyLen(&img));
}

test "nsimage: an unwritten image denies" {
    const img: [0x80]u8 = @splat(0);
    try std.testing.expectEqual(@as(u32, 0), signedBodyLen(&img));
}

test "nsimage: a zero body length is itself the deny sentinel" {
    var img: [0x80]u8 = @splat(0);
    placeNsHeader(&img, regs.NsRot.magic, 0);
    try std.testing.expectEqual(@as(u32, 0), signedBodyLen(&img));
}

test "nsimage: the header sits just past the 16-slot vector table" {
    try std.testing.expectEqual(@as(usize, 16 * 4), regs.NsRot.header_offset);
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(Header));
}

fn placeNsHeader(buffer: []u8, magic: u32, body_len: u32) void {
    std.mem.writeInt(u32, buffer[regs.NsRot.header_offset..][0..4], magic, .little);
    std.mem.writeInt(u32, buffer[regs.NsRot.header_offset + 4 ..][0..4], body_len, .little);
}
