//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for the DFU device image-decryption key slot: implements
//! every `ra8_dfu_enc_key_*` symbol declared in
//! `libs/ra8_dfu/inc/ra8_dfu_enc_key.h`.
//!
//! Resolution priority is strictly:
//!   1. RSIP hardware key-slot backend (`read_rsip`)
//!   2. Extra-MRAM OTP sealed record (`read_otp`)
//!   3. Opt-in development fallback (`read_dev`, ONLY when `allow_dev == 1`)
//!
//! Corrupt or tampered RSIP / OTP storage fails closed and NEVER falls back to
//! a development key. Every transient key copy is zeroized before return.

const builtin = @import("builtin");
const std = @import("std");
const enc = @import("enc_key");

/// Off-target host builds address an in-RAM Extra-MRAM shadow initialized to
/// `0xFF` (erased OTP). Freestanding RA8 builds read Secure Extra-MRAM directly
/// and program via `ra8_flash_extra_mram_write`.
const off_target = builtin.target.os.tag != .freestanding;

const tag: [*:0]const u8 = "DFU_KEY";

/// `ra8_err_t` codes (`libs/ra8_core/inc/ra8_err.h`).
const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const not_found: u16 = 0x106;
    pub const not_supported: u16 = 0x107;
    pub const exists: u16 = 0x10C;
    pub const access_denied: u16 = 0x112;
    pub const crc_mismatch: u16 = 0x405;
    pub const validation_failed: u16 = 0x501;
    pub const null_ptr: u16 = 0x504;
};

extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_flash_extra_mram_write(mram_addr: u32, src: [*]const u8, len: u32) u16;

/// Mirrors `ra8_dfu_enc_key_provider_t` in `ra8_dfu_enc_key.h`.
const Provider = extern struct {
    read_rsip: ?*const fn (slot_id: u32, out_slot: ?*enc.Slot) callconv(.c) u16,
    read_otp: ?*const fn (out_record: ?*enc.Record) callconv(.c) u16,
    read_dev: ?*const fn (out_record: ?*enc.Record) callconv(.c) u16,
    allow_dev: u8,
    reserved0: u8,
    reserved1: u8,
    reserved2: u8,
};

// ------------------------------------------------------------ Extra-MRAM --

/// Host-test RAM shadow of the 64-byte Extra-MRAM decryption key slot,
/// initialized to 0xFF (erased OTP) so virgin reads return `not_found`.
var host_otp_shadow: [enc.Size.record_bytes]u8 = @splat(enc.Format.blank_byte);

fn readRawOtp(dst: *[enc.Size.record_bytes]u8) void {
    if (off_target) {
        @memcpy(dst, &host_otp_shadow);
        return;
    }
    // HUM Ch 59.1 "Address Map" p 3543: Secure Extra-MRAM is directly
    // memory-mapped for CPU reads; blank words read back 0xFF with valid ECC.
    const src: [*]const volatile u8 = @ptrFromInt(@as(usize, enc.Format.extra_mram_addr));
    var i: usize = 0;
    while (i < enc.Size.record_bytes) : (i += 1) {
        dst[i] = src[i];
    }
}

/// Primary RSIP hardware key-slot backend seam.
/// HUM Ch 52 "Renesas Secure IP (RSIP-E50D)" documents no raw register-level
/// ECC key-slot command map; until procedural RSIP primitives are enabled,
/// report `not_supported` so the loader falls through cleanly to OTP.
fn defaultReadRsip(slot_id: u32, out_slot: ?*enc.Slot) callconv(.c) u16 {
    _ = out_slot orelse {
        ra8_log_emit_error(tag, "enc_key: rsip out_slot is NULL");
        return Err.null_ptr;
    };
    if (slot_id > 0xFFFF) {
        return Err.invalid_arg;
    }
    return Err.not_supported;
}

/// Secondary Extra-MRAM OTP sealed record reader.
fn defaultReadOtp(out_record: ?*enc.Record) callconv(.c) u16 {
    const out = out_record orelse {
        ra8_log_emit_error(tag, "enc_key: otp out_record is NULL");
        return Err.null_ptr;
    };
    var raw: [enc.Size.record_bytes]u8 = undefined;
    defer enc.zeroizeBytes(&raw);
    readRawOtp(&raw);
    const dst: *[enc.Size.record_bytes]u8 = @ptrCast(out);
    @memcpy(dst, &raw);
    return Err.ok;
}

/// Immutable production default provider: RSIP seam -> Extra-MRAM OTP; dev
/// fallback strictly disabled (`allow_dev = 0`, `read_dev = null`).
const default_provider: Provider = .{
    .read_rsip = defaultReadRsip,
    .read_otp = defaultReadOtp,
    .read_dev = null,
    .allow_dev = 0,
    .reserved0 = 0,
    .reserved1 = 0,
    .reserved2 = 0,
};

