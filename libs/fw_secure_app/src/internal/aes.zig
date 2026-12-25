//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! AES-128 / AES-256 block encryption, FIPS 197, and nothing else.
//!
//! This is the compact reference shape the C carried: one 256-byte S-box and
//! the round transforms computed on the fly, rather than the four 1 KiB
//! T-tables a speed-first implementation uses. The secure-side archive is
//! linked into every app, so the .rodata footprint matters more here than
//! throughput: CMAC authenticates a wrapped-key blob of at most 256 bytes,
//! once, at import time.
//!
//! Encryption only. CMAC never needs the inverse cipher, so there is no
//! decrypt path to keep correct or to test.

const std = @import("std");

/// AES dimensions, FIPS 197 Sec 5.
pub const Dim = struct {
    /// Block size, which is also the CMAC tag length.
    pub const block_bytes: usize = 16;
    /// Bytes per key-schedule word.
    pub const word_bytes: usize = 4;
    /// Columns in the state.
    pub const state_cols: usize = 4;
    /// Round-key bytes for AES-256: 16 * (14 + 1).
    pub const max_round_key_bytes: usize = 240;
};

/// The GF(2^8) reduction polynomial, FIPS 197 Sec 4.2.
const field_poly: u8 = 0x1b;

/// One AES block.
pub const Block = [Dim.block_bytes]u8;

/// The key lengths this cipher accepts.
pub const KeyLen = enum {
    aes_128,
    aes_256,

    /// Key words (Nk): 4 for AES-128, 8 for AES-256.
    pub fn words(self: KeyLen) usize {
        return switch (self) {
            .aes_128 => 4,
            .aes_256 => 8,
        };
    }

    /// Round count (Nr): 10 for AES-128, 14 for AES-256.
    pub fn rounds(self: KeyLen) usize {
        return switch (self) {
            .aes_128 => 10,
            .aes_256 => 14,
        };
    }

    /// Key length in bytes.
    pub fn bytes(self: KeyLen) usize {
        return self.words() * Dim.word_bytes;
    }

    /// The `KeyLen` for a raw key of `len` bytes, or null when `len` is
    /// neither 16 nor 32.
    pub fn fromBytes(len: usize) ?KeyLen {
        return switch (len) {
            16 => .aes_128,
            32 => .aes_256,
            else => null,
        };
    }
};

/// The FIPS 197 Fig. 7 substitution table.
const sbox = [256]u8{
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
};

/// Multiply a byte by x in GF(2^8), FIPS 197 Sec 4.2, without secret-dependent branching.
pub fn xtime(value: u8) u8 {
    const mask: u8 = 0 -% (value >> 7);
    return (value << 1) ^ (field_poly & mask);
}

/// An expanded key schedule, valid for one key length.
///
/// The buffer is sized for AES-256 whichever length is in use; `used` is the
/// live prefix, so the unused tail of an AES-128 schedule is never read.
pub const Schedule = struct {
    bytes: [Dim.max_round_key_bytes]u8,
    key_len: KeyLen,

    /// Expand `key` into the full round-key schedule, FIPS 197 Sec 5.2.
    ///
    /// `key.len` selects the variant and must be 16 or 32; any other length is
    /// a caller bug, not a runtime outcome, so it asserts.
    pub fn init(key: []const u8) Schedule {
        const key_len = KeyLen.fromBytes(key.len) orelse unreachable;
        var self = Schedule{ .bytes = undefined, .key_len = key_len };

        const nk = key_len.words();
        const total_words = Dim.state_cols * (key_len.rounds() + 1);
        @memcpy(self.bytes[0..key.len], key);

        var rcon: u8 = 1;
        var t: [Dim.word_bytes]u8 = undefined;
        defer std.crypto.secureZero(u8, &t);
        var i: usize = nk;
        while (i < total_words) : (i += 1) {
            @memcpy(&t, self.bytes[(i - 1) * Dim.word_bytes ..][0..Dim.word_bytes]);

            if (i % nk == 0) {
                const first = t[0];
                t[0] = sbox[t[1]] ^ rcon;
                t[1] = sbox[t[2]];
                t[2] = sbox[t[3]];
                t[3] = sbox[first];
                rcon = xtime(rcon);
            } else if (nk > 6 and i % nk == 4) {
                // AES-256 only: the extra SubWord a quarter of the way through
                // each key block.
                for (&t) |*byte| byte.* = sbox[byte.*];
            }

            const prev = self.bytes[(i - nk) * Dim.word_bytes ..][0..Dim.word_bytes];
            const out = self.bytes[i * Dim.word_bytes ..][0..Dim.word_bytes];
            for (out, prev, t) |*dst, a, b| dst.* = a ^ b;
        }
        return self;
    }

    /// The round keys actually in use, `16 * (rounds + 1)` bytes.
    pub fn used(self: *const Schedule) []const u8 {
        return self.bytes[0 .. Dim.block_bytes * (self.key_len.rounds() + 1)];
    }

    /// Wipe the schedule. Round keys recover the key, so a caller that is done
    /// with one clears it rather than letting it sit on the stack.
    pub fn deinit(self: *Schedule) void {
        std.crypto.secureZero(u8, &self.bytes);
    }
};

