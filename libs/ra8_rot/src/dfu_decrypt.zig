//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported encrypted DFU decrypt-on-copy engine entry points.
//!
//! Supports both unencrypted plaintext signed images (`[body][ROT1]`) and
//! encrypted signed images (`[ciphertext][R8EN][ROT1]`). Source MRAM is never
//! modified; plaintext is decrypted strictly into the caller's SRAM run buffer
//! and verified against the trailing `ROT1` signature before returning success.
//! On ANY failure, the entire SRAM destination buffer is zeroized.

const builtin = @import("builtin");
const std = @import("std");
const dec = @import("dfu_decrypt");
const enc_key = @import("enc_key");

const off_target = builtin.target.os.tag != .freestanding;

const tag: [*:0]const u8 = "DFU_DEC";

/// `ra8_err_t` codes from `fw_core`.
const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_size: u16 = 0x105;
    pub const not_found: u16 = 0x106;
    pub const not_supported: u16 = 0x107;
    pub const hw_error: u16 = 0x204;
    pub const crc_mismatch: u16 = 0x405;
    pub const validation_failed: u16 = 0x501;
    pub const checksum_mismatch: u16 = 0x502;
    pub const null_ptr: u16 = 0x504;
};

/// Mirrors `ra8_dfu_enc_key_slot_t` in `ra8_dfu_enc_key.h` (56 bytes).
const EncKeySlot = extern struct {
    backend: u8,
    reserved0: u8,
    reserved1: u8,
    reserved2: u8,
    key_id: u32,
    flags: u32,
    priv_scalar: [dec.Size.privkey_bytes]u8,
    pub_fingerprint: [12]u8,
};

comptime {
    if (@sizeOf(EncKeySlot) != 56) @compileError("EncKeySlot size must match ra8_dfu_enc_key_slot_t");
    if (@offsetOf(EncKeySlot, "priv_scalar") != 12) @compileError("EncKeySlot.priv_scalar offset");
}

const KeyBackend = struct {
    pub const rsip_slot: u8 = 1;
    pub const otp: u8 = 2;
    pub const dev_key: u8 = 3;
};

/// Mirrors `ra8_dfu_decrypt_crypto_t` in `ra8_dfu_decrypt.h`.
const CryptoVtable = extern struct {
    ecdh_p256: ?*const fn (
        priv_scalar32: [*]const u8,
        peer_pubkey65: [*]const u8,
        out_shared32: [*]u8,
    ) callconv(.c) u16,
    aes128_ctr: ?*const fn (
        key16: [*]const u8,
        iv16: [*]const u8,
        in: [*]const u8,
        out: [*]u8,
        len: u32,
    ) callconv(.c) u16,
    sha256: ?*const fn (
        data: ?[*]const u8,
        len: u32,
        out32: [*]u8,
    ) callconv(.c) u16,
};

const ra8_log_emit_error = @import("fw_core").log.emitError;
const rot_api = @import("rot_api");
const enc_key_api = @import("enc_key_api");
fn ra8_dfu_enc_key_default_provider() *const anyopaque {
    return enc_key_api.ra8_dfu_enc_key_default_provider();
}
fn ra8_dfu_enc_key_load(provider: ?*const anyopaque, slot_id: u32, out_slot: ?*EncKeySlot) u16 {
    if (provider) |p| {
        if ((@intFromPtr(p) & (@alignOf(enc_key_api.Provider) - 1)) != 0) return Err.invalid_arg;
    }
    return enc_key_api.ra8_dfu_enc_key_load(@ptrCast(@alignCast(provider)), slot_id, @ptrCast(@alignCast(out_slot)));
}
fn ra8_dfu_enc_key_zeroize(slot: ?*EncKeySlot) void {
    enc_key_api.ra8_dfu_enc_key_zeroize(@ptrCast(@alignCast(slot)));
}
fn ra8_rot_verify_image(image_base: ?[*]const u8, body_len: u32, out_trailer: ?*const anyopaque) u16 {
    if (out_trailer) |tr| {
        if ((@intFromPtr(tr) & 3) != 0) return Err.validation_failed;
    }
    return rot_api.ra8_rot_verify_image(image_base, body_len, @ptrCast(@alignCast(out_trailer)));
}
fn ra8_rot_trailer_image_version(trailer: ?*const anyopaque) u32 {
    if (trailer) |tr| {
        if ((@intFromPtr(tr) & 3) != 0) return 0;
    }
    return rot_api.ra8_rot_trailer_image_version(@ptrCast(@alignCast(trailer)));
}

