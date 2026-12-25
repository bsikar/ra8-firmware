//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-agnostic core of the per-device configuration record: the record
//! schema constants, the IEEE 802.3 CRC-32, the explicit little-endian codec,
//! the four validation gates and the stale-slot selection rule.
//!
//! Nothing here touches a backing store or module state. The injected store
//! seam, the cache and the `ra8_err_t` mapping live in the ABI membrane, which
//! is what keeps every branch below drivable from a plain Zig test.

const std = @import("std");

/// Record geometry, magic and backing-store slot offsets (`ra8_devcfg_layout_t`).
pub const magic: u32 = 0x52413843; // "RA8C"
pub const schema_ver: u16 = 1;
pub const hdr_bytes: u32 = 32;
pub const body_bytes: u32 = 96;
pub const record_len: u32 = 128;
pub const slot_bytes: u32 = 192;
pub const sig_headroom: u32 = 64;
pub const page_bytes: u32 = 32;
pub const copy0_off: u32 = 0x00000040;
pub const copy1_off: u32 = 0x00000100;

/// Fixed byte lengths of the variable-width body fields
/// (`ra8_devcfg_field_len_t`).
const serial_len: usize = 16;
const panel_serial_len: usize = 12;
const panel_lut_len: usize = 8;
pub const touch_cal_len: usize = 36;
const hdr_rsvd_len: usize = 12;
const body_rsvd_len: usize = 10;

/// Byte offset of every field inside a serialised record (`ra8_devcfg_off_t`).
pub const off_magic: usize = 0;
pub const off_schema: usize = 4;
pub const off_reclen: usize = 6;
pub const off_seq: usize = 8;
const off_crc: usize = 12;
const off_flags: usize = 16;
const off_hdr_rsvd: usize = 20;
pub const off_serial: usize = 32;
pub const off_panel_serial: usize = 48;
pub const off_panel_lut: usize = 60;
pub const off_touch_cal: usize = 68;
pub const off_mfg_date: usize = 104;
pub const off_key_id: usize = 108;
pub const off_hw_rev: usize = 112;
pub const off_fixture: usize = 114;
pub const off_vcom: usize = 116;
pub const off_body_rsvd: usize = 118;

/// Plausible-range guard for the stored VCOM magnitude, millivolts
/// (`ra8_devcfg_vcom_range_t`).
pub const vcom_min_mv: u16 = 500;
pub const vcom_max_mv: u16 = 4000;

/// Per-record status flags stored in the header `flags` word
/// (`ra8_devcfg_flags_t`).
pub const flag_provisioned: u32 = 0x00000001;
pub const flag_vcom_valid: u32 = 0x00000002;
pub const flag_touch_valid: u32 = 0x00000004;

/// IEEE 802.3 CRC-32 parameters, shared with `fw_epd_cal` and
/// `fw_touch_cal` so every calibration record in the tree checks the same way.
const crc_init: u32 = 0xFFFFFFFF;
const crc_poly: u32 = 0xEDB88320;

/// Decoded per-unit payload, the 96-byte record body (`ra8_devcfg_body_t`).
pub const Body = extern struct {
    serial: [serial_len]u8 = @splat(0),
    panel_serial: [panel_serial_len]u8 = @splat(0),
    panel_lut_id: [panel_lut_len]u8 = @splat(0),
    touch_cal: [touch_cal_len]u8 = @splat(0),
    mfg_date: u32 = 0,
    device_key_id: u32 = 0,
    hw_rev: u16 = 0,
    fixture_id: u16 = 0,
    panel_vcom_mv: u16 = 0,
};

/// Decoded record: the body plus the header discriminators
/// (`ra8_devcfg_record_t`).
pub const Record = extern struct {
    body: Body = .{},
    flags: u32 = 0,
    seq: u32 = 0,
    schema_version: u16 = 0,
};