// --------------------------------------------------------------- helpers --

fn mapRecordVerdict(verdict: enc.RecordVerdict) u16 {
    return switch (verdict) {
        .ok => Err.ok,
        .blank => Err.not_found,
        .malformed, .bad_scalar => Err.validation_failed,
        .bad_crc => Err.crc_mismatch,
    };
}

fn zeroizeSlot(slot: *enc.Slot) void {
    const raw: *[@sizeOf(enc.Slot)]u8 = @ptrCast(slot);
    enc.zeroizeBytes(raw);
}

fn zeroizeRecord(record: *enc.Record) void {
    const raw: *[@sizeOf(enc.Record)]u8 = @ptrCast(record);
    enc.zeroizeBytes(raw);
}

/// Validate a slot produced directly by an RSIP key-slot backend.
fn validateRsipSlot(slot: *const enc.Slot, allow_dev: bool) u16 {
    if (slot.backend != @backingInt(enc.Backend.rsip_slot)) {
        return Err.validation_failed;
    }
    if (slot.reserved0 != 0 or slot.reserved1 != 0 or slot.reserved2 != 0) {
        return Err.validation_failed;
    }
    if (!enc.flagsValid(slot.flags)) {
        return Err.validation_failed;
    }
    if ((slot.flags & enc.Flags.dev_only) != 0 and !allow_dev) {
        return Err.access_denied;
    }
    return Err.ok;
}

// --------------------------------------------------------------- exports --

export fn ra8_dfu_enc_key_validate_scalar(scalar32: ?[*]const u8) u16 {
    const ptr = scalar32 orelse {
        ra8_log_emit_error(tag, "enc_key: scalar32 is NULL");
        return Err.null_ptr;
    };
    const arr: *const [enc.Size.privkey_bytes]u8 = @ptrCast(ptr);
    if (!enc.isValidP256Scalar(arr)) {
        return Err.validation_failed;
    }
    return Err.ok;
}

export fn ra8_dfu_enc_key_record_validate(record: ?*const enc.Record) u16 {
    const rec = record orelse {
        ra8_log_emit_error(tag, "enc_key: record is NULL");
        return Err.null_ptr;
    };
    return mapRecordVerdict(enc.validateRecord(rec));
}

export fn ra8_dfu_enc_key_record_seal(
    key_id: u32,
    flags: u32,
    priv_scalar32: ?[*]const u8,
    pub_fingerprint12: ?[*]const u8,
    out_record: ?*enc.Record,
) u16 {
    const out = out_record orelse {
        ra8_log_emit_error(tag, "enc_key: out_record is NULL");
        return Err.null_ptr;
    };
    const scalar_ptr = priv_scalar32 orelse {
        ra8_log_emit_error(tag, "enc_key: priv_scalar32 is NULL");
        return Err.null_ptr;
    };
    const fp_ptr = pub_fingerprint12 orelse {
        ra8_log_emit_error(tag, "enc_key: pub_fingerprint12 is NULL");
        return Err.null_ptr;
    };

    const scalar: *const [enc.Size.privkey_bytes]u8 = @ptrCast(scalar_ptr);
    const fp: *const [enc.Size.fingerprint_bytes]u8 = @ptrCast(fp_ptr);
    var sealed = enc.sealRecord(key_id, flags, scalar, fp) orelse {
        return Err.validation_failed;
    };
    defer zeroizeRecord(&sealed);
    out.* = sealed;
    return Err.ok;
}