/// Registered crypto backend vtable (null selects built-in HostCrypto off-target,
/// or fails closed with `not_supported` on freestanding targets).
var registered_crypto: ?CryptoVtable = null;

/// Registered key-storage provider override (null selects the immutable
/// production default `ra8_dfu_enc_key_default_provider()`).
var registered_key_provider: ?*const anyopaque = null;

/// Active backend adapter bridging `registered_crypto` or off-target `HostCrypto`
/// into `dec.decryptBody`.
const ActiveCrypto = struct {
    pub const EcdhStatus = enum { ok, invalid_point, fault };

    pub fn ecdhP256(
        priv_scalar: *const [dec.Size.privkey_bytes]u8,
        peer_pubkey: *const [dec.Size.pubkey_bytes]u8,
        out_shared: *[dec.Size.shared_secret_bytes]u8,
    ) EcdhStatus {
        if (registered_crypto) |v| {
            const rc = v.ecdh_p256.?(priv_scalar, peer_pubkey, out_shared);
            if (rc == Err.ok) return .ok;
            if (rc == Err.validation_failed or rc == Err.invalid_arg) return .invalid_point;
            return .fault;
        }
        if (comptime off_target) {
            return switch (dec.HostCrypto.ecdhP256(priv_scalar, peer_pubkey, out_shared)) {
                .ok => .ok,
                .invalid_point => .invalid_point,
                .fault => .fault,
            };
        }
        return .fault;
    }

    pub fn aes128Ctr(
        key: *const [dec.Size.aes_key_bytes]u8,
        iv: *const [dec.Size.nonce_iv_bytes]u8,
        input: []const u8,
        output: []u8,
    ) bool {
        if (input.len != output.len) return false;
        if (registered_crypto) |v| {
            return v.aes128_ctr.?(key, iv, input.ptr, output.ptr, @intCast(input.len)) == Err.ok;
        }
        if (comptime off_target) {
            return dec.HostCrypto.aes128Ctr(key, iv, input, output);
        }
        return false;
    }

    pub fn sha256(data: []const u8, out: *[dec.Size.sha256_digest_bytes]u8) bool {
        if (registered_crypto) |v| {
            return v.sha256.?(if (data.len == 0) null else data.ptr, @intCast(data.len), out) == Err.ok;
        }
        if (comptime off_target) {
            return dec.HostCrypto.sha256(data, out);
        }
        return false;
    }
};

fn cryptoReady() bool {
    return registered_crypto != null or off_target;
}

fn mapEnvelopeVerdict(verdict: dec.EnvelopeVerdict) u16 {
    return switch (verdict) {
        .ok => Err.ok,
        .bad_body_len => Err.invalid_size,
        .malformed => Err.validation_failed,
    };
}

fn mapDecryptError(err: dec.DecryptError) u16 {
    return switch (err) {
        error.BadBodyLen => Err.invalid_size,
        error.MalformedEnvelope, error.InvalidScalar, error.InvalidPeerPoint => Err.validation_failed,
        error.MacMismatch => Err.checksum_mismatch,
        error.CryptoFault => Err.hw_error,
    };
}

noinline fn decryptBodyActive(
    ciphertext: []const u8,
    envelope: *const dec.Envelope,
    scalar: *const [dec.Size.privkey_bytes]u8,
    out_plaintext: []u8,
) u16 {
    dec.decryptBody(ActiveCrypto, ciphertext, envelope, scalar, out_plaintext) catch |err| {
        enc_key.zeroizeBytes(out_plaintext);
        ra8_log_emit_error(tag, "decrypt: envelope auth or decrypt failed");
        return mapDecryptError(err);
    };
    return Err.ok;
}

fn readMagicAt(base: [*]const u8, offset: u32) u32 {
    const ptr = base + offset;
    return std.mem.readInt(u32, ptr[0..4], .little);
}

