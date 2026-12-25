//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The root-of-trust decisions, with none of the cryptography in them.
//!
//! What a signed image is (`[ body ][ Trailer ]`), which trailers are
//! well-formed, how the anti-rollback version is bound into the signed
//! material, and how two digests are compared without leaking where they
//! first differ. The hash and the ECDSA verify live behind the C seam in
//! `rot.zig`; everything here is decidable with no engine at all, which
//! is what lets the suite below drive it.

const std = @import("std");

/// Fixed byte lengths of the cryptographic fields in a signed image.
/// SHA-256 digest (FIPS 180-4), raw `r || s` ECDSA-P256 signature
/// (FIPS 186-4), uncompressed P-256 public key `0x04 || X || Y`
/// (SEC1 v2 Sec 2.3.3).
pub const Size = struct {
    pub const digest_bytes: u32 = 32;
    pub const sig_bytes: u32 = 64;
    pub const pubkey_bytes: u32 = 65;
};

/// Trailer magic, format version, and the body-length sanity cap. The 1 MiB
/// cap exceeds both the largest DFU slot image and the Non-Secure MRAM
/// partition while bounding the hash loop, so a corrupt `body_len` cannot
/// drive an unbounded read.
pub const Format = struct {
    pub const trailer_magic: u32 = 0x524F5431; // "ROT1"
    pub const version: u32 = 1;
    pub const body_max: u32 = 0x0010_0000;
};

/// The authenticity trailer that follows a signed image body. Laid out to
/// match the `ra8_rot_trailer_t` ABI layout verified by the comptime block below.
pub const Trailer = extern struct {
    magic: u32,
    version: u32,
    img_version: u32,
    body_len: u32,
    sig_len: u32,
    digest: [Size.digest_bytes]u8,
    sig: [Size.sig_bytes]u8,
};

comptime {
    const want = (5 * @sizeOf(u32)) + Size.digest_bytes + Size.sig_bytes;
    if (@sizeOf(Trailer) != want) @compileError("ra8_rot_trailer_t must have no implicit padding");
    if (@offsetOf(Trailer, "digest") != 5 * @sizeOf(u32)) @compileError("digest must follow the five metadata words");
    if (@offsetOf(Trailer, "sig") != (5 * @sizeOf(u32)) + Size.digest_bytes) @compileError("sig must follow the digest");
}

/// Why a trailer was refused before any hashing happened. Every value other
/// than `ok` is a default-deny: the caller must not launch.
pub const Verdict = enum {
    ok,
    /// Magic or format version wrong: a missing or malformed trailer.
    malformed,
    /// `body_len` zero, past the cap, or disagreeing with the trailer.
    bad_body_len,
    /// `sig_len` zero or wider than an ECDSA-P256 signature.
    bad_sig_len,
};

/// Screen a trailer's own fields against the body it claims to cover. Pure:
/// it reads no image bytes and runs no engine, so the whole default-deny
/// decision table is reachable without crypto.
pub fn screen(trailer: *const Trailer, body_len: u32) Verdict {
    if (trailer.magic != Format.trailer_magic or trailer.version != Format.version) {
        return .malformed;
    }
    if (body_len == 0 or body_len > Format.body_max or trailer.body_len != body_len) {
        return .bad_body_len;
    }
    if (trailer.sig_len == 0 or trailer.sig_len > Size.sig_bytes) {
        return .bad_sig_len;
    }
    return .ok;
}

/// Byte offset of the trailer for a body of `body_len`, or null when the
/// length is outside `(0, body_max]`. The layout contract stated once, so
/// callers express it instead of open-coding a pointer add.
pub fn trailerOffset(body_len: u32) ?u32 {
    if (body_len == 0 or body_len > Format.body_max) return null;
    return body_len;
}

/// Constant-time equality: folds the XOR of every byte pair into an
/// accumulator so the time does not depend on where the first difference
/// sits. Empty and length-mismatched inputs are refused rather than
/// trivially equal, which keeps a zero-length compare from reading as a
/// match.
pub fn equalConstantTime(a: []const u8, b: []const u8) bool {
    if (a.len == 0 or a.len != b.len) return false;
    switch (a.len) {
        16 => return std.crypto.timing_safe.eql([16]u8, a[0..16].*, b[0..16].*),
        32 => return std.crypto.timing_safe.eql([32]u8, a[0..32].*, b[0..32].*),
        48 => return std.crypto.timing_safe.eql([48]u8, a[0..48].*, b[0..48].*),
        64 => return std.crypto.timing_safe.eql([64]u8, a[0..64].*, b[0..64].*),
        else => {},
    }
    var diff: u8 = 0;
    for (a, b) |lhs, rhs| diff |= lhs ^ rhs;
    std.mem.doNotOptimizeAway(&diff);
    return diff == 0;
}

/// The bytes the signature is actually asserted over: the little-endian
/// `img_version` followed by the body digest. Binding the version in means a
/// forged `img_version` riding on a validly-signed body no longer verifies,
/// so an attacker holding an older signed image cannot raise the field to
/// defeat anti-rollback. The signer `scripts/secrets/rot_sign.py` builds the
/// identical material.
pub fn signedMaterial(img_version: u32, digest: [Size.digest_bytes]u8) [@sizeOf(u32) + Size.digest_bytes]u8 {
    var combined: [@sizeOf(u32) + Size.digest_bytes]u8 = undefined;
    std.mem.writeInt(u32, combined[0..@sizeOf(u32)], img_version, .little);
    @memcpy(combined[@sizeOf(u32)..], &digest);
    return combined;
}