comptime {
    // The body is a C struct laid out by the compiler, not the on-storage
    // format; the codec below owns the byte order. These asserts pin the
    // in-memory shape the unchanged header promises its C callers.
    if (@offsetOf(Body, "panel_serial") != 16) @compileError("body panel_serial offset");
    if (@offsetOf(Body, "panel_lut_id") != 28) @compileError("body panel_lut_id offset");
    if (@offsetOf(Body, "touch_cal") != 36) @compileError("body touch_cal offset");
    if (@offsetOf(Body, "mfg_date") != 72) @compileError("body mfg_date offset");
    if (@offsetOf(Body, "device_key_id") != 76) @compileError("body device_key_id offset");
    if (@offsetOf(Body, "hw_rev") != 80) @compileError("body hw_rev offset");
    if (@offsetOf(Body, "fixture_id") != 82) @compileError("body fixture_id offset");
    if (@offsetOf(Body, "panel_vcom_mv") != 84) @compileError("body panel_vcom_mv offset");
    if (@sizeOf(Body) != 88) @compileError("body size");
    if (@offsetOf(Record, "flags") != 88) @compileError("record flags offset");
    if (@offsetOf(Record, "seq") != 92) @compileError("record seq offset");
    if (@offsetOf(Record, "schema_version") != 96) @compileError("record schema_version offset");
    if (@sizeOf(Record) != 100) @compileError("record size");

    // Layout invariants the header states in prose.
    if (copy1_off - copy0_off < slot_bytes) @compileError("copies overlap");
    if (hdr_bytes + body_bytes != record_len) @compileError("record_len != hdr + body");
    if (slot_bytes - record_len != sig_headroom) @compileError("signature headroom");
    if (vcom_min_mv == 0) @compileError("vcom_min_mv must reject 0");
    if (vcom_min_mv > vcom_max_mv) @compileError("vcom window inverted");
}

/// Compute the IEEE 802.3 CRC-32 of a byte span. Bit-banged reflected-
/// polynomial form, no lookup table, matching the C implementation exactly.
pub fn crc32(data: []const u8) u32 {
    var crc: u32 = crc_init;
    for (data) |byte| {
        crc ^= byte;
        var bit: u8 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = 0 -% (crc & 1);
            crc = (crc >> 1) ^ (crc_poly & mask);
        }
    }
    return crc ^ crc_init;
}

/// Store a little-endian 16-bit value into a blob.
pub fn packLe16(dst: []u8, val: u16) void {
    std.mem.writeInt(u16, dst[0..2], val, .little);
}

/// Store a little-endian 32-bit value into a blob.
pub fn packLe32(dst: []u8, val: u32) void {
    std.mem.writeInt(u32, dst[0..4], val, .little);
}

/// Load a little-endian 16-bit value from a blob.
pub fn unpackLe16(src: []const u8) u16 {
    return std.mem.readInt(u16, src[0..2], .little);
}

/// Load a little-endian 32-bit value from a blob.
pub fn unpackLe32(src: []const u8) u32 {
    return std.mem.readInt(u32, src[0..4], .little);
}

/// Serialise a record into a `record_len` byte buffer: body at its field
/// offsets, then the header, whose CRC covers the body span only. That split
/// is what makes the header-last commit meaningful.
pub fn serialize(rec: *const Record, seq: u32, buf: *[record_len]u8) void {
    @memset(buf, 0);
    const b = &rec.body;
    @memcpy(buf[off_serial..][0..serial_len], &b.serial);
    @memcpy(buf[off_panel_serial..][0..panel_serial_len], &b.panel_serial);
    @memcpy(buf[off_panel_lut..][0..panel_lut_len], &b.panel_lut_id);
    @memcpy(buf[off_touch_cal..][0..touch_cal_len], &b.touch_cal);
    packLe32(buf[off_mfg_date..], b.mfg_date);
    packLe32(buf[off_key_id..], b.device_key_id);
    packLe16(buf[off_hw_rev..], b.hw_rev);
    packLe16(buf[off_fixture..], b.fixture_id);
    packLe16(buf[off_vcom..], b.panel_vcom_mv);

    const crc = crc32(buf[hdr_bytes..][0..body_bytes]);
    packLe32(buf[off_magic..], magic);
    packLe16(buf[off_schema..], schema_ver);
    packLe16(buf[off_reclen..], @intCast(record_len));
    packLe32(buf[off_seq..], seq);
    packLe32(buf[off_crc..], crc);
    packLe32(buf[off_flags..], rec.flags);
}

