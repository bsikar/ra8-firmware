//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 1071 one's-complement Internet Checksum for IPv4, IPv6, ICMP/ICMPv6,
//! UDP, and TCP.

const std = @import("std");
const types = @import("types.zig");

/// Streaming RFC 1071 checksum accumulator.
pub const Checksum = struct {
    sum: u32 = 0,

    pub fn updateU16Be(self: *Checksum, word: u16) void {
        self.sum += @as(u32, word);
        self.foldOnce();
    }

    pub fn updateU32Be(self: *Checksum, val: u32) void {
        self.sum += (val >> 16) & 0xffff;
        self.sum += val & 0xffff;
        self.foldOnce();
    }

    /// Feed a byte slice as big-endian 16-bit words; an odd trailing byte is
    /// zero-padded on the right per RFC 1071 Section 4.1.
    pub fn update(self: *Checksum, data: []const u8) void {
        var i: usize = 0;
        while (data.len - i >= 2) : (i += 2) {
            const word = (@as(u32, data[i]) << 8) | @as(u32, data[i + 1]);
            self.sum += word;
            if ((self.sum & 0x8000_0000) != 0) {
                self.foldOnce();
            }
        }
        if (i < data.len) {
            self.sum += @as(u32, data[i]) << 8;
        }
        self.foldOnce();
    }

    /// Fold carries and return the one's complement 16-bit checksum.
    pub fn finalize(self: *const Checksum) u16 {
        var s = self.sum;
        while ((s >> 16) != 0) {
            s = (s & 0xffff) + (s >> 16);
        }
        return @truncate(~s);
    }

    fn foldOnce(self: *Checksum) void {
        self.sum = (self.sum & 0xffff) + (self.sum >> 16);
    }
};

/// Compute the 16-bit RFC 1071 checksum over `data`.
pub fn internetChecksum(data: []const u8) u16 {
    var acc: Checksum = .{};
    acc.update(data);
    return acc.finalize();
}

/// Verify that `data` (including its checksum field) sums to 0xFFFF (finalize == 0).
pub fn verifyChecksum(data: []const u8) bool {
    return internetChecksum(data) == 0;
}

/// Compute IPv4 transport pseudo-header + payload checksum for UDP or TCP.
pub fn pseudoHeaderChecksum(
    src: types.Ipv4Addr,
    dst: types.Ipv4Addr,
    protocol: u8,
    payload: []const u8,
) u16 {
    var acc: Checksum = .{};
    acc.update(&src.octets);
    acc.update(&dst.octets);
    acc.updateU16Be(@as(u16, protocol));
    acc.updateU16Be(@truncate(payload.len));
    acc.update(payload);
    return acc.finalize();
}

/// Compute RFC 8200 Section 8.1 IPv6 upper-layer pseudo-header + payload checksum
/// for ICMPv6 (58), UDP (17), or TCP (6).
pub fn pseudoHeaderChecksumV6(
    src: [16]u8,
    dst: [16]u8,
    next_header: u8,
    payload: []const u8,
) u16 {
    var acc: Checksum = .{};
    acc.update(&src);
    acc.update(&dst);
    acc.updateU32Be(@truncate(payload.len));
    acc.updateU32Be(@as(u32, next_header));
    acc.update(payload);
    return acc.finalize();
}

/// Compute UDP checksum per RFC 768 (a computed 0x0000 is transmitted as 0xFFFF).
pub fn udpChecksum(src: types.Ipv4Addr, dst: types.Ipv4Addr, udp_segment: []const u8) u16 {
    const csum = pseudoHeaderChecksum(src, dst, 17, udp_segment);
    return if (csum == 0) 0xffff else csum;
}

/// Compute IPv6 UDP checksum per RFC 8200 Section 8.1 (zero checksum transmitted as 0xFFFF).
pub fn udpChecksumV6(src: [16]u8, dst: [16]u8, udp_segment: []const u8) u16 {
    const csum = pseudoHeaderChecksumV6(src, dst, 17, udp_segment);
    return if (csum == 0) 0xffff else csum;
}

test "checksum handles empty, odd-length, RFC 1071 vector, and oversized pseudo-header safely" {
    try std.testing.expectEqual(@as(u16, 0xFFFF), internetChecksum(&.{}));
    const rfc_vec = [_]u8{ 0x00, 0x01, 0xf2, 0x03, 0xf4, 0xf5, 0xf6, 0xf7 };
    const csum = internetChecksum(&rfc_vec);
    var with_sum: [10]u8 = undefined;
    @memcpy(with_sum[0..8], &rfc_vec);
    std.mem.writeInt(u16, with_sum[8..10], csum, .big);
    try std.testing.expect(verifyChecksum(&with_sum));

    // Odd trailing byte.
    try std.testing.expectEqual(@as(u16, ~@as(u16, 0x1200)), internetChecksum(&[_]u8{0x12}));

    // Payload exceeding 65535 bytes must not panic in pseudoHeaderChecksum.
    const big: [65536]u8 = @splat(0);
    _ = pseudoHeaderChecksum(types.Ipv4Addr.unspecified, types.Ipv4Addr.unspecified, 17, &big);
}