const rot = @This();

fn signedTrailer(body_len: u32) rot.Trailer {
    return .{
        .magic = rot.Format.trailer_magic,
        .version = rot.Format.version,
        .img_version = 7,
        .body_len = body_len,
        .sig_len = rot.Size.sig_bytes,
        .digest = @splat(0xAB),
        .sig = @splat(0xCD),
    };
}

test "a well-formed trailer passes the screen" {
    const trailer = signedTrailer(256);
    try std.testing.expectEqual(rot.Verdict.ok, rot.screen(&trailer, 256));
}

test "a wrong magic or format version is a malformed trailer" {
    var trailer = signedTrailer(256);
    trailer.magic = rot.Format.trailer_magic ^ 1;
    try std.testing.expectEqual(rot.Verdict.malformed, rot.screen(&trailer, 256));

    trailer = signedTrailer(256);
    trailer.version = rot.Format.version + 1;
    try std.testing.expectEqual(rot.Verdict.malformed, rot.screen(&trailer, 256));
}

test "body_len is refused at zero, past the cap, and when the trailer disagrees" {
    const trailer = signedTrailer(256);
    try std.testing.expectEqual(rot.Verdict.bad_body_len, rot.screen(&signedTrailer(0), 0));
    try std.testing.expectEqual(
        rot.Verdict.bad_body_len,
        rot.screen(&signedTrailer(rot.Format.body_max + 1), rot.Format.body_max + 1),
    );
    // Same trailer, a body one byte longer than it claims to cover.
    try std.testing.expectEqual(rot.Verdict.bad_body_len, rot.screen(&trailer, 257));
}

test "sig_len is refused at zero and past an ECDSA-P256 signature" {
    var trailer = signedTrailer(256);
    trailer.sig_len = 0;
    try std.testing.expectEqual(rot.Verdict.bad_sig_len, rot.screen(&trailer, 256));

    trailer.sig_len = rot.Size.sig_bytes + 1;
    try std.testing.expectEqual(rot.Verdict.bad_sig_len, rot.screen(&trailer, 256));

    // The off-target stand-in signature is shorter than the on-target one and
    // must still pass: sig_len records the active length.
    trailer.sig_len = rot.Size.digest_bytes;
    try std.testing.expectEqual(rot.Verdict.ok, rot.screen(&trailer, 256));
}

test "the screen checks the trailer before the lengths" {
    // A trailer that is wrong in both ways reports the trailer, so a caller
    // logging the verdict names the first thing that failed.
    var trailer = signedTrailer(0);
    trailer.magic = 0;
    try std.testing.expectEqual(rot.Verdict.malformed, rot.screen(&trailer, 0));
}

test "constant-time compare: equal, differing, and the degenerate lengths" {
    const a: [rot.Size.digest_bytes]u8 = @splat(0x5A);
    var b: [rot.Size.digest_bytes]u8 = @splat(0x5A);
    try std.testing.expect(rot.equalConstantTime(&a, &b));

    // A difference in the last byte is as fatal as one in the first: the fold
    // has no early exit.
    b[rot.Size.digest_bytes - 1] ^= 0x01;
    try std.testing.expect(!rot.equalConstantTime(&a, &b));
    b = @splat(0x5A);
    b[0] ^= 0x80;
    try std.testing.expect(!rot.equalConstantTime(&a, &b));

    // Zero length is not a match, and neither is a length mismatch.
    try std.testing.expect(!rot.equalConstantTime(&.{}, &.{}));
    try std.testing.expect(!rot.equalConstantTime(&a, b[0 .. rot.Size.digest_bytes - 1]));
}

test "the signed material is the little-endian version ahead of the digest" {
    const digest: [rot.Size.digest_bytes]u8 = @splat(0x11);
    const material = rot.signedMaterial(0x0403_0201, digest);

    try std.testing.expectEqual(@as(usize, 4 + rot.Size.digest_bytes), material.len);
    try std.testing.expectEqualSlices(u8, &.{ 0x01, 0x02, 0x03, 0x04 }, material[0..4]);
    try std.testing.expectEqualSlices(u8, &digest, material[4..]);
}

test "a different version changes the signed material, which is the point" {
    const digest: [rot.Size.digest_bytes]u8 = @splat(0x11);
    const first = rot.signedMaterial(1, digest);
    const forged = rot.signedMaterial(2, digest);
    try std.testing.expect(!std.mem.eql(u8, &first, &forged));
}

test "the trailer offset is the body length, and refuses an impossible one" {
    try std.testing.expectEqual(@as(?u32, 256), rot.trailerOffset(256));
    try std.testing.expectEqual(@as(?u32, rot.Format.body_max), rot.trailerOffset(rot.Format.body_max));
    try std.testing.expectEqual(@as(?u32, null), rot.trailerOffset(0));
    try std.testing.expectEqual(@as(?u32, null), rot.trailerOffset(rot.Format.body_max + 1));
}

test "the trailer layout matches the C header's static_assert" {
    try std.testing.expectEqual(@as(usize, 20 + 32 + 64), @sizeOf(rot.Trailer));
    try std.testing.expectEqual(@as(usize, 20), @offsetOf(rot.Trailer, "digest"));
    try std.testing.expectEqual(@as(usize, 52), @offsetOf(rot.Trailer, "sig"));
}
