// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Pins `fw_psa_hash_compute` to the published FIPS 180-4 / NIST SHA-256 vectors.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_crypto = @import("fw_crypto");
const fw_err = fw_core.err;
const psa = fw_crypto.abi;
const vocab = fw_crypto.vocab;

const t_two_block_len: usize = 56;
const t_million_a_len: usize = 1_000_000;

var million_a: [t_million_a_len]u8 = undefined;

fn ensurePsaInit() !void {
    const err = psa.fw_crypto_init();
    if (err != fw_err.ok) {
        try std.testing.expectEqual(fw_err.exists, err);
    }
}

fn expectSha256(msg: []const u8, expect_hex: []const u8) !void {
    var expected: [vocab.Limits.sha256_len]u8 = undefined;
    _ = try std.fmt.hexToBytes(&expected, expect_hex);

    var digest: [vocab.Limits.sha256_len]u8 = @splat(0);
    var out_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        psa.fw_psa_hash_compute(@backingInt(vocab.Alg.sha_256), msg.ptr, msg.len, &digest, digest.len, &out_len),
    );
    try std.testing.expectEqual(@as(usize, vocab.Limits.sha256_len), out_len);
    try std.testing.expectEqualSlices(u8, &expected, &digest);
}

test "PSA SHA-256 KAT: empty / abc / 448-bit NIST vectors" {
    try ensurePsaInit();
    try expectSha256("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    try expectSha256("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    try expectSha256(
        "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"[0..t_two_block_len],
        "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
    );
}

test "PSA SHA-256 KAT: 1,000,000 x 'a' NIST long-message vector" {
    try ensurePsaInit();
    @memset(&million_a, 'a');
    try expectSha256(
        &million_a,
        "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
    );
}
