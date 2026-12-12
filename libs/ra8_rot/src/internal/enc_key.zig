//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure domain logic for the DFU device image-decryption key slot:
//! NIST P-256 private scalar bounds, 64-byte sealed Extra-MRAM / OTP record
//! encoding, IEEE-802.3 CRC32 verification, and volatile memory zeroization.
//!
//! No MMIO, no flash writes, and no global state live here, so `enc_key_test.zig`
//! can drive every validation, boundary, and fail-closed rule directly.

const std = @import("std");

/// Fixed byte lengths matching `ra8_dfu_enc_key_size_t` in `ra8_dfu_enc_key.h`.
pub const Size = struct {
    pub const privkey_bytes: u32 = 32;
    pub const pubkey_bytes: u32 = 65;
    pub const fingerprint_bytes: u32 = 12;
    pub const page_bytes: u32 = 32;
    pub const record_crc_span: u32 = 60;
    pub const record_bytes: u32 = 64;
};

/// Record format and Extra-MRAM placement constants matching `ra8_dfu_enc_key_const_t`.
/// Placed at General Purpose OTP `0x02E0_76A0..0x02E0_76DF` (64 B = 4 x 16 B units)
/// inside the 96 B GP-OTP window `0x02E0_76A0..0x02E0_76FF` (HUM Ch 59.7.4.5
/// Table 59.15 p 3593; Ch 7.2.25 p 297).
pub const Format = struct {
    pub const record_magic: u32 = 0x5238_444B; // "R8DK"
    pub const record_version: u32 = 1;
    pub const extra_mram_base: u32 = 0x02E0_7600;
    pub const extra_mram_offset: u32 = 0x0000_00A0;
    pub const extra_mram_addr: u32 = extra_mram_base + extra_mram_offset;
    pub const blank_byte: u8 = 0xFF;
};

/// Key-slot backend provenance matching `ra8_dfu_enc_key_backend_t`.
pub const Backend = enum(u8) {
    none = 0,
    rsip_slot = 1,
    otp = 2,
    dev_key = 3,
};

/// Key capability / policy flags matching `ra8_dfu_enc_key_flags_t`.
pub const Flags = struct {
    pub const none: u32 = 0x0000_0000;
    pub const ecies_p256: u32 = 0x0000_0001;
    pub const dev_only: u32 = 0x8000_0000;
    pub const valid_mask: u32 = ecies_p256 | dev_only;
};

/// NIST P-256 (secp256r1) group order `n` in big-endian byte order
/// (FIPS 186-4 / SEC2 v2 Sec 2.4.2):
///   0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
pub const p256_order_be = [Size.privkey_bytes]u8{
    0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00,
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
    0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17, 0x9E, 0x84,
    0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x51,
};

/// 64-byte sealed Extra-MRAM / OTP decryption key record matching
/// `ra8_dfu_enc_key_record_t` in `libs/ra8_dfu/inc/ra8_dfu_enc_key.h`.
pub const Record = extern struct {
    magic: u32,
    version: u32,
    flags: u32,
    key_id: u32,
    priv_scalar: [Size.privkey_bytes]u8,
    pub_fingerprint: [Size.fingerprint_bytes]u8,
    crc32: u32,
};

/// 56-byte transient Secure-RAM key slot matching `ra8_dfu_enc_key_slot_t`.
pub const Slot = extern struct {
    backend: u8,
    reserved0: u8,
    reserved1: u8,
    reserved2: u8,
    key_id: u32,
    flags: u32,
    priv_scalar: [Size.privkey_bytes]u8,
    pub_fingerprint: [Size.fingerprint_bytes]u8,
};

comptime {
    if (@sizeOf(Backend) != 1) @compileError("ra8_dfu_enc_key_backend_t width");
    if (@backingInt(Backend.none) != 0) @compileError("backend_none value");
    if (@backingInt(Backend.rsip_slot) != 1) @compileError("backend_rsip_slot value");
    if (@backingInt(Backend.otp) != 2) @compileError("backend_otp value");
    if (@backingInt(Backend.dev_key) != 3) @compileError("backend_dev_key value");

    if (@sizeOf(Record) != 64) @compileError("ra8_dfu_enc_key_record_t size");
    if (@alignOf(Record) != 4) @compileError("ra8_dfu_enc_key_record_t alignment");
    if (@offsetOf(Record, "magic") != 0) @compileError("record.magic offset");
    if (@offsetOf(Record, "version") != 4) @compileError("record.version offset");
    if (@offsetOf(Record, "flags") != 8) @compileError("record.flags offset");
    if (@offsetOf(Record, "key_id") != 12) @compileError("record.key_id offset");
    if (@offsetOf(Record, "priv_scalar") != 16) @compileError("record.priv_scalar offset");
    if (@offsetOf(Record, "pub_fingerprint") != 48) @compileError("record.pub_fingerprint offset");
    if (@offsetOf(Record, "crc32") != 60) @compileError("record.crc32 offset");

    if (@sizeOf(Slot) != 56) @compileError("ra8_dfu_enc_key_slot_t size");
    if (@alignOf(Slot) != 4) @compileError("ra8_dfu_enc_key_slot_t alignment");
    if (@offsetOf(Slot, "backend") != 0) @compileError("slot.backend offset");
    if (@offsetOf(Slot, "reserved0") != 1) @compileError("slot.reserved0 offset");
    if (@offsetOf(Slot, "reserved1") != 2) @compileError("slot.reserved1 offset");
    if (@offsetOf(Slot, "reserved2") != 3) @compileError("slot.reserved2 offset");
    if (@offsetOf(Slot, "key_id") != 4) @compileError("slot.key_id offset");
    if (@offsetOf(Slot, "flags") != 8) @compileError("slot.flags offset");
    if (@offsetOf(Slot, "priv_scalar") != 12) @compileError("slot.priv_scalar offset");
    if (@offsetOf(Slot, "pub_fingerprint") != 44) @compileError("slot.pub_fingerprint offset");

    if (Format.extra_mram_addr != 0x02E0_76A0) @compileError("extra_mram_addr mismatch");
}