/// Screen a `ROT1` trailer header (magic, version, body_len, sig_len) before
/// spending ECDH cycles on a malformed encrypted image.
fn screenRotTrailerBytes(trailer_ptr: [*]const u8, expected_body_len: u32) u16 {
    const magic = std.mem.readInt(u32, trailer_ptr[0..4], .little);
    const version = std.mem.readInt(u32, trailer_ptr[4..8], .little);
    const body_len = std.mem.readInt(u32, trailer_ptr[12..16], .little);
    const sig_len = std.mem.readInt(u32, trailer_ptr[16..20], .little);
    if (magic != dec.Format.rot_magic or version != 1) {
        return Err.validation_failed;
    }
    if (body_len == 0 or body_len > dec.Format.body_max or body_len != expected_body_len) {
        return Err.invalid_size;
    }
    if (sig_len == 0 or sig_len > 64) {
        return Err.invalid_size;
    }
    return Err.ok;
}

// exports --

export fn ra8_dfu_enc_envelope_validate(env: ?*const dec.Envelope, expected_body_len: u32) u16 {
    const record = env orelse {
        ra8_log_emit_error(tag, "decrypt: envelope is NULL");
        return Err.null_ptr;
    };
    return mapEnvelopeVerdict(dec.validateEnvelope(record, expected_body_len));
}

export fn ra8_dfu_enc_classify_image(slot_base: ?*const anyopaque, body_len: u32) u8 {
    const base = slot_base orelse return @backingInt(dec.ImageKind.unknown);
    if (body_len == 0 or body_len > dec.Format.body_max) {
        return @backingInt(dec.ImageKind.unknown);
    }
    const bytes: [*]const u8 = @ptrCast(base);
    return @backingInt(dec.classifyMagic(readMagicAt(bytes, body_len)));
}

export fn ra8_dfu_enc_envelope_after(slot_base: ?*const anyopaque, body_len: u32) ?*const dec.Envelope {
    const base = slot_base orelse return null;
    if (body_len == 0 or body_len > dec.Format.body_max) return null;
    const bytes: [*]const u8 = @ptrCast(base);
    const ptr = bytes + body_len;
    if ((@intFromPtr(ptr) & (@alignOf(dec.Envelope) - 1)) != 0) return null;
    return @ptrCast(@alignCast(ptr));
}

export fn ra8_dfu_enc_rot_trailer_after(slot_base: ?*const anyopaque, body_len: u32) ?*const anyopaque {
    const base = slot_base orelse return null;
    if (body_len == 0 or body_len > dec.Format.body_max) return null;
    const bytes: [*]const u8 = @ptrCast(base);
    const kind = dec.classifyMagic(readMagicAt(bytes, body_len));
    const offset: u32 = switch (kind) {
        .plaintext => body_len,
        .encrypted => body_len + dec.Size.envelope_bytes,
        .unknown => return null,
    };
    const ptr = bytes + offset;
    if ((@intFromPtr(ptr) & 3) != 0) return null;
    return @ptrCast(ptr);
}

export fn ra8_dfu_decrypt_set_crypto(crypto: ?*const CryptoVtable) u16 {
    const cfg = crypto orelse {
        registered_crypto = null;
        return Err.ok;
    };
    if (cfg.ecdh_p256 == null or cfg.aes128_ctr == null or cfg.sha256 == null) {
        ra8_log_emit_error(tag, "decrypt: crypto vtable has NULL callback");
        return Err.null_ptr;
    }
    registered_crypto = cfg.*;
    return Err.ok;
}

export fn ra8_dfu_decrypt_set_key_provider(provider: ?*const anyopaque) u16 {
    registered_key_provider = provider;
    return Err.ok;
}