/// SubBytes then ShiftRows, in place, FIPS 197 Sec 5.1.1 and 5.1.2.
///
/// The state is column-major: byte `4*c + r` is row `r` of column `c`.
fn subShift(state: *Block) void {
    for (state) |*byte| byte.* = sbox[byte.*];

    var shifted: Block = undefined;
    defer std.crypto.secureZero(u8, &shifted);
    for (0..Dim.state_cols) |r| {
        for (0..Dim.state_cols) |c| {
            shifted[(c * Dim.state_cols) + r] = state[(((c + r) & 3) * Dim.state_cols) + r];
        }
    }
    state.* = shifted;
}

/// MixColumns, in place, FIPS 197 Sec 5.1.3.
fn mixColumns(state: *Block) void {
    for (0..Dim.state_cols) |c| {
        const col = state[c * Dim.state_cols ..][0..Dim.state_cols];
        const a0 = col[0];
        const a1 = col[1];
        const a2 = col[2];
        const a3 = col[3];
        col[0] = xtime(a0) ^ xtime(a1) ^ a1 ^ a2 ^ a3;
        col[1] = a0 ^ xtime(a1) ^ xtime(a2) ^ a2 ^ a3;
        col[2] = a0 ^ a1 ^ xtime(a2) ^ xtime(a3) ^ a3;
        col[3] = xtime(a0) ^ a0 ^ a1 ^ a2 ^ xtime(a3);
    }
}

