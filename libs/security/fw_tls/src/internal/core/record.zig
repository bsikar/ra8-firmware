//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 8446 §5 TLS 1.3 Record Layer: framing, AEAD record protection, sequence
//! number nonce XORing, inner content-type unpadding, and alert codecs.

const std = @import("std");
const c = @import("crypto.zig");
const ks = @import("key_schedule.zig");

pub const RecordError = error{
    BufferTooSmall,
    RecordOverflow,
    BadRecordMac,
    UnexpectedMessage,
    SequenceOverflow,
    InvalidVersion,
    MalformedRecord,
};

pub const header_len: usize = 5;
pub const aead_tag_len: usize = 16;
pub const max_plaintext_len: usize = 16384;
pub const max_ciphertext_expansion: usize = 256;
pub const max_ciphertext_len: usize = max_plaintext_len + max_ciphertext_expansion;

pub const legacy_version_12: u16 = 0x0303;
pub const legacy_version_10: u16 = 0x0301;

pub const ContentType = enum(u8) {
    invalid = 0,
    change_cipher_spec = 20,
    alert = 21,
    handshake = 22,
    application_data = 23,
    _,
};

pub const AlertLevel = enum(u8) {
    warning = 1,
    fatal = 2,
    _,
};

pub const AlertDescription = enum(u8) {
    close_notify = 0,
    unexpected_message = 10,
    bad_record_mac = 20,
    record_overflow = 22,
    handshake_failure = 40,
    bad_certificate = 42,
    unsupported_certificate = 43,
    certificate_revoked = 44,
    certificate_expired = 45,
    certificate_unknown = 46,
    illegal_parameter = 47,
    unknown_ca = 48,
    decode_error = 50,
    decrypt_error = 51,
    protocol_version = 70,
    internal_error = 80,
    missing_extension = 109,
    unsupported_extension = 110,
    unrecognized_name = 112,
    _,
};

pub const RecordHeader = struct {
    content_type: ContentType,
    legacy_version: u16,
    length: u16,

    pub fn parse(raw: *const [header_len]u8) RecordHeader {
        return .{
            .content_type = @fromBackingInt(@intCast(raw[0])),
            .legacy_version = std.mem.readInt(u16, raw[1..3], .big),
            .length = std.mem.readInt(u16, raw[3..5], .big),
        };
    }

    pub fn encode(self: RecordHeader) [header_len]u8 {
        var out: [header_len]u8 = undefined;
        out[0] = @backingInt(self.content_type);
        std.mem.writeInt(u16, out[1..3], self.legacy_version, .big);
        std.mem.writeInt(u16, out[3..5], self.length, .big);
        return out;
    }
};

/// RFC 8446 §5.3 per-record AEAD nonce: 64-bit big-endian seq XORed into right end of 12-byte IV.
pub fn computeNonce(iv: [12]u8, seq: u64) [12]u8 {
    var nonce = iv;
    var seq_bytes: [8]u8 = undefined;
    std.mem.writeInt(u64, &seq_bytes, seq, .big);
    for (0..8) |i| {
        nonce[4 + i] ^= seq_bytes[i];
    }
    return nonce;
}

/// Active directional TLS 1.3 record protection state.
pub const RecordCipher = struct {
    active: bool = false,
    keys: ks.TrafficKeys = .{},
    seq: u64 = 0,

    pub fn setKeys(self: *RecordCipher, keys: ks.TrafficKeys) void {
        self.keys.zeroize();
        self.keys = keys;
        self.seq = 0;
        self.active = true;
    }

    pub fn reset(self: *RecordCipher) void {
        self.keys.zeroize();
        self.seq = 0;
        self.active = false;
    }
};

/// Writes an unencrypted TLS record (ClientHello, ServerHello, CCS, or plaintext alert).
pub fn writePlaintextRecord(
    content_type: ContentType,
    legacy_version: u16,
    payload: []const u8,
    out_buf: []u8,
) RecordError![]u8 {
    if (payload.len > max_plaintext_len) return RecordError.RecordOverflow;
    const total = header_len + payload.len;
    if (out_buf.len < total) return RecordError.BufferTooSmall;
    const hdr = RecordHeader{
        .content_type = content_type,
        .legacy_version = legacy_version,
        .length = @intCast(payload.len),
    };
    const enc = hdr.encode();
    @memcpy(out_buf[0..header_len], &enc);
    @memcpy(out_buf[header_len..total], payload);
    return out_buf[0..total];
}

