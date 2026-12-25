//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Off-target crypto stand-ins. None of this is secure and none of it ever
//! reaches silicon: it exists so the host suite can exercise the AEAD
//! contract (ciphertext||tag layout, tamper detection) and a reproducible
//! entropy stream without linking TF-PSA-Crypto.
//!
//! The C spelled SHA-256 out longhand as a FIPS 180-4 reference; `std.crypto`
//! is the same function, so the port calls that instead of carrying a second
//! copy of the compression rounds.

const std = @import("std");
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Limits = vocab.Limits;

/// Scratch budget shared by the keystream and tag helpers. Matches the C's
/// `k_ra8_psa_fake_scratch_bytes`, which the host AEAD tests pin.
const scratch_bytes: usize = 256;

pub fn sha256(input: []const u8, out: *[Limits.sha256_len]u8) void {
    std.crypto.hash.sha2.Sha256.hash(input, out, .{});
}

/// Append as much of `src` as still fits, exactly as the C's bounded
/// `while (i < len && off < sizeof buf)` copies did. Truncation is the
/// documented behaviour, not an error.
fn appendClamped(buffer: []u8, offset: usize, src: []const u8) usize {
    const room = buffer.len - offset;
    const take = @min(room, src.len);
    @memcpy(buffer[offset..][0..take], src[0..take]);
    return offset + take;
}

/// Tag = SHA-256(key || nonce || aad || cipher) truncated to 16 bytes.
fn tag(
    key: []const u8,
    nonce: []const u8,
    aad: []const u8,
    cipher: []const u8,
    out: *[Limits.gcm_tag_len]u8,
) void {
    var buffer: [scratch_bytes]u8 = undefined;
    defer std.crypto.secureZero(u8, &buffer);
    var offset: usize = 0;
    offset = appendClamped(&buffer, offset, key);
    offset = appendClamped(&buffer, offset, nonce);
    offset = appendClamped(&buffer, offset, aad);
    offset = appendClamped(&buffer, offset, cipher);

    var digest: [Limits.sha256_len]u8 = undefined;
    defer std.crypto.secureZero(u8, &digest);
    sha256(buffer[0..offset], &digest);
    out.* = digest[0..Limits.gcm_tag_len].*;
}

/// Counter-mode keystream over SHA-256(key || nonce || be32(counter)).
fn keystream(key: []const u8, nonce: []const u8, destination: []u8) void {
    var seed: [scratch_bytes]u8 = undefined;
    defer std.crypto.secureZero(u8, &seed);
    var offset: usize = 0;
    offset = appendClamped(&seed, offset, key);
    offset = appendClamped(&seed, offset, nonce);
    std.debug.assert(offset + @sizeOf(u32) <= seed.len);

    var block: [Limits.sha256_len]u8 = undefined;
    defer std.crypto.secureZero(u8, &block);
    var counter: u32 = 0;
    var produced: usize = 0;
    while (produced < destination.len) : (counter += 1) {
        std.mem.writeInt(u32, seed[offset..][0..4], counter, .big);
        sha256(seed[0 .. offset + @sizeOf(u32)], &block);
        const take = @min(destination.len - produced, block.len);
        @memcpy(destination[produced..][0..take], block[0..take]);
        produced += take;
    }
}

/// Encrypt = plaintext XOR keystream, then append the tag over the ciphertext.
/// `out` must hold `plain.len + Limits.gcm_tag_len` bytes.
pub fn aeadEncrypt(
    key: []const u8,
    nonce: []const u8,
    aad: []const u8,
    plain: []const u8,
    out: []u8,
) u16 {
    if (plain.len > scratch_bytes) return Err.invalid_size;
    if (plain.len != 0) {
        var pad: [scratch_bytes]u8 = undefined;
        defer std.crypto.secureZero(u8, pad[0..plain.len]);
        keystream(key, nonce, pad[0..plain.len]);
        for (out[0..plain.len], plain, pad[0..plain.len]) |*dst, src, mask| {
            dst.* = src ^ mask;
        }
    }
    var computed: [Limits.gcm_tag_len]u8 = undefined;
    tag(key, nonce, aad, out[0..plain.len], &computed);
    @memcpy(out[plain.len..][0..Limits.gcm_tag_len], &computed);
    return Err.ok;
}