export fn ra8_dfu_decrypt_body_with_key(
    ciphertext: ?[*]const u8,
    body_len: u32,
    envelope: ?*const dec.Envelope,
    device_priv_scalar32: ?[*]const u8,
    out_plaintext: ?[*]u8,
) u16 {
    const ct_ptr = ciphertext orelse {
        ra8_log_emit_error(tag, "decrypt: ciphertext is NULL");
        return Err.null_ptr;
    };
    const env = envelope orelse {
        ra8_log_emit_error(tag, "decrypt: envelope is NULL");
        return Err.null_ptr;
    };
    const scalar_ptr = device_priv_scalar32 orelse {
        ra8_log_emit_error(tag, "decrypt: device_priv_scalar32 is NULL");
        return Err.null_ptr;
    };
    const pt_ptr = out_plaintext orelse {
        ra8_log_emit_error(tag, "decrypt: out_plaintext is NULL");
        return Err.null_ptr;
    };
    if (body_len == 0 or body_len > dec.Format.body_max) {
        return Err.invalid_size;
    }
    const ct_addr = @intFromPtr(ct_ptr);
    const pt_addr = @intFromPtr(pt_ptr);
    if (dec.rangesOverlap(ct_addr, body_len, pt_addr, body_len)) {
        ra8_log_emit_error(tag, "decrypt: ciphertext and plaintext buffers overlap");
        return Err.invalid_arg;
    }
    if (!cryptoReady()) {
        enc_key.zeroizeBytes(pt_ptr[0..body_len]);
        ra8_log_emit_error(tag, "decrypt: crypto backend not registered");
        return Err.not_supported;
    }

    const scalar: *const [dec.Size.privkey_bytes]u8 = @ptrCast(scalar_ptr);
    return decryptBodyActive(ct_ptr[0..body_len], env, scalar, pt_ptr[0..body_len]);
}