/// Decode a validated record buffer. Integrity is `copyValid`'s job and is
/// deliberately not repeated here.
pub fn deserialize(buf: *const [record_len]u8, out: *Record) void {
    const b = &out.body;
    @memcpy(&b.serial, buf[off_serial..][0..serial_len]);
    @memcpy(&b.panel_serial, buf[off_panel_serial..][0..panel_serial_len]);
    @memcpy(&b.panel_lut_id, buf[off_panel_lut..][0..panel_lut_len]);
    @memcpy(&b.touch_cal, buf[off_touch_cal..][0..touch_cal_len]);
    b.mfg_date = unpackLe32(buf[off_mfg_date..]);
    b.device_key_id = unpackLe32(buf[off_key_id..]);
    b.hw_rev = unpackLe16(buf[off_hw_rev..]);
    b.fixture_id = unpackLe16(buf[off_fixture..]);
    b.panel_vcom_mv = unpackLe16(buf[off_vcom..]);
    out.flags = unpackLe32(buf[off_flags..]);
    out.seq = unpackLe32(buf[off_seq..]);
    out.schema_version = unpackLe16(buf[off_schema..]);
}

/// Report whether a serialised copy passes every integrity gate: magic, known
/// schema, expected `record_len`, CRC-32 over the body. The gates stay in the
/// C's order and each stands alone, because the MC/DC vectors in
/// `tests/misc/src/test_ra8_devcfg.c` flip exactly one at a time.
pub fn copyValid(buf: *const [record_len]u8) bool {
    if (unpackLe32(buf[off_magic..]) != magic) {
        return false; // not our record / blank window
    }
    if (unpackLe16(buf[off_schema..]) > schema_ver) {
        return false; // newer, unknown schema -- reject, never guess
    }
    if (unpackLe16(buf[off_reclen..]) != @as(u16, @intCast(record_len))) {
        return false; // length not what this schema expects
    }
    return unpackLe32(buf[off_crc..]) == crc32(buf[hdr_bytes..][0..body_bytes]);
}

/// Choose the copy offset a new record overwrites. Prefers an invalid slot so
/// a valid record is never clobbered; with both valid, targets the lower `seq`
/// so the newest survives the write window.
/// RFC-1982 modular comparison: true when `a` is newer than or equal to `b`.
pub fn seqNewerOrEq(a: u32, b: u32) bool {
    return (a -% b) < 0x8000_0000;
}

pub fn targetOffset(valid0: bool, seq0: u32, valid1: bool, seq1: u32) u32 {
    if (!valid0) return copy0_off;
    if (!valid1) return copy1_off;
    return if (seqNewerOrEq(seq1, seq0)) copy0_off else copy1_off;
}

/// The sequence a new record is stamped with: one past the newest valid copy.
pub fn nextSeq(valid0: bool, seq0: u32, valid1: bool, seq1: u32) u32 {
    if (!valid0 and !valid1) return 1;
    if (valid0 and !valid1) return seq0 +% 1;
    if (!valid0 and valid1) return seq1 +% 1;
    const newest = if (seqNewerOrEq(seq0, seq1)) seq0 else seq1;
    return newest +% 1;
}

/// Secondary sanity guard behind the explicit valid flag: rejects the poison
/// values 0 and 0xFFFF and anything outside the plausible e-paper VCOM span.
pub fn vcomInRange(mv: u16) bool {
    return (mv >= vcom_min_mv) and (mv <= vcom_max_mv);
}

