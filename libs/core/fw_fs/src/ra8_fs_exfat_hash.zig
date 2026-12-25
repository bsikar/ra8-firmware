//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT name hashing, in its own unit so the consistency check can fold a
//! name without linking the whole write side: the hash is read-side work too
//! (the check verifies the stream entry's NameHash), and pulling the write
//! module into test binaries collides with the fake harness's stubs.

const std = @import("std");
const c = @import("fs_api.zig");
const upcase = @import("ra8_fs_upcase.zig");

const csum_hi_bit: u16 = @intCast(c.k_exfat_csum_hi_bit);
const utf_byte_mask: u16 = @intCast(c.k_utf_byte_mask);
const utf_byte_shift: u5 = @intCast(c.k_utf_byte_shift);

/// One step of exFAT's rotate-right-then-add 16-bit checksum.
fn csumAdd(cs: u16, b: u8) u16 {
    const hi: u16 = if ((cs & 1) != 0) csum_hi_bit else 0;
    return hi +% (cs >> 1) +% @as(u16, b);
}

/// Fold the UP-CASED name, little-endian, one byte at a time: the spec's
/// definition exactly.
pub fn priv_exfat_name_hash(name: [*]const u16, nlen: u32) callconv(.c) u16 {
    var h: u16 = 0;
    var i: u32 = 0;
    while (i < nlen) : (i += 1) {
        const u: u16 = upcase.priv_exfat_upcase_unit(name[i]);
        h = csumAdd(h, @truncate(u & utf_byte_mask));
        h = csumAdd(h, @truncate(u >> utf_byte_shift));
    }
    return h;
}

test "csumAdd rotates right by one bit and adds the byte" {
    try std.testing.expectEqual(@as(u16, 0x0041), csumAdd(0, 0x41));
    try std.testing.expectEqual(@as(u16, 0x8020), csumAdd(0x0041, 0x00));
}

test "priv_exfat_name_hash folds ASCII case-insensitively and handles empty names" {
    const empty = [_]u16{0};
    try std.testing.expectEqual(@as(u16, 0), priv_exfat_name_hash(&empty, 0));

    const lower = [_]u16{ 'r', 'e', 'a', 'd', 'm', 'e', '.', 't', 'x', 't' };
    const upper = [_]u16{ 'R', 'E', 'A', 'D', 'M', 'E', '.', 'T', 'X', 'T' };
    try std.testing.expectEqual(
        priv_exfat_name_hash(&lower, lower.len),
        priv_exfat_name_hash(&upper, upper.len),
    );
    try std.testing.expect(priv_exfat_name_hash(&lower, lower.len) != 0);
}