/// Seals a TLS 1.3 TLSCiphertext record into `out_buf` (header + encrypted(pt || inner_type) + tag).
pub fn sealRecord(
    provider: anytype,
    cipher: *RecordCipher,
    inner_type: ContentType,
    plaintext: []const u8,
    out_buf: []u8,
) RecordError![]u8 {
    if (!cipher.active) return RecordError.UnexpectedMessage;
    if (inner_type == .invalid) return RecordError.MalformedRecord;
    if (plaintext.len > max_plaintext_len) return RecordError.RecordOverflow;
    if (cipher.seq == std.math.maxInt(u64)) return RecordError.SequenceOverflow;

    const inner_len = plaintext.len + 1;
    const ct_len = inner_len + aead_tag_len;
    const total = header_len + ct_len;
    if (out_buf.len < total) return RecordError.BufferTooSmall;

    const hdr = RecordHeader{
        .content_type = .application_data,
        .legacy_version = legacy_version_12,
        .length = @intCast(ct_len),
    };
    const hdr_bytes = hdr.encode();
    @memcpy(out_buf[0..header_len], &hdr_bytes);

    // Stage inner plaintext in-place inside out_buf[header_len .. header_len + inner_len], then encrypt in-place.
    const ct_slice = out_buf[header_len .. header_len + inner_len];
    @memcpy(ct_slice[0..plaintext.len], plaintext);
    ct_slice[plaintext.len] = @backingInt(inner_type);

    const nonce = computeNonce(cipher.keys.iv, cipher.seq);
    var tag: [aead_tag_len]u8 = undefined;
    c.aeadEncrypt(
        provider,
        cipher.keys.aead,
        cipher.keys.keySlice(),
        nonce,
        &hdr_bytes,
        ct_slice,
        ct_slice,
        &tag,
    ) catch return RecordError.BadRecordMac;

    @memcpy(out_buf[header_len + inner_len .. total], &tag);
    cipher.seq += 1;
    return out_buf[0..total];
}

pub const OpenedRecord = struct {
    content_type: ContentType,
    data: []u8,
};

/// Opens and authenticates a TLS 1.3 TLSCiphertext record into `out_plain`.
pub fn openRecord(
    provider: anytype,
    cipher: *RecordCipher,
    hdr_bytes: *const [header_len]u8,
    payload: []const u8,
    out_plain: []u8,
) RecordError!OpenedRecord {
    if (!cipher.active) return RecordError.UnexpectedMessage;
    const hdr = RecordHeader.parse(hdr_bytes);
    if (hdr.content_type != .application_data) return RecordError.UnexpectedMessage;
    if (hdr.legacy_version != legacy_version_12) return RecordError.InvalidVersion;
    if (payload.len != hdr.length) return RecordError.MalformedRecord;
    if (payload.len < aead_tag_len + 1) return RecordError.BadRecordMac;
    if (payload.len > max_ciphertext_len) return RecordError.RecordOverflow;
    if (cipher.seq == std.math.maxInt(u64)) return RecordError.SequenceOverflow;

    const inner_len = payload.len - aead_tag_len;
    if (out_plain.len < inner_len) return RecordError.BufferTooSmall;

    const ct = payload[0..inner_len];
    const tag = payload[inner_len..][0..aead_tag_len].*;
    const nonce = computeNonce(cipher.keys.iv, cipher.seq);

    c.aeadDecrypt(
        provider,
        cipher.keys.aead,
        cipher.keys.keySlice(),
        nonce,
        hdr_bytes,
        ct,
        tag,
        out_plain[0..inner_len],
    ) catch return RecordError.BadRecordMac;

    cipher.seq += 1;

    // RFC 8446 §5.4: constant-time reverse scan to strip trailing zero padding
    // and locate the true inner ContentType without leaking padding length via branches.
    const unpadded = unpadInnerPlaintextCt(out_plain[0..inner_len]) orelse {
        c.secureZero(out_plain[0..inner_len]);
        return RecordError.UnexpectedMessage;
    };
    if (unpadded.content_len > max_plaintext_len) {
        c.secureZero(out_plain[0..inner_len]);
        return RecordError.RecordOverflow;
    }
    const inner_type = unpadded.content_type;
    const content_len = unpadded.content_len;

    return .{
        .content_type = inner_type,
        .data = out_plain[0..content_len],
    };
}

pub const UnpaddedInner = struct {
    content_type: ContentType,
    content_len: usize,
};

/// Constant-time RFC 8446 §5.4 TLSInnerPlaintext trailing-zero scanner.
/// Visits every byte in `buf` without early exit so padding length cannot be
/// inferred from loop trip count or branch prediction.
pub fn unpadInnerPlaintextCt(buf: []const u8) ?UnpaddedInner {
    if (buf.len == 0) return null;
    var found_mask: u8 = 0; // 0xFF once the rightmost non-zero byte has been latched
    var ct_byte: u8 = 0;
    var ct_index: usize = 0;

    var i: usize = buf.len;
    while (i > 0) {
        i -= 1;
        const b = buf[i];
        const is_nonzero_mask: u8 = ~c.constantTimeIsZeroU8(b);
        const take_mask: u8 = (~found_mask) & is_nonzero_mask;
        ct_byte = c.constantTimeSelectU8(take_mask, b, ct_byte);
        const take_usize: usize = @as(usize, 0) -% @as(usize, take_mask & 1);
        ct_index = (i & take_usize) | (ct_index & ~take_usize);
        found_mask |= take_mask;
    }
    std.mem.doNotOptimizeAway(&found_mask);
    if (found_mask == 0) return null;
    return .{
        .content_type = @fromBackingInt(@intCast(ct_byte)),
        .content_len = ct_index,
    };
}