const Sha256 = std.crypto.hash.sha2.Sha256;
const Ed25519 = std.crypto.sign.Ed25519;

/// Factory token constants (RA8FW-266).
pub const token_magic: u32 = 0x46544F4B; // "FTOK"
pub const token_ver: u16 = 1;
pub const token_nonce_len: usize = 16;
pub const token_hash_len: usize = 32;
pub const token_sig_len: usize = 64;
pub const token_pubkey_len: usize = 32;
pub const token_signed_len: usize = 76;
pub const token_total_len: usize = 140;

pub const token_flag_provision: u32 = 0x00000001;

/// Decoded factory authorization token (ra8_devcfg_factory_token_t).
pub const FactoryToken = extern struct {
    magic: u32 = token_magic,
    version: u16 = token_ver,
    reserved: u16 = 0,
    flags: u32 = 0,
    nonce: [token_nonce_len]u8 = @splat(0),
    serial: [serial_len]u8 = @splat(0),
    payload_hash: [token_hash_len]u8 = @splat(0),
    signature: [token_sig_len]u8 = @splat(0),
};

comptime {
    if (@sizeOf(FactoryToken) != token_total_len) @compileError("FactoryToken size mismatch");
    if (@offsetOf(FactoryToken, "signature") != token_signed_len) @compileError("FactoryToken signature offset mismatch");
}

/// Pinned factory Root public key for Ed25519 token verification (RA8FW-266).
/// In production, tokens must be signed by the corresponding factory private key.
pub const default_factory_pubkey: [token_pubkey_len]u8 = [_]u8{
    0x3d, 0x40, 0x17, 0xc3, 0xe8, 0x43, 0x89, 0x5a,
    0x92, 0xb7, 0x0a, 0x3d, 0x81, 0x76, 0xb8, 0xd1,
    0x49, 0x4a, 0xb4, 0x95, 0x4e, 0x1c, 0x62, 0xd0,
    0xf8, 0x3d, 0x97, 0xea, 0x7a, 0x72, 0x22, 0xec,
};

/// Compute SHA-256 digest over the serialized record buffer.
pub fn hashRecord(rec: *const Record) [token_hash_len]u8 {
    var buf: [record_len]u8 = @splat(0);
    serialize(rec, 0, &buf);
    var digest: [token_hash_len]u8 = undefined;
    Sha256.hash(&buf, &digest, .{});
    return digest;
}

/// Verify a presented factory provisioning token against active challenge,
/// target record, and factory public key.
pub fn verifyToken(
    token: *const FactoryToken,
    rec: *const Record,
    active_nonce: *const [token_nonce_len]u8,
    pubkey: *const [token_pubkey_len]u8,
) bool {
    if (token.magic != token_magic) return false;
    if (token.version != token_ver) return false;
    if (token.reserved != 0) return false;
    if ((token.flags & token_flag_provision) == 0) return false;
    if ((token.flags & ~token_flag_provision) != 0) return false;

    // Constant-time anti-replay, serial, and digest comparisons.
    if (!std.crypto.timing_safe.eql([token_nonce_len]u8, token.nonce, active_nonce.*)) return false;
    if (!std.crypto.timing_safe.eql([serial_len]u8, token.serial, rec.body.serial)) return false;
    const expected_hash = hashRecord(rec);
    if (!std.crypto.timing_safe.eql([token_hash_len]u8, token.payload_hash, expected_hash)) return false;

    // Cryptographic signature: Ed25519 verify over token header span [0..token_signed_len)
    const raw_token: [*]const u8 = @ptrCast(token);
    const signed_span = raw_token[0..token_signed_len];

    const key = Ed25519.PublicKey.fromBytes(pubkey.*) catch return false;
    const sig = Ed25519.Signature.fromBytes(token.signature);
    sig.verify(signed_span, key) catch return false;

    return true;
}