export fn ra8_dfu_enc_key_load(
    provider: ?*const Provider,
    slot_id: u32,
    out_slot: ?*enc.Slot,
) u16 {
    const out = out_slot orelse {
        ra8_log_emit_error(tag, "enc_key: out_slot is NULL");
        return Err.null_ptr;
    };
    const p = provider orelse {
        ra8_log_emit_error(tag, "enc_key: provider is NULL");
        return Err.null_ptr;
    };
    if (p.allow_dev > 1) {
        return Err.invalid_arg;
    }
    const allow_dev = (p.allow_dev == 1);

    // 1. Primary: RSIP hardware key-slot backend.
    if (p.read_rsip) |read_rsip| {
        var rsip_slot: enc.Slot = std.mem.zeroes(enc.Slot);
        defer zeroizeSlot(&rsip_slot);
        const rsip_err = read_rsip(slot_id, &rsip_slot);
        if (rsip_err == Err.ok) {
            const check_err = validateRsipSlot(&rsip_slot, allow_dev);
            if (check_err != Err.ok) {
                ra8_log_emit_error(tag, "enc_key: rsip slot validation failed");
                return check_err;
            }
            out.* = rsip_slot;
            return Err.ok;
        }
        if (rsip_err != Err.not_supported and rsip_err != Err.not_found) {
            ra8_log_emit_error(tag, "enc_key: rsip read fault (fail-closed)");
            return rsip_err;
        }
    }

    // 2. Secondary: Extra-MRAM / OTP sealed record.
    if (p.read_otp) |read_otp| {
        var rec: enc.Record = std.mem.zeroes(enc.Record);
        defer zeroizeRecord(&rec);
        const otp_err = read_otp(&rec);
        if (otp_err == Err.ok) {
            const verdict = enc.validateRecord(&rec);
            if (verdict == .ok) {
                if ((rec.flags & enc.Flags.dev_only) != 0 and !allow_dev) {
                    ra8_log_emit_error(tag, "enc_key: dev-only OTP key denied");
                    return Err.access_denied;
                }
                out.* = enc.slotFromRecord(&rec, .otp);
                return Err.ok;
            }
            if (verdict != .blank) {
                ra8_log_emit_error(tag, "enc_key: OTP record corrupt (fail-closed)");
                return mapRecordVerdict(verdict);
            }
        } else if (otp_err != Err.not_found) {
            ra8_log_emit_error(tag, "enc_key: OTP read fault (fail-closed)");
            return otp_err;
        }
    }

    // 3. Tertiary: opt-in development fallback (only if allow_dev == 1).
    if (allow_dev) {
        if (p.read_dev) |read_dev| {
            var dev_rec: enc.Record = std.mem.zeroes(enc.Record);
            defer zeroizeRecord(&dev_rec);
            const dev_err = read_dev(&dev_rec);
            if (dev_err != Err.ok) {
                return dev_err;
            }
            const verdict = enc.validateRecord(&dev_rec);
            if (verdict != .ok) {
                return mapRecordVerdict(verdict);
            }
            out.* = enc.slotFromRecord(&dev_rec, .dev_key);
            return Err.ok;
        }
    }

    return Err.not_found;
}

export fn ra8_dfu_enc_key_zeroize(slot: ?*enc.Slot) void {
    const s = slot orelse return;
    zeroizeSlot(s);
}

export fn ra8_dfu_enc_key_record_zeroize(record: ?*enc.Record) void {
    const r = record orelse return;
    zeroizeRecord(r);
}

export fn ra8_dfu_enc_key_default_provider() *const Provider {
    return &default_provider;
}

export fn ra8_dfu_enc_key_provision_otp(record: ?*const enc.Record) u16 {
    const rec = record orelse {
        ra8_log_emit_error(tag, "enc_key: provision record is NULL");
        return Err.null_ptr;
    };
    const verdict = enc.validateRecord(rec);
    if (verdict != .ok) {
        ra8_log_emit_error(tag, "enc_key: provision refused invalid record");
        return if (verdict == .blank) Err.validation_failed else mapRecordVerdict(verdict);
    }

    // Refuse silent overwrite of an already-programmed OTP slot.
    var existing: [enc.Size.record_bytes]u8 = undefined;
    defer enc.zeroizeBytes(&existing);
    readRawOtp(&existing);
    if (!enc.allEqualByte(&existing, enc.Format.blank_byte)) {
        ra8_log_emit_error(tag, "enc_key: OTP slot already provisioned");
        return Err.exists;
    }

    const src_bytes: *const [enc.Size.record_bytes]u8 = @ptrCast(rec);
    if (off_target) {
        @memcpy(&host_otp_shadow, src_bytes);
        return Err.ok;
    }

    // Program two 32-byte General Purpose OTP pages (0x02E0_76A0..0x02E0_76DF)
    // via the MACI Program command (HUM Ch 59.7.4.5 Table 59.15 p 3593).
    const page0_err = ra8_flash_extra_mram_write(
        enc.Format.extra_mram_addr,
        src_bytes[0..enc.Size.page_bytes].ptr,
        enc.Size.page_bytes,
    );
    if (page0_err != Err.ok) {
        ra8_log_emit_error(tag, "enc_key: OTP page 0 program failed");
        return page0_err;
    }
    const page1_err = ra8_flash_extra_mram_write(
        enc.Format.extra_mram_addr + enc.Size.page_bytes,
        src_bytes[enc.Size.page_bytes..enc.Size.record_bytes].ptr,
        enc.Size.page_bytes,
    );
    if (page1_err != Err.ok) {
        ra8_log_emit_error(tag, "enc_key: OTP page 1 program failed");
        return page1_err;
    }
    return Err.ok;
}

export fn ra8_dfu_enc_key_reset_host_otp() void {
    if (off_target) {
        @memset(&host_otp_shadow, enc.Format.blank_byte);
    }
}