/// Encrypt one block under `schedule`, FIPS 197 Sec 5.1.
pub fn encryptBlock(schedule: *const Schedule, in: Block) Block {
    const rk = schedule.used();
    const rounds = schedule.key_len.rounds();

    var state: Block = undefined;
    for (&state, in, rk[0..Dim.block_bytes]) |*dst, a, b| dst.* = a ^ b;

    var round: usize = 1;
    while (round <= rounds) : (round += 1) {
        subShift(&state);
        if (round != rounds) mixColumns(&state);
        const round_key = rk[round * Dim.block_bytes ..][0..Dim.block_bytes];
        for (&state, round_key) |*dst, k| dst.* ^= k;
    }
    return state;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const aes = @import("aes.zig");

    /// FIPS 197 Appendix B / C.1 AES-128: key 000102...0f, plaintext 00112233...
    const fips_key_128 = [16]u8{
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
        0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f,
    };

    /// FIPS 197 Appendix C.3 AES-256 key.
    const fips_key_256 = [32]u8{
        0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
        0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f,
        0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
        0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f,
    };

    /// The plaintext both appendices use.
    const fips_plaintext = [16]u8{
        0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
        0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
    };

    test "AES-128 matches the FIPS 197 C.1 known answer" {
        var schedule = aes.Schedule.init(&fips_key_128);
        defer schedule.deinit();
        const expected = [16]u8{
            0x69, 0xc4, 0xe0, 0xd8, 0x6a, 0x7b, 0x04, 0x30,
            0xd8, 0xcd, 0xb7, 0x80, 0x70, 0xb4, 0xc5, 0x5a,
        };
        try std.testing.expectEqual(expected, aes.encryptBlock(&schedule, fips_plaintext));
    }

    test "AES-256 matches the FIPS 197 C.3 known answer" {
        var schedule = aes.Schedule.init(&fips_key_256);
        defer schedule.deinit();
        const expected = [16]u8{
            0x8e, 0xa2, 0xb7, 0xca, 0x51, 0x67, 0x45, 0xbf,
            0xea, 0xfc, 0x49, 0x90, 0x4b, 0x49, 0x60, 0x89,
        };
        try std.testing.expectEqual(expected, aes.encryptBlock(&schedule, fips_plaintext));
    }

    test "the two key lengths give different ciphertext for one plaintext" {
        var s128 = aes.Schedule.init(&fips_key_128);
        defer s128.deinit();
        var s256 = aes.Schedule.init(&fips_key_256);
        defer s256.deinit();
        try std.testing.expect(!std.mem.eql(
            u8,
            &aes.encryptBlock(&s128, fips_plaintext),
            &aes.encryptBlock(&s256, fips_plaintext),
        ));
    }

    test "one flipped plaintext bit changes about half the ciphertext bits" {
        var schedule = aes.Schedule.init(&fips_key_128);
        defer schedule.deinit();
        const base = aes.encryptBlock(&schedule, fips_plaintext);
        var flipped = fips_plaintext;
        flipped[0] ^= 1;
        const other = aes.encryptBlock(&schedule, flipped);

        var differing: usize = 0;
        for (base, other) |a, b| differing += @popCount(a ^ b);
        // 64 of 128 bits is the ideal; the band is wide enough that only a
        // genuinely broken cipher falls outside it.
        try std.testing.expect(differing > 40 and differing < 88);
    }

    test "KeyLen accepts 16 and 32 and nothing else" {
        try std.testing.expectEqual(aes.KeyLen.aes_128, aes.KeyLen.fromBytes(16).?);
        try std.testing.expectEqual(aes.KeyLen.aes_256, aes.KeyLen.fromBytes(32).?);
        for ([_]usize{ 0, 1, 15, 17, 24, 31, 33, 64 }) |len| {
            try std.testing.expect(aes.KeyLen.fromBytes(len) == null);
        }
    }

    test "round counts and key lengths follow FIPS 197" {
        try std.testing.expectEqual(@as(usize, 10), aes.KeyLen.aes_128.rounds());
        try std.testing.expectEqual(@as(usize, 14), aes.KeyLen.aes_256.rounds());
        try std.testing.expectEqual(@as(usize, 4), aes.KeyLen.aes_128.words());
        try std.testing.expectEqual(@as(usize, 8), aes.KeyLen.aes_256.words());
        try std.testing.expectEqual(@as(usize, 16), aes.KeyLen.aes_128.bytes());
        try std.testing.expectEqual(@as(usize, 32), aes.KeyLen.aes_256.bytes());
    }

    test "the schedule exposes only the round keys its variant uses" {
        var s128 = aes.Schedule.init(&fips_key_128);
        defer s128.deinit();
        var s256 = aes.Schedule.init(&fips_key_256);
        defer s256.deinit();
        try std.testing.expectEqual(@as(usize, 16 * 11), s128.used().len);
        try std.testing.expectEqual(@as(usize, 16 * 15), s256.used().len);
        try std.testing.expectEqual(aes.Dim.max_round_key_bytes, s256.used().len);
    }

    test "the schedule starts with the key itself" {
        var schedule = aes.Schedule.init(&fips_key_256);
        defer schedule.deinit();
        try std.testing.expectEqualSlices(u8, &fips_key_256, schedule.used()[0..32]);
    }

    test "the FIPS 197 A.1 first expanded words" {
        // Appendix A.1 expands 2b7e1516... ; w[4] is a0fafe17.
        const key = [16]u8{
            0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6,
            0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c,
        };
        var schedule = aes.Schedule.init(&key);
        defer schedule.deinit();
        try std.testing.expectEqualSlices(
            u8,
            &[_]u8{ 0xa0, 0xfa, 0xfe, 0x17, 0x88, 0x54, 0x2c, 0xb1 },
            schedule.used()[16..24],
        );
    }

    test "deinit wipes the schedule" {
        var schedule = aes.Schedule.init(&fips_key_256);
        schedule.deinit();
        for (schedule.bytes) |byte| try std.testing.expectEqual(@as(u8, 0), byte);
    }

    test "xtime doubles in GF(2^8) and reduces on overflow" {
        try std.testing.expectEqual(@as(u8, 0x02), aes.xtime(0x01));
        try std.testing.expectEqual(@as(u8, 0xfe), aes.xtime(0x7f));
        // High bit set: shift out, then fold in the reduction polynomial.
        try std.testing.expectEqual(@as(u8, field_poly), aes.xtime(0x80));
        try std.testing.expectEqual(@as(u8, 0x1b ^ 0x02), aes.xtime(0x81));
        try std.testing.expectEqual(@as(u8, 0x00), aes.xtime(0x00));
    }

    test "encryption is deterministic" {
        var schedule = aes.Schedule.init(&fips_key_128);
        defer schedule.deinit();
        const first = aes.encryptBlock(&schedule, fips_plaintext);
        const second = aes.encryptBlock(&schedule, fips_plaintext);
        try std.testing.expectEqual(first, second);
    }

    test "the block size is the AES block size" {
        try std.testing.expectEqual(@as(usize, 16), aes.Dim.block_bytes);
        try std.testing.expectEqual(@as(usize, 16), @sizeOf(aes.Block));
    }

    test "branchless xtime agrees with FIPS 197 for every byte value" {
        for (0..256) |v| {
            const b: u8 = @intCast(v);
            const expected: u8 = if ((b & 0x80) != 0) (b << 1) ^ field_poly else (b << 1);
            try std.testing.expectEqual(expected, aes.xtime(b));
        }
    }
};