/// Verify the trailing tag, then recover the plaintext. `cipher` is
/// ciphertext||tag and `out` holds `cipher.len - Limits.gcm_tag_len` bytes.
pub fn aeadDecrypt(
    key: []const u8,
    nonce: []const u8,
    aad: []const u8,
    cipher: []const u8,
    out: []u8,
) u16 {
    if (cipher.len < Limits.gcm_tag_len) return Err.invalid_size;
    const plain_len = cipher.len - Limits.gcm_tag_len;
    var expected: [Limits.gcm_tag_len]u8 = undefined;
    defer std.crypto.secureZero(u8, &expected);
    tag(key, nonce, aad, cipher[0..plain_len], &expected);
    if (!std.crypto.timing_safe.eql(
        [Limits.gcm_tag_len]u8,
        expected,
        cipher[plain_len..][0..Limits.gcm_tag_len].*,
    )) {
        if (plain_len <= out.len) std.crypto.secureZero(u8, out[0..plain_len]);
        return Err.crc_mismatch;
    }

    if (plain_len > scratch_bytes) return Err.invalid_size;
    if (plain_len != 0) {
        var pad: [scratch_bytes]u8 = undefined;
        defer std.crypto.secureZero(u8, pad[0..plain_len]);
        keystream(key, nonce, pad[0..plain_len]);
        for (out[0..plain_len], cipher[0..plain_len], pad[0..plain_len]) |*dst, src, mask| {
            dst.* = src ^ mask;
        }
    }
    return Err.ok;
}

/// xorshift32 (Marsaglia 2003, row y[13,17,5]). The C held this state in a
/// function-local `static`, so it deliberately survives init/deinit cycles
/// and the host tests see one continuous stream per process.
pub const Rng = struct {
    state: u32 = 0xACE1ACE1,

    pub fn fill(self: *Rng, destination: []u8) void {
        for (destination) |*byte| {
            var x = self.state;
            x ^= x << 13;
            x ^= x >> 17;
            x ^= x << 5;
            self.state = x;
            byte.* = @truncate(x);
        }
    }
};

const tag_len = 16;

fn hex(comptime s: []const u8) [s.len / 2]u8 {
    var out: [s.len / 2]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, s) catch unreachable;
    return out;
}

test "sha256 matches the FIPS 180-4 empty-string vector" {
    var digest: [32]u8 = undefined;
    sha256("", &digest);
    try std.testing.expectEqualSlices(
        u8,
        &hex("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
        &digest,
    );
}

test "sha256 matches the abc vector" {
    var digest: [32]u8 = undefined;
    sha256("abc", &digest);
    try std.testing.expectEqualSlices(
        u8,
        &hex("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
        &digest,
    );
}

test "sha256 spans the 55, 56 and 64 byte padding boundaries" {
    // The C picked one or two tail blocks on `remaining < 56`; each of these
    // lands on a different side of that decision.
    inline for (.{ 55, 56, 64, 119, 120 }) |len| {
        var input: [len]u8 = undefined;
        for (&input, 0..) |*byte, i| byte.* = @truncate(i);
        var mine: [32]u8 = undefined;
        sha256(&input, &mine);
        var reference: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(&input, &reference, .{});
        try std.testing.expectEqualSlices(u8, &reference, &mine);
    }
}

test "keystream is deterministic and key-dependent" {
    var a: [70]u8 = undefined;
    var b: [70]u8 = undefined;
    keystream("key", "nonce-123456", &a);
    keystream("key", "nonce-123456", &b);
    try std.testing.expectEqualSlices(u8, &a, &b);

    var other: [70]u8 = undefined;
    keystream("kez", "nonce-123456", &other);
    try std.testing.expect(!std.mem.eql(u8, &a, &other));
}

test "keystream crosses the 32 byte block boundary" {
    // 70 bytes needs three SHA-256 blocks, so a counter bug shows up as a
    // repeat at offset 32.
    var stream: [70]u8 = undefined;
    keystream("k", "n", &stream);
    try std.testing.expect(!std.mem.eql(u8, stream[0..32], stream[32..64]));
}

test "tag truncates the digest to 16 bytes" {
    var computed: [tag_len]u8 = undefined;
    tag("k", "n", "a", "c", &computed);
    var digest: [32]u8 = undefined;
    var buffer: [4]u8 = undefined;
    @memcpy(&buffer, "knac");
    sha256(&buffer, &digest);
    try std.testing.expectEqualSlices(u8, digest[0..tag_len], &computed);
}

test "tag changes with every input it covers" {
    var base: [tag_len]u8 = undefined;
    tag("key", "nonce", "aad", "cipher", &base);
    inline for (.{
        .{ "KEY", "nonce", "aad", "cipher" },
        .{ "key", "NONCE", "aad", "cipher" },
        .{ "key", "nonce", "AAD", "cipher" },
        .{ "key", "nonce", "aad", "CIPHER" },
    }) |case| {
        var other: [tag_len]u8 = undefined;
        tag(case[0], case[1], case[2], case[3], &other);
        try std.testing.expect(!std.mem.eql(u8, &base, &other));
    }
}

test "aead round-trips and recovers the plaintext" {
    const plain = "the quick brown fox";
    var sealed: [plain.len + tag_len]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), aeadEncrypt("key", "nonce", "aad", plain, &sealed));

    var opened: [plain.len]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), aeadDecrypt("key", "nonce", "aad", &sealed, &opened));
    try std.testing.expectEqualSlices(u8, plain, &opened);
}