export fn ra8_dfu_decrypt_copy_and_verify(
    slot_base: ?*const anyopaque,
    body_len: u32,
    run_dst: ?[*]u8,
    run_dst_cap: u32,
    key_provider: ?*const anyopaque,
    out_img_version: ?*u32,
) u16 {
    const base_any = slot_base orelse {
        ra8_log_emit_error(tag, "decrypt: slot_base is NULL");
        return Err.null_ptr;
    };
    const dst_ptr = run_dst orelse {
        ra8_log_emit_error(tag, "decrypt: run_dst is NULL");
        return Err.null_ptr;
    };
    if (body_len == 0 or body_len > dec.Format.body_max or run_dst_cap < body_len) {
        return Err.invalid_size;
    }

    const src_bytes: [*]const u8 = @ptrCast(base_any);
    const src_addr = @intFromPtr(src_bytes);
    const dst_addr = @intFromPtr(dst_ptr);
    const dst_slice = dst_ptr[0..body_len];

    _ = std.math.add(usize, src_addr, @as(usize, body_len) + 4) catch {
        enc_key.zeroizeBytes(dst_slice);
        return Err.invalid_size;
    };
    const kind = dec.classifyMagic(readMagicAt(src_bytes, body_len));

    const full_src_len: usize = switch (kind) {
        .plaintext => @as(usize, body_len) + dec.Size.rot_trailer_bytes,
        .encrypted => @as(usize, body_len) + dec.Size.envelope_bytes + dec.Size.rot_trailer_bytes,
        .unknown => body_len,
    };
    _ = std.math.add(usize, src_addr, full_src_len) catch {
        enc_key.zeroizeBytes(dst_slice);
        return Err.invalid_size;
    };
    if (dec.rangesOverlap(src_addr, @intCast(full_src_len), dst_addr, body_len)) {
        ra8_log_emit_error(tag, "decrypt: slot_base (incl. trailers) and run_dst overlap");
        return Err.invalid_arg;
    }

    if (kind == .plaintext) {
        // Copy body and trailer into destination / aligned stack copy FIRST so
        // verification runs on the copied bytes (no TOCTOU against writable src).
        var rot_copy: [dec.Size.rot_trailer_bytes]u8 align(4) = undefined;
        @memcpy(&rot_copy, src_bytes[body_len .. body_len + dec.Size.rot_trailer_bytes]);
        @memcpy(dst_slice, src_bytes[0..body_len]);
        const trailer_any: *const anyopaque = @ptrCast(&rot_copy);
        const verify_err = ra8_rot_verify_image(dst_ptr, body_len, trailer_any);
        if (verify_err != Err.ok) {
            enc_key.zeroizeBytes(dst_slice);
            return verify_err;
        }
        if (out_img_version) |ver_out| {
            ver_out.* = ra8_rot_trailer_image_version(trailer_any);
        }
        return Err.ok;
    }

    if (kind == .encrypted) {
        if (!cryptoReady()) {
            enc_key.zeroizeBytes(dst_slice);
            ra8_log_emit_error(tag, "decrypt: crypto backend not registered");
            return Err.not_supported;
        }

        // Copy the 148-byte envelope into an aligned stack copy so even non-4-byte
        // aligned host test body lengths work cleanly without UB.
        var env_copy: dec.Envelope = undefined;
        defer enc_key.zeroizeBytes(std.mem.asBytes(&env_copy));
        @memcpy(std.mem.asBytes(&env_copy), src_bytes[body_len .. body_len + dec.Size.envelope_bytes]);

        const env_verdict = dec.validateEnvelope(&env_copy, body_len);
        if (env_verdict != .ok) {
            enc_key.zeroizeBytes(dst_slice);
            ra8_log_emit_error(tag, "decrypt: R8EN envelope validation failed");
            return mapEnvelopeVerdict(env_verdict);
        }

        // Screen trailing ROT1 trailer before loading device key / running ECDH.
        const rot_offset: u32 = body_len + dec.Size.envelope_bytes;
        const rot_bytes = src_bytes + rot_offset;
        const rot_screen_err = screenRotTrailerBytes(rot_bytes, body_len);
        if (rot_screen_err != Err.ok) {
            enc_key.zeroizeBytes(dst_slice);
            ra8_log_emit_error(tag, "decrypt: trailing ROT1 header invalid");
            return rot_screen_err;
        }

        // Load device decryption key from provider (explicit -> registered -> production default).
        const provider = key_provider orelse registered_key_provider orelse ra8_dfu_enc_key_default_provider();
        var key_slot: EncKeySlot = std.mem.zeroes(EncKeySlot);
        defer ra8_dfu_enc_key_zeroize(&key_slot);

        const key_err = ra8_dfu_enc_key_load(provider, 0, &key_slot);
        if (key_err != Err.ok) {
            enc_key.zeroizeBytes(dst_slice);
            ra8_log_emit_error(tag, "decrypt: device key load failed");
            return key_err;
        }
        if (key_slot.backend != KeyBackend.otp and key_slot.backend != KeyBackend.dev_key) {
            enc_key.zeroizeBytes(dst_slice);
            ra8_log_emit_error(tag, "decrypt: unsupported key-slot backend for software ECDH");
            return Err.not_supported;
        }

        // Authenticate R8EN HMAC-SHA256, unwrap K_img, and decrypt directly into run_dst.
        const dec_err = decryptBodyActive(
            src_bytes[0..body_len],
            &env_copy,
            &key_slot.priv_scalar,
            dst_slice,
        );
        if (dec_err != Err.ok) {
            return dec_err;
        }

        // Scrub device scalar immediately after decryption completes.
        ra8_dfu_enc_key_zeroize(&key_slot);

        // Copy ROT1 trailer into an aligned local buffer and verify signature
        // over the DECRYPTED PLAINTEXT in SRAM (`dst_slice`).
        var rot_copy: [dec.Size.rot_trailer_bytes]u8 align(4) = undefined;
        @memcpy(&rot_copy, rot_bytes[0..dec.Size.rot_trailer_bytes]);
        const trailer_any: *const anyopaque = @ptrCast(&rot_copy);

        const verify_err = ra8_rot_verify_image(dst_ptr, body_len, trailer_any);
        if (verify_err != Err.ok) {
            // Fail-closed invariant: tampered ciphertext or bad signature MUST
            // leave zero plaintext bytes behind in SRAM.
            enc_key.zeroizeBytes(dst_slice);
            ra8_log_emit_error(tag, "decrypt: plaintext ROT1 verify failed -- SRAM scrubbed");
            return verify_err;
        }

        if (out_img_version) |ver_out| {
            ver_out.* = ra8_rot_trailer_image_version(trailer_any);
        }
        return Err.ok;
    }

    enc_key.zeroizeBytes(dst_slice);
    ra8_log_emit_error(tag, "decrypt: unknown image trailer magic");
    return Err.validation_failed;
}

export fn ra8_dfu_decrypt_zeroize(buf: ?[*]u8, len: u32) void {
    const ptr = buf orelse return;
    if (len == 0) return;
    enc_key.zeroizeBytes(ptr[0..len]);
}