/// Validation verdict for a sealed 64-byte decryption key record.
pub const RecordVerdict = enum {
    ok,
    blank,
    malformed,
    bad_crc,
    bad_scalar,
};

/// Return true iff every byte in `bytes` equals `value` (constant-length fold).
pub fn allEqualByte(bytes: []const u8, value: u8) bool {
    var diff: u8 = 0;
    for (bytes) |b| diff |= b ^ value;
    return diff == 0;
}

/// Return true iff a 32-byte big-endian NIST P-256 private scalar satisfies
/// `1 <= d < n` (rejects all-zero, all-0xFF, and `>= n`).
pub fn isValidP256Scalar(scalar: *const [Size.privkey_bytes]u8) bool {
    if (allEqualByte(scalar, 0x00) or allEqualByte(scalar, 0xFF)) {
        return false;
    }
    // Constant-length big-endian unsigned comparison: scalar < p256_order_be.
    // Scan from most-significant byte to least-significant byte, recording the
    // first differing byte without early return.
    var decided: u8 = 0;
    var less: u8 = 0;
    for (scalar.*, p256_order_be) |lhs, rhs| {
        const is_lt: u8 = @intFromBool(lhs < rhs);
        const is_ne: u8 = @intFromBool(lhs != rhs);
        const take: u8 = (1 - decided) & is_ne;
        less |= take & is_lt;
        decided |= is_ne;
    }
    return less == 1;
}

/// Return true iff `flags` enables ECIES-P256 and sets no unrecognized bits.
pub fn flagsValid(flags: u32) bool {
    if ((flags & ~Flags.valid_mask) != 0) return false;
    return (flags & Flags.ecies_p256) != 0;
}

/// IEEE-802.3 reflected CRC32 (poly 0xEDB88320, init 0xFFFFFFFF, final XOR
/// 0xFFFFFFFF), identical to `ra8_dfu_crc32` and Python `zlib.crc32`.
pub fn crc32(data: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var bit: u8 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = 0 -% (crc & 1);
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    return crc ^ 0xFFFF_FFFF;
}

/// Compute the canonical IEEE CRC32 over the leading 60 bytes of `record`.
pub fn recordCrc(record: *const Record) u32 {
    const raw: *const [Size.record_bytes]u8 = @ptrCast(record);
    return crc32(raw[0..Size.record_crc_span]);
}

/// Return true iff every byte of `record` is `0xFF` (erased OTP) or `0x00`
/// (uninitialized RAM / wiped storage).
pub fn isBlankRecord(record: *const Record) bool {
    const raw: *const [Size.record_bytes]u8 = @ptrCast(record);
    return allEqualByte(raw, 0xFF) or allEqualByte(raw, 0x00);
}

/// Validate a 64-byte sealed decryption key record in strict check order:
/// blank -> magic/version/flags -> CRC32 -> P-256 scalar bounds.
pub fn validateRecord(record: *const Record) RecordVerdict {
    if (isBlankRecord(record)) return .blank;
    if (record.magic != Format.record_magic or record.version != Format.record_version) {
        return .malformed;
    }
    if (!flagsValid(record.flags)) return .malformed;
    if (recordCrc(record) != record.crc32) return .bad_crc;
    if (!isValidP256Scalar(&record.priv_scalar)) return .bad_scalar;
    return .ok;
}

/// Build and CRC32-seal a `Record` from validated inputs, or return null if
/// flags or scalar are invalid.
pub fn sealRecord(
    key_id: u32,
    flags: u32,
    priv_scalar: *const [Size.privkey_bytes]u8,
    pub_fingerprint: *const [Size.fingerprint_bytes]u8,
) ?Record {
    if (!flagsValid(flags)) return null;
    if (!isValidP256Scalar(priv_scalar)) return null;
    var rec = Record{
        .magic = Format.record_magic,
        .version = Format.record_version,
        .flags = flags,
        .key_id = key_id,
        .priv_scalar = priv_scalar.*,
        .pub_fingerprint = pub_fingerprint.*,
        .crc32 = 0,
    };
    rec.crc32 = recordCrc(&rec);
    return rec;
}

/// Convert a validated `Record` into a transient `Slot` tagged with `backend`.
pub fn slotFromRecord(record: *const Record, backend: Backend) Slot {
    return .{
        .backend = @backingInt(backend),
        .reserved0 = 0,
        .reserved1 = 0,
        .reserved2 = 0,
        .key_id = record.key_id,
        .flags = record.flags,
        .priv_scalar = record.priv_scalar,
        .pub_fingerprint = record.pub_fingerprint,
    };
}

/// Volatile byte scrub that the optimizer cannot eliminate as a dead store.
pub fn zeroizeBytes(buf: []u8) void {
    std.crypto.secureZero(u8, buf);
}