test "aead ciphertext is not the plaintext" {
    const plain = "the quick brown fox";
    var sealed: [plain.len + tag_len]u8 = undefined;
    _ = aeadEncrypt("key", "nonce", "aad", plain, &sealed);
    try std.testing.expect(!std.mem.eql(u8, plain, sealed[0..plain.len]));
}

test "aead rejects a tampered tag, ciphertext, aad or nonce" {
    const plain = "payload";
    var sealed: [plain.len + tag_len]u8 = undefined;
    _ = aeadEncrypt("key", "nonce", "aad", plain, &sealed);
    var opened: [plain.len]u8 = undefined;

    var flipped_tag = sealed;
    flipped_tag[plain.len] ^= 0x01;
    try std.testing.expectEqual(
        @as(u16, 0x405),
        aeadDecrypt("key", "nonce", "aad", &flipped_tag, &opened),
    );

    var flipped_body = sealed;
    flipped_body[0] ^= 0x01;
    try std.testing.expectEqual(
        @as(u16, 0x405),
        aeadDecrypt("key", "nonce", "aad", &flipped_body, &opened),
    );

    try std.testing.expectEqual(
        @as(u16, 0x405),
        aeadDecrypt("key", "nonce", "AAD", &sealed, &opened),
    );
    try std.testing.expectEqual(
        @as(u16, 0x405),
        aeadDecrypt("key", "NONCE", "aad", &sealed, &opened),
    );
}

test "aead handles an empty plaintext as tag only" {
    var sealed: [tag_len]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), aeadEncrypt("key", "nonce", "aad", "", &sealed));
    var opened: [0]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), aeadDecrypt("key", "nonce", "aad", &sealed, &opened));
}

test "aead refuses a plaintext past the scratch budget" {
    var plain: [scratch_bytes + 1]u8 = undefined;
    @memset(&plain, 0xAB);
    var sealed: [plain.len + tag_len]u8 = undefined;
    try std.testing.expectEqual(
        @as(u16, 0x105),
        aeadEncrypt("key", "nonce", "aad", &plain, &sealed),
    );
}

test "tag truncation past the scratch budget is documented, not an error" {
    // The C appended each field only while `off < sizeof buf`, so two inputs
    // that differ beyond 256 bytes share a tag. Pinned so the port cannot
    // quietly "fix" it into a behaviour change.
    var long_a: [400]u8 = undefined;
    var long_b: [400]u8 = undefined;
    @memset(&long_a, 0x11);
    @memset(&long_b, 0x11);
    long_b[399] = 0x22;
    var tag_a: [tag_len]u8 = undefined;
    var tag_b: [tag_len]u8 = undefined;
    tag("k", "n", "", &long_a, &tag_a);
    tag("k", "n", "", &long_b, &tag_b);
    try std.testing.expectEqualSlices(u8, &tag_a, &tag_b);
}

test "xorshift32 is reproducible from a fresh generator" {
    var first: Rng = .{};
    var second: Rng = .{};
    var a: [32]u8 = undefined;
    var b: [32]u8 = undefined;
    first.fill(&a);
    second.fill(&b);
    try std.testing.expectEqualSlices(u8, &a, &b);
}

test "xorshift32 advances rather than repeating" {
    var rng: Rng = .{};
    var a: [16]u8 = undefined;
    var b: [16]u8 = undefined;
    rng.fill(&a);
    rng.fill(&b);
    try std.testing.expect(!std.mem.eql(u8, &a, &b));
}

test "xorshift32 matches the Marsaglia y[13,17,5] sequence" {
    var rng: Rng = .{};
    var state: u32 = 0xACE1ACE1;
    var expected: [8]u8 = undefined;
    for (&expected) |*byte| {
        state ^= state << 13;
        state ^= state >> 17;
        state ^= state << 5;
        byte.* = @truncate(state);
    }
    var got: [8]u8 = undefined;
    rng.fill(&got);
    try std.testing.expectEqualSlices(u8, &expected, &got);
}

test "xorshift32 never stalls on zero" {
    var rng: Rng = .{};
    var seen_nonzero = false;
    var out: [64]u8 = undefined;
    rng.fill(&out);
    for (out) |byte| {
        if (byte != 0) seen_nonzero = true;
    }
    try std.testing.expect(seen_nonzero);
}

test "aead decrypt wipes output buffer on tampered tag" {
    const plain = "secret-telemetry";
    var sealed: [plain.len + tag_len]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), aeadEncrypt("key", "nonce", "aad", plain, &sealed));
    sealed[sealed.len - 1] ^= 0x80;

    var opened: [plain.len]u8 = @splat(0xEE);
    try std.testing.expectEqual(@as(u16, 0x405), aeadDecrypt("key", "nonce", "aad", &sealed, &opened));
    for (opened) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "aead decrypt rejects a ciphertext shorter than the tag without underflow" {
    var short: [tag_len - 1]u8 = @splat(0x55);
    var opened: [16]u8 = @splat(0xEE);
    try std.testing.expectEqual(@as(u16, 0x105), aeadDecrypt("key", "nonce", "aad", &short, &opened));
}