/// Sign a factory provisioning token using the factory private key/seed.
pub fn signToken(
    rec: *const Record,
    nonce: *const [token_nonce_len]u8,
    secret_key: *const [64]u8,
    out_token: *FactoryToken,
) bool {
    out_token.magic = token_magic;
    out_token.version = token_ver;
    out_token.reserved = 0;
    out_token.flags = token_flag_provision;
    @memcpy(&out_token.nonce, nonce);
    @memcpy(&out_token.serial, &rec.body.serial);
    out_token.payload_hash = hashRecord(rec);

    const raw_token: [*]const u8 = @ptrCast(out_token);
    const signed_span = raw_token[0..token_signed_len];

    var kp = Ed25519.KeyPair.generateDeterministic(secret_key[0..32].*) catch return false;
    defer std.crypto.secureZero(u8, std.mem.asBytes(&kp));
    const sig = kp.sign(signed_span, null) catch return false;
    @memcpy(&out_token.signature, &sig.toBytes());
    return true;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const implementation = @import("root.zig");

    fn sampleRecord(vcom: u16, flags: u32) implementation.Record {
        var rec: implementation.Record = .{};
        @memcpy(rec.body.serial[0..7], "SN-0001");
        @memcpy(rec.body.panel_serial[0..8], "PANEL-01");
        @memcpy(rec.body.panel_lut_id[0..4], "M641");
        for (&rec.body.touch_cal, 0..) |*byte, i| byte.* = @intCast(i);
        rec.body.mfg_date = 20260723;
        rec.body.device_key_id = 0xDEADBEEF;
        rec.body.hw_rev = 2;
        rec.body.fixture_id = 7;
        rec.body.panel_vcom_mv = vcom;
        rec.flags = flags;
        return rec;
    }

    test "crc32 matches the IEEE 802.3 check vector" {
        try std.testing.expectEqual(@as(u32, 0xCBF43926), implementation.crc32("123456789"));
    }

    test "crc32 of an empty span is zero" {
        try std.testing.expectEqual(@as(u32, 0), implementation.crc32(""));
    }

    test "crc32 changes on a single-bit flip" {
        var body: [16]u8 = @splat(0x5A);
        const before = implementation.crc32(&body);
        body[7] ^= 0x01;
        try std.testing.expect(before != implementation.crc32(&body));
    }

    test "crc32 matches the std implementation over a long span" {
        var span: [257]u8 = undefined;
        for (&span, 0..) |*byte, i| byte.* = @truncate(i *% 31);
        try std.testing.expectEqual(std.hash.Crc32.hash(&span), implementation.crc32(&span));
    }

    test "le16 round-trips including the poison values" {
        var buf: [2]u8 = @splat(0);
        for ([_]u16{ 0, 1, 0x1234, 0x00FF, 0xFF00, 0xFFFF }) |value| {
            implementation.packLe16(&buf, value);
            try std.testing.expectEqual(value, implementation.unpackLe16(&buf));
        }
    }

    test "le16 writes the low byte first" {
        var buf: [2]u8 = @splat(0);
        implementation.packLe16(&buf, 0xBEEF);
        try std.testing.expectEqual(@as(u8, 0xEF), buf[0]);
        try std.testing.expectEqual(@as(u8, 0xBE), buf[1]);
    }

    test "le32 round-trips including the bounds" {
        var buf: [4]u8 = @splat(0);
        for ([_]u32{ 0, 1, 0xDEADBEEF, 0x000000FF, 0xFF000000, 0xFFFFFFFF }) |value| {
            implementation.packLe32(&buf, value);
            try std.testing.expectEqual(value, implementation.unpackLe32(&buf));
        }
    }

    test "le32 writes the low byte first" {
        var buf: [4]u8 = @splat(0);
        implementation.packLe32(&buf, 0x01020304);
        try std.testing.expectEqualSlices(u8, &[_]u8{ 0x04, 0x03, 0x02, 0x01 }, &buf);
    }

    test "serialize then deserialize reproduces every body field" {
        const rec = sampleRecord(1530, implementation.flag_provisioned | implementation.flag_vcom_valid);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 9, &buf);

        var out: implementation.Record = .{};
        implementation.deserialize(&buf, &out);
        try std.testing.expectEqualSlices(u8, &rec.body.serial, &out.body.serial);
        try std.testing.expectEqualSlices(u8, &rec.body.panel_serial, &out.body.panel_serial);
        try std.testing.expectEqualSlices(u8, &rec.body.panel_lut_id, &out.body.panel_lut_id);
        try std.testing.expectEqualSlices(u8, &rec.body.touch_cal, &out.body.touch_cal);
        try std.testing.expectEqual(rec.body.mfg_date, out.body.mfg_date);
        try std.testing.expectEqual(rec.body.device_key_id, out.body.device_key_id);
        try std.testing.expectEqual(rec.body.hw_rev, out.body.hw_rev);
        try std.testing.expectEqual(rec.body.fixture_id, out.body.fixture_id);
        try std.testing.expectEqual(rec.body.panel_vcom_mv, out.body.panel_vcom_mv);
        try std.testing.expectEqual(rec.flags, out.flags);
        try std.testing.expectEqual(@as(u32, 9), out.seq);
        try std.testing.expectEqual(implementation.schema_ver, out.schema_version);
    }

    test "serialize stamps the header discriminators at their documented offsets" {
        const rec = sampleRecord(1530, implementation.flag_vcom_valid);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 3, &buf);

        try std.testing.expectEqual(implementation.magic, implementation.unpackLe32(buf[implementation.off_magic..]));
        try std.testing.expectEqual(implementation.schema_ver, implementation.unpackLe16(buf[implementation.off_schema..]));
        try std.testing.expectEqual(@as(u16, 128), implementation.unpackLe16(buf[implementation.off_reclen..]));
        try std.testing.expectEqual(@as(u32, 3), implementation.unpackLe32(buf[implementation.off_seq..]));
        try std.testing.expectEqual(implementation.flag_vcom_valid, implementation.unpackLe32(buf[off_flags..]));
    }

    test "serialize zeroes the reserved header and body padding" {
        const rec = sampleRecord(1530, 0);
        var buf: [implementation.record_len]u8 = @splat(0xAA);
        implementation.serialize(&rec, 1, &buf);
        for (buf[off_hdr_rsvd..][0..hdr_rsvd_len]) |byte| {
            try std.testing.expectEqual(@as(u8, 0), byte);
        }
        for (buf[implementation.off_body_rsvd..][0..body_rsvd_len]) |byte| {
            try std.testing.expectEqual(@as(u8, 0), byte);
        }
    }

    test "the stored CRC covers the body span only" {
        const rec = sampleRecord(1530, 0);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 1, &buf);
        const stored = implementation.unpackLe32(buf[off_crc..]);
        try std.testing.expectEqual(
            stored,
            implementation.crc32(buf[implementation.hdr_bytes..][0..implementation.body_bytes]),
        );
        // A header byte outside the CRC span does not disturb the checksum.
        buf[implementation.off_seq] ^= 0x01;
        try std.testing.expectEqual(
            stored,
            implementation.crc32(buf[implementation.hdr_bytes..][0..implementation.body_bytes]),
        );
    }

    test "copyValid accepts a freshly serialised record" {
        const rec = sampleRecord(1530, implementation.flag_vcom_valid);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 1, &buf);
        try std.testing.expect(implementation.copyValid(&buf));
    }

    test "copyValid rejects a blank window" {
        const buf: [implementation.record_len]u8 = @splat(0xFF);
        try std.testing.expect(!implementation.copyValid(&buf));
    }

    test "copyValid rejects a wrong magic" {
        const rec = sampleRecord(1530, 0);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 1, &buf);
        buf[implementation.off_magic] ^= 0x01;
        try std.testing.expect(!implementation.copyValid(&buf));
    }

    test "copyValid rejects a newer, unknown schema but accepts an older one" {
        const rec = sampleRecord(1530, 0);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 1, &buf);
        implementation.packLe16(buf[implementation.off_schema..], 99);
        try std.testing.expect(!implementation.copyValid(&buf));
        implementation.packLe16(buf[implementation.off_schema..], 0);
        try std.testing.expect(implementation.copyValid(&buf));
    }

    test "copyValid rejects a wrong record_len" {
        const rec = sampleRecord(1530, 0);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 1, &buf);
        buf[implementation.off_reclen] ^= 0x01;
        try std.testing.expect(!implementation.copyValid(&buf));
    }

    test "copyValid rejects a single-bit body corruption" {
        const rec = sampleRecord(1530, 0);
        var buf: [implementation.record_len]u8 = @splat(0);
        implementation.serialize(&rec, 1, &buf);
        buf[implementation.off_serial] ^= 0x01;
        try std.testing.expect(!implementation.copyValid(&buf));
    }

    test "targetOffset prefers an invalid slot over a valid one" {
        try std.testing.expectEqual(implementation.copy0_off, implementation.targetOffset(false, 0, true, 9));
        try std.testing.expectEqual(implementation.copy1_off, implementation.targetOffset(true, 9, false, 0));
        try std.testing.expectEqual(implementation.copy0_off, implementation.targetOffset(false, 0, false, 0));
    }

    test "targetOffset overwrites the lower sequence when both are valid" {
        try std.testing.expectEqual(implementation.copy0_off, implementation.targetOffset(true, 1, true, 2));
        try std.testing.expectEqual(implementation.copy1_off, implementation.targetOffset(true, 2, true, 1));
        // A tie targets copy 0, the same side the resolver's tie-break keeps.
        try std.testing.expectEqual(implementation.copy0_off, implementation.targetOffset(true, 4, true, 4));
    }

    test "nextSeq is one past the newest valid copy" {
        try std.testing.expectEqual(@as(u32, 1), implementation.nextSeq(false, 0, false, 0));
        try std.testing.expectEqual(@as(u32, 2), implementation.nextSeq(true, 1, false, 0));
        try std.testing.expectEqual(@as(u32, 3), implementation.nextSeq(false, 9, true, 2));
        try std.testing.expectEqual(@as(u32, 8), implementation.nextSeq(true, 7, true, 4));
    }

    test "nextSeq ignores the sequence of an invalid copy" {
        try std.testing.expectEqual(@as(u32, 1), implementation.nextSeq(false, 0xFFFF, false, 0xFFFF));
    }

    test "vcomInRange brackets the plausible window" {
        try std.testing.expect(implementation.vcomInRange(1530));
        try std.testing.expect(implementation.vcomInRange(implementation.vcom_min_mv));
        try std.testing.expect(implementation.vcomInRange(implementation.vcom_max_mv));
        try std.testing.expect(!implementation.vcomInRange(implementation.vcom_min_mv - 1));
        try std.testing.expect(!implementation.vcomInRange(implementation.vcom_max_mv + 1));
    }

    test "vcomInRange rejects both real-world poison values" {
        try std.testing.expect(!implementation.vcomInRange(0));
        try std.testing.expect(!implementation.vcomInRange(0xFFFF));
    }

    test "the layout constants hold the header's stated invariants" {
        try std.testing.expectEqual(implementation.record_len, implementation.hdr_bytes + implementation.body_bytes);
        try std.testing.expectEqual(implementation.sig_headroom, implementation.slot_bytes - implementation.record_len);
        try std.testing.expect(implementation.copy1_off - implementation.copy0_off >= implementation.slot_bytes);
        try std.testing.expect(implementation.copy1_off + implementation.slot_bytes <= 0x200);
        try std.testing.expectEqual(@as(u32, 0), implementation.record_len % implementation.page_bytes);
    }
};
