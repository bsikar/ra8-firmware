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

const tag = "DFU_DEC";

/// Canonical `ra8_err_t` codes from `fw_core`.
const Err = @import("fw_core").err;

/// Mirrors `ra8_dfu_enc_key_slot_t` in `ra8_rot` (56 bytes).
const EncKeySlot = extern struct {
    backend: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
    key_id: u32 = 0,
    flags: u32 = 0,
    secret_scalar: [dec.Size.privkey_bytes]u8 = @splat(0),
    pub_fingerprint: [12]u8 = @splat(0),
};

comptime {
    if (@sizeOf(EncKeySlot) != 56) @compileError("EncKeySlot size must match ra8_dfu_enc_key_slot_t");
    if (@offsetOf(EncKeySlot, "secret_scalar") != 12) @compileError("EncKeySlot.secret_scalar offset");
}

const KeyBackend = struct {
    pub const rsip_slot: u8 = 1;
    pub const otp: u8 = 2;
    pub const dev_key: u8 = 3;
};

/// Mirrors `ra8_dfu_decrypt_crypto_t` in `ra8_rot`.
const CryptoVtable = extern struct {
    ecdh_p256: ?*const fn (
        secret_scalar32: [*]const u8,
        peer_pubkey65: [*]const u8,
        out_shared32: [*]u8,
    ) u16,
    aes128_ctr: ?*const fn (
        key16: [*]const u8,
        iv16: [*]const u8,
        in: [*]const u8,
        out: [*]u8,
        len: u32,
    ) u16,
    sha256: ?*const fn (
        data: ?[*]const u8,
        len: u32,
        out32: [*]u8,
    ) u16,
};

const ra8_log_emit_error = @import("fw_core").log.emitError;
const rot_api = @import("rot_api");
const enc_key_api = @import("enc_key_api");
fn ra8_dfu_enc_key_default_provider() *const anyopaque {
    return enc_key_api.ra8_dfu_enc_key_default_provider();
}
fn ra8_dfu_enc_key_load(provider: ?*const anyopaque, slot_id: u32, out_slot: ?*align(1) EncKeySlot) u16 {
    if (provider) |p| {
        if (!std.mem.isAligned(@intFromPtr(p), @alignOf(enc_key_api.Provider))) return Err.invalid_arg;
    }
    if (out_slot) |s| {
        if (!std.mem.isAligned(@intFromPtr(s), @alignOf(EncKeySlot))) return Err.invalid_arg;
    }
    return enc_key_api.ra8_dfu_enc_key_load(@ptrCast(@alignCast(provider)), slot_id, @ptrCast(@alignCast(out_slot)));
}
fn ra8_dfu_enc_key_zeroize(slot: ?*align(1) EncKeySlot) void {
    const s = slot orelse return;
    if (!std.mem.isAligned(@intFromPtr(s), @alignOf(EncKeySlot))) {
        const raw: [*]u8 = @ptrCast(s);
        enc_key.zeroizeBytes(raw[0..@sizeOf(EncKeySlot)]);
        return;
    }
    enc_key_api.ra8_dfu_enc_key_zeroize(@ptrCast(@alignCast(s)));
}
fn ra8_rot_verify_image(image_base: ?[*]const u8, body_len: u32, out_trailer: ?*const anyopaque) u16 {
    if (out_trailer) |tr| {
        if (!std.mem.isAligned(@intFromPtr(tr), 4)) return Err.validation_failed;
    }
    return rot_api.ra8_rot_verify_image(image_base, body_len, @ptrCast(@alignCast(out_trailer)));
}
fn ra8_rot_trailer_image_version(trailer: ?*const anyopaque) u32 {
    if (trailer) |tr| {
        if (!std.mem.isAligned(@intFromPtr(tr), 4)) return 0;
    }
    return rot_api.ra8_rot_trailer_image_version(@ptrCast(@alignCast(trailer)));
}

/// Mirrors `AesContext` in `libs/security/fw_tls/src/internal/core/crypto_api.zig`
/// (256 bytes, 4-byte aligned) for pure-Zig `fw_tls_crypto` AES-128-CTR calls.
const AesContext = extern struct {
    opaque_bytes: [256]u8 align(4) = @splat(0),
};

comptime {
    if (@sizeOf(AesContext) != 256) @compileError("AesContext size must be 256");
    if (@alignOf(AesContext) != 4) @compileError("AesContext alignment must be 4");
}

const aes128_bits: u32 = 128;

const EcdhError = error{
    InvalidPubkey,
    InvalidPrivkey,
    Fault,
};

const AesError = error{
    InvalidKey,
    CryptFailed,
};

const HashError = error{
    LengthOverflow,
    HwFailed,
};

const TrailerScreenError = error{
    InvalidHeader,
    InvalidSize,
};

/// Target-side pure-Zig crypto adapter bridging `fw_tls_crypto` (compact P-256
/// ECDH + compact AES-128-CTR) and `ra8_rsip_sha256` into `dec.decryptBody`.
/// Parameterized on `Externs` so the freestanding externs are only referenced
/// on freestanding targets while host unit tests exercise every adapter path.
fn TargetCryptoAdapter(comptime Externs: type) type {
    return struct {
        pub const EcdhStatus = ActiveCrypto.EcdhStatus;

        pub fn ecdhP256(
            secret_scalar: *const [dec.Size.privkey_bytes]u8,
            peer_pubkey: *const [dec.Size.pubkey_bytes]u8,
            out_shared: *[dec.Size.shared_secret_bytes]u8,
        ) EcdhStatus {
            if (peer_pubkey[0] != dec.Format.uncompressed_point_tag) {
                return .invalid_point;
            }
            Externs.ecdhShared(out_shared, secret_scalar, peer_pubkey[1..65]) catch |e| return switch (e) {
                error.InvalidPubkey, error.InvalidPrivkey => .invalid_point,
                error.Fault => .fault,
            };
            return .ok;
        }

        pub fn aes128Ctr(
            key: *const [dec.Size.aes_key_bytes]u8,
            iv: *const [dec.Size.nonce_iv_bytes]u8,
            input: []const u8,
            output: []u8,
        ) bool {
            if (input.len != output.len) return false;
            if (input.len == 0) return true;

            var ctx = AesContext{};
            Externs.aesInit(&ctx);
            defer Externs.aesFree(&ctx);

            var nonce_ctr: [dec.Size.nonce_iv_bytes]u8 = iv.*;
            defer enc_key.zeroizeBytes(&nonce_ctr);

            var stream_block: [dec.Size.nonce_iv_bytes]u8 = @splat(0);
            defer enc_key.zeroizeBytes(&stream_block);

            var nc_off: usize = 0;
            Externs.aesSetkeyEnc(&ctx, key, aes128_bits) catch return false;
            Externs.aesCryptCtr(
                &ctx,
                &nc_off,
                &nonce_ctr,
                &stream_block,
                input,
                output,
            ) catch return false;
            return true;
        }

        pub fn sha256(data: []const u8, out: *[dec.Size.sha256_digest_bytes]u8) bool {
            Externs.sha256(data, out) catch return false;
            return true;
        }
    };
}

/// Pure-Zig freestanding crypto externs supplied by `fw_tls_crypto` and
/// `ra8_hal` (`ra8_rsip_sha256`). Referenced only when `comptime !off_target`
/// so host builds never emit unresolved freestanding symbols.
const FreestandingExterns = struct {
    const tls_crypto = @import("fw_tls").crypto_api;
    const ra8_rsip_sha256 = @import("ra8_hal").abi.ra8_rsip_sha256;
    const p256_success: i32 = 0;
    const p256_invalid_pubkey: i32 = -2;
    const p256_invalid_privkey: i32 = -3;

    pub fn ecdhShared(
        shared: *[dec.Size.shared_secret_bytes]u8,
        priv: *const [dec.Size.privkey_bytes]u8,
        peer_xy: *const [64]u8,
    ) EcdhError!void {
        const rc = tls_crypto.fw_tls_p256_ecdh_shared(shared, priv, peer_xy);
        return switch (rc) {
            p256_success => {},
            p256_invalid_pubkey => error.InvalidPubkey,
            p256_invalid_privkey => error.InvalidPrivkey,
            else => error.Fault,
        };
    }

    pub fn aesInit(ctx: *AesContext) void {
        tls_crypto.fw_tls_aes_init(@ptrCast(ctx));
    }

    pub fn aesFree(ctx: *AesContext) void {
        tls_crypto.fw_tls_aes_free(@ptrCast(ctx));
    }

    pub fn aesSetkeyEnc(
        ctx: *AesContext,
        key: *const [dec.Size.aes_key_bytes]u8,
        keybits: u32,
    ) AesError!void {
        if (tls_crypto.fw_tls_aes_setkey_enc(@ptrCast(ctx), key, keybits) != 0) {
            return error.InvalidKey;
        }
    }

    pub fn aesCryptCtr(
        ctx: *AesContext,
        nc_off: *usize,
        nonce_counter: *[16]u8,
        stream_block: *[16]u8,
        input: []const u8,
        output: []u8,
    ) AesError!void {
        if (input.len != output.len) return error.CryptFailed;
        if (tls_crypto.fw_tls_aes_crypt_ctr(
            @ptrCast(ctx),
            input.len,
            nc_off,
            nonce_counter,
            stream_block,
            input.ptr,
            output.ptr,
        ) != 0) {
            return error.CryptFailed;
        }
    }

    pub fn sha256(data: []const u8, out: *[dec.Size.sha256_digest_bytes]u8) HashError!void {
        const len_u32 = std.math.cast(u32, data.len) orelse return error.LengthOverflow;
        const empty_byte = [1]u8{0};
        const ptr: [*]const u8 = if (data.len == 0) &empty_byte else data.ptr;
        if (ra8_rsip_sha256(ptr, len_u32, out) != Err.ok) {
            return error.HwFailed;
        }
    }
};

const DefaultTargetCrypto = TargetCryptoAdapter(FreestandingExterns);

/// Registered crypto backend vtable override (null selects built-in
/// `HostCrypto` off-target, or built-in pure-Zig `DefaultTargetCrypto`
/// backed by `fw_tls_crypto` + `ra8_rsip_sha256` on freestanding targets).
var registered_crypto: ?CryptoVtable = null;

/// Registered key-storage provider override (null selects the immutable
/// production default `ra8_dfu_enc_key_default_provider()`).
var registered_key_provider: ?*const anyopaque = null;

/// Active backend adapter bridging `registered_crypto`, off-target `HostCrypto`,
/// or freestanding `DefaultTargetCrypto` into `dec.decryptBody`.
const ActiveCrypto = struct {
    pub const EcdhStatus = enum { ok, invalid_point, fault };

    pub fn ecdhP256(
        secret_scalar: *const [dec.Size.privkey_bytes]u8,
        peer_pubkey: *const [dec.Size.pubkey_bytes]u8,
        out_shared: *[dec.Size.shared_secret_bytes]u8,
    ) EcdhStatus {
        if (registered_crypto) |v| {
            const ecdh_fn = v.ecdh_p256 orelse return .fault;
            const rc = ecdh_fn(secret_scalar, peer_pubkey, out_shared);
            if (rc == Err.ok) return .ok;
            if (rc == Err.validation_failed or rc == Err.invalid_arg) return .invalid_point;
            return .fault;
        }
        if (comptime off_target) {
            return switch (dec.HostCrypto.ecdhP256(secret_scalar, peer_pubkey, out_shared)) {
                .ok => .ok,
                .invalid_point => .invalid_point,
                .fault => .fault,
            };
        }
        return DefaultTargetCrypto.ecdhP256(secret_scalar, peer_pubkey, out_shared);
    }

    pub fn aes128Ctr(
        key: *const [dec.Size.aes_key_bytes]u8,
        iv: *const [dec.Size.nonce_iv_bytes]u8,
        input: []const u8,
        output: []u8,
    ) bool {
        if (input.len != output.len) return false;
        if (registered_crypto) |v| {
            const aes_fn = v.aes128_ctr orelse return false;
            const len_u32 = std.math.cast(u32, input.len) orelse return false;
            return aes_fn(key, iv, input.ptr, output.ptr, len_u32) == Err.ok;
        }
        if (comptime off_target) {
            return dec.HostCrypto.aes128Ctr(key, iv, input, output);
        }
        return DefaultTargetCrypto.aes128Ctr(key, iv, input, output);
    }

    pub fn sha256(data: []const u8, out: *[dec.Size.sha256_digest_bytes]u8) bool {
        if (registered_crypto) |v| {
            const sha_fn = v.sha256 orelse return false;
            const len_u32 = std.math.cast(u32, data.len) orelse return false;
            return sha_fn(if (data.len == 0) null else data.ptr, len_u32, out) == Err.ok;
        }
        if (comptime off_target) {
            return dec.HostCrypto.sha256(data, out);
        }
        return DefaultTargetCrypto.sha256(data, out);
    }
};

fn cryptoReady() bool {
    return true;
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

fn mapTrailerScreenError(err: TrailerScreenError) u16 {
    return switch (err) {
        error.InvalidHeader => Err.validation_failed,
        error.InvalidSize => Err.invalid_size,
    };
}

noinline fn decryptBodyActive(
    ciphertext: []const u8,
    envelope: *const dec.Envelope,
    scalar: *const [dec.Size.privkey_bytes]u8,
    out_plaintext: []u8,
) dec.DecryptError!void {
    dec.decryptBody(ActiveCrypto, ciphertext, envelope, scalar, out_plaintext) catch |err| {
        enc_key.zeroizeBytes(out_plaintext);
        ra8_log_emit_error(tag, "decrypt: envelope auth or decrypt failed");
        return err;
    };
}

fn readMagicAt(bytes: *const [4]u8) u32 {
    return std.mem.readInt(u32, bytes, .little);
}

/// Screen a `ROT1` trailer header (magic, version, body_len, sig_len) before
/// spending ECDH cycles on a malformed encrypted image.
fn screenRotTrailerBytes(trailer_ptr: *const [20]u8, expected_body_len: u32) TrailerScreenError!void {
    const magic = std.mem.readInt(u32, trailer_ptr[0..4], .little);
    const version = std.mem.readInt(u32, trailer_ptr[4..8], .little);
    const body_len = std.mem.readInt(u32, trailer_ptr[12..16], .little);
    const sig_len = std.mem.readInt(u32, trailer_ptr[16..20], .little);
    if (magic != dec.Format.rot_magic or version != 1) {
        return error.InvalidHeader;
    }
    if (body_len == 0 or body_len > dec.Format.body_max or body_len != expected_body_len) {
        return error.InvalidSize;
    }
    if (sig_len == 0 or sig_len > 64) {
        return error.InvalidSize;
    }
}

// exports --

pub fn ra8_dfu_enc_envelope_validate(env: ?*const dec.Envelope, expected_body_len: u32) u16 {
    const record = env orelse {
        ra8_log_emit_error(tag, "decrypt: envelope is NULL");
        return Err.null_ptr;
    };
    return mapEnvelopeVerdict(dec.validateEnvelope(record, expected_body_len));
}

pub fn ra8_dfu_enc_classify_image(slot_base: ?*const anyopaque, body_len: u32) u8 {
    const base = slot_base orelse return @backingInt(dec.ImageKind.unknown);
    if (body_len == 0 or body_len > dec.Format.body_max) {
        return @backingInt(dec.ImageKind.unknown);
    }
    const bytes: [*]const u8 = @ptrCast(base);
    return @backingInt(dec.classifyMagic(readMagicAt(bytes[body_len..][0..4])));
}

pub fn ra8_dfu_enc_envelope_after(slot_base: ?*const anyopaque, body_len: u32) ?*const dec.Envelope {
    const base = slot_base orelse return null;
    if (body_len == 0 or body_len > dec.Format.body_max) return null;
    const bytes: [*]const u8 = @ptrCast(base);
    _ = std.math.add(usize, @intFromPtr(bytes), body_len) catch return null;
    const ptr = bytes + body_len;
    if (!std.mem.isAligned(@intFromPtr(ptr), @alignOf(dec.Envelope))) return null;
    return @ptrCast(@alignCast(ptr));
}

pub fn ra8_dfu_enc_rot_trailer_after(slot_base: ?*const anyopaque, body_len: u32) ?*const anyopaque {
    const base = slot_base orelse return null;
    if (body_len == 0 or body_len > dec.Format.body_max) return null;
    const bytes: [*]const u8 = @ptrCast(base);
    _ = std.math.add(usize, @intFromPtr(bytes), @as(usize, body_len) + 4) catch return null;
    const kind = dec.classifyMagic(readMagicAt(bytes[body_len..][0..4]));
    const offset: u32 = switch (kind) {
        .plaintext => body_len,
        .encrypted => std.math.add(u32, body_len, dec.Size.envelope_bytes) catch return null,
        .unknown => return null,
    };
    _ = std.math.add(usize, @intFromPtr(bytes), offset) catch return null;
    const ptr = bytes + offset;
    if ((@intFromPtr(ptr) & 3) != 0) return null;
    return @ptrCast(ptr);
}

pub fn ra8_dfu_decrypt_set_crypto(crypto: ?*const CryptoVtable) u16 {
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

pub fn ra8_dfu_decrypt_set_key_provider(provider: ?*const anyopaque) u16 {
    registered_key_provider = provider;
    return Err.ok;
}

pub fn ra8_dfu_decrypt_body_with_key(
    ciphertext: ?[*]const u8,
    body_len: u32,
    envelope: ?*const dec.Envelope,
    device_secret_scalar32: ?[*]const u8,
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
    const scalar_ptr = device_secret_scalar32 orelse {
        ra8_log_emit_error(tag, "decrypt: device_secret_scalar32 is NULL");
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
    decryptBodyActive(ct_ptr[0..body_len], env, scalar, pt_ptr[0..body_len]) catch |err| {
        return mapDecryptError(err);
    };
    return Err.ok;
}

pub fn ra8_dfu_decrypt_copy_and_verify(
    slot_base: ?*const anyopaque,
    body_len: u32,
    run_dst: ?[*]u8,
    run_dst_cap: u32,
    key_provider: ?*const anyopaque,
    out_img_version: ?*u32,
) u16 {
    if (out_img_version) |ver_out| ver_out.* = 0;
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
    const kind = dec.classifyMagic(readMagicAt(src_bytes[body_len..][0..4]));

    const full_src_len: usize = switch (kind) {
        .plaintext => @as(usize, body_len) + dec.Size.rot_trailer_bytes,
        .encrypted => @as(usize, body_len) + dec.Size.envelope_bytes + dec.Size.rot_trailer_bytes,
        .unknown => body_len,
    };
    _ = std.math.add(usize, src_addr, full_src_len) catch {
        enc_key.zeroizeBytes(dst_slice);
        return Err.invalid_size;
    };
    const full_src_len_u32 = std.math.cast(u32, full_src_len) orelse {
        enc_key.zeroizeBytes(dst_slice);
        return Err.invalid_size;
    };
    if (dec.rangesOverlap(src_addr, full_src_len_u32, dst_addr, body_len)) {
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
        screenRotTrailerBytes(rot_bytes[0..20], body_len) catch |err| {
            enc_key.zeroizeBytes(dst_slice);
            ra8_log_emit_error(tag, "decrypt: trailing ROT1 header invalid");
            return mapTrailerScreenError(err);
        };

        // Load device decryption key from provider (explicit -> registered -> production default).
        const provider = key_provider orelse registered_key_provider orelse ra8_dfu_enc_key_default_provider();
        var key_slot: EncKeySlot = .{};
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
        decryptBodyActive(
            src_bytes[0..body_len],
            &env_copy,
            &key_slot.secret_scalar,
            dst_slice,
        ) catch |err| {
            return mapDecryptError(err);
        };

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

pub fn ra8_dfu_decrypt_zeroize(buf: ?[*]u8, len: u32) void {
    const ptr = buf orelse return;
    if (len == 0) return;
    enc_key.zeroizeBytes(ptr[0..len]);
}

test "TargetCryptoAdapter decrypts golden ECIES-P256 + AES-128-CTR vector and scrubs AES state" {
    const HostBackedExterns = struct {
        var aes_init_calls: u32 = 0;
        var aes_free_calls: u32 = 0;
        var ecdh_calls: u32 = 0;
        var sha_calls: u32 = 0;

        pub fn ecdhShared(
            shared: *[dec.Size.shared_secret_bytes]u8,
            priv: *const [dec.Size.privkey_bytes]u8,
            peer_xy: *const [64]u8,
        ) EcdhError!void {
            ecdh_calls += 1;
            var sec1: [dec.Size.pubkey_bytes]u8 = undefined;
            sec1[0] = dec.Format.uncompressed_point_tag;
            @memcpy(sec1[1..], peer_xy);
            return switch (dec.HostCrypto.ecdhP256(priv, &sec1, shared)) {
                .ok => {},
                .invalid_point => error.InvalidPubkey,
                .fault => error.Fault,
            };
        }

        pub fn aesInit(ctx: *AesContext) void {
            aes_init_calls += 1;
            ctx.* = .{};
        }

        pub fn aesFree(ctx: *AesContext) void {
            aes_free_calls += 1;
            enc_key.zeroizeBytes(&ctx.opaque_bytes);
        }

        pub fn aesSetkeyEnc(
            ctx: *AesContext,
            key: *const [dec.Size.aes_key_bytes]u8,
            keybits: u32,
        ) AesError!void {
            if (keybits != aes128_bits) return error.InvalidKey;
            @memcpy(ctx.opaque_bytes[0..16], key);
        }

        pub fn aesCryptCtr(
            ctx: *AesContext,
            nc_off: *usize,
            nonce_counter: *[16]u8,
            stream_block: *[16]u8,
            input: []const u8,
            output: []u8,
        ) AesError!void {
            _ = nc_off;
            _ = stream_block;
            const k: *const [16]u8 = @ptrCast(ctx.opaque_bytes[0..16]);
            if (!dec.HostCrypto.aes128Ctr(k, nonce_counter, input, output)) {
                return error.CryptFailed;
            }
        }

        pub fn sha256(data: []const u8, out: *[dec.Size.sha256_digest_bytes]u8) HashError!void {
            sha_calls += 1;
            if (!dec.HostCrypto.sha256(data, out)) return error.HwFailed;
        }
    };

    const Adapter = TargetCryptoAdapter(HostBackedExterns);
    HostBackedExterns.aes_init_calls = 0;
    HostBackedExterns.aes_free_calls = 0;
    HostBackedExterns.ecdh_calls = 0;
    HostBackedExterns.sha_calls = 0;

    var d_dev: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&d_dev, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
    var env_raw: [dec.Size.envelope_bytes]u8 = undefined;
    _ = try std.fmt.hexToBytes(
        &env_raw,
        "4e453852010000000100000040000000" ++
            "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f" ++
            "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299" ++
            "000000" ++
            "a0a1a2a3a4a5a6a7a8a9aaab00000000" ++
            "a6208134896b18293178fe3b635df400" ++
            "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8",
    );
    var ct: [64]u8 = undefined;
    _ = try std.fmt.hexToBytes(
        &ct,
        "9df8ea74231a7f6e3c3a6258a0012502f7ce43571593a842eb71789501689724" ++
            "667cfe711ef37062b6a41bc17e97c9b4c41361c74fb80453325ea7b13718b234",
    );
    var expected_pt: [64]u8 = undefined;
    _ = try std.fmt.hexToBytes(
        &expected_pt,
        "05101b26313c47525d68737e89949faab5c0cbd6e1ecf7020d18232e39444f5a" ++
            "65707b86919ca7b2bdc8d3dee9f4ff0a15202b36414c57626d78838e99a4afba",
    );

    var env: dec.Envelope = undefined;
    @memcpy(std.mem.asBytes(&env), &env_raw);

    var pt: [64]u8 = @splat(0xAA);
    try dec.decryptBody(Adapter, &ct, &env, &d_dev, &pt);
    try std.testing.expectEqualSlices(u8, &expected_pt, &pt);
    try std.testing.expectEqual(@as(u32, 1), HostBackedExterns.ecdh_calls);
    try std.testing.expectEqual(@as(u32, 2), HostBackedExterns.aes_init_calls);
    try std.testing.expectEqual(@as(u32, 2), HostBackedExterns.aes_free_calls);
    try std.testing.expect(HostBackedExterns.sha_calls > 0);
}

test "TargetCryptoAdapter maps error codes, rejects non-SEC1 prefix, and handles empty inputs" {
    const FaultExterns = struct {
        var ecdh_err: ?EcdhError = null;
        var setkey_err: ?AesError = null;
        var ctr_err: ?AesError = null;
        var sha_err: ?HashError = null;
        var ecdh_calls: u32 = 0;
        var free_calls: u32 = 0;
        var last_sha_len: usize = 0xFFFF;

        pub fn ecdhShared(
            _: *[dec.Size.shared_secret_bytes]u8,
            _: *const [dec.Size.privkey_bytes]u8,
            _: *const [64]u8,
        ) EcdhError!void {
            ecdh_calls += 1;
            if (ecdh_err) |err| return err;
        }
        pub fn aesInit(ctx: *AesContext) void {
            ctx.* = .{};
        }
        pub fn aesFree(_: *AesContext) void {
            free_calls += 1;
        }
        pub fn aesSetkeyEnc(
            _: *AesContext,
            _: *const [dec.Size.aes_key_bytes]u8,
            _: u32,
        ) AesError!void {
            if (setkey_err) |err| return err;
        }
        pub fn aesCryptCtr(
            _: *AesContext,
            _: *usize,
            _: *[16]u8,
            _: *[16]u8,
            _: []const u8,
            _: []u8,
        ) AesError!void {
            if (ctr_err) |err| return err;
        }
        pub fn sha256(data: []const u8, out: *[dec.Size.sha256_digest_bytes]u8) HashError!void {
            last_sha_len = data.len;
            @memset(out, 0x11);
            if (sha_err) |err| return err;
        }
    };

    const Adapter = TargetCryptoAdapter(FaultExterns);
    const scalar: [32]u8 = @splat(0x01);
    var pubkey: [65]u8 = @splat(0x02);
    var shared: [32]u8 = @splat(0);

    // Non-0x04 SEC1 prefix rejected before invoking extern ECDH.
    FaultExterns.ecdh_calls = 0;
    try std.testing.expectEqual(ActiveCrypto.EcdhStatus.invalid_point, Adapter.ecdhP256(&scalar, &pubkey, &shared));
    try std.testing.expectEqual(@as(u32, 0), FaultExterns.ecdh_calls);

    pubkey[0] = dec.Format.uncompressed_point_tag;
    FaultExterns.ecdh_err = error.InvalidPubkey;
    try std.testing.expectEqual(ActiveCrypto.EcdhStatus.invalid_point, Adapter.ecdhP256(&scalar, &pubkey, &shared));
    FaultExterns.ecdh_err = error.InvalidPrivkey;
    try std.testing.expectEqual(ActiveCrypto.EcdhStatus.invalid_point, Adapter.ecdhP256(&scalar, &pubkey, &shared));
    FaultExterns.ecdh_err = error.Fault;
    try std.testing.expectEqual(ActiveCrypto.EcdhStatus.fault, Adapter.ecdhP256(&scalar, &pubkey, &shared));

    // AES-CTR empty input succeeds without touching externs; mismatched lengths fail.
    const key: [16]u8 = @splat(0x11);
    const iv: [16]u8 = @splat(0x22);
    var out4: [4]u8 = @splat(0);
    const in4: [4]u8 = @splat(0x33);
    FaultExterns.free_calls = 0;
    try std.testing.expect(Adapter.aes128Ctr(&key, &iv, &.{}, out4[0..0]));
    try std.testing.expectEqual(@as(u32, 0), FaultExterns.free_calls);
    try std.testing.expect(!Adapter.aes128Ctr(&key, &iv, &in4, out4[0..2]));

    // AES setkey failure still frees context.
    FaultExterns.setkey_err = error.InvalidKey;
    FaultExterns.ctr_err = null;
    try std.testing.expect(!Adapter.aes128Ctr(&key, &iv, &in4, &out4));
    try std.testing.expectEqual(@as(u32, 1), FaultExterns.free_calls);

    // AES crypt failure still frees context.
    FaultExterns.setkey_err = null;
    FaultExterns.ctr_err = error.CryptFailed;
    try std.testing.expect(!Adapter.aes128Ctr(&key, &iv, &in4, &out4));
    try std.testing.expectEqual(@as(u32, 2), FaultExterns.free_calls);

    // SHA-256 handles empty slice and maps errors cleanly.
    var digest: [32]u8 = @splat(0);
    FaultExterns.sha_err = null;
    try std.testing.expect(Adapter.sha256(&.{}, &digest));
    try std.testing.expectEqual(@as(usize, 0), FaultExterns.last_sha_len);
    FaultExterns.sha_err = error.HwFailed;
    try std.testing.expect(!Adapter.sha256(&in4, &digest));
}

test "alignment guards reject misaligned provider/slot/trailer and safely zeroize unaligned slot" {
    var raw_prov: [64]u8 align(8) = @splat(0xAA);
    var raw_slot: [@sizeOf(EncKeySlot) + 4]u8 align(8) = @splat(0xCC);
    var aligned_slot: EncKeySlot = .{};

    // Misaligned provider pointer fails closed without @alignCast UB.
    const bad_prov: *const anyopaque = @ptrCast(&raw_prov[1]);
    try std.testing.expectEqual(Err.invalid_arg, ra8_dfu_enc_key_load(bad_prov, 0, &aligned_slot));

    // Misaligned out_slot pointer fails closed without @alignCast UB.
    const bad_slot: *align(1) EncKeySlot = @ptrCast(&raw_slot[1]);
    try std.testing.expectEqual(Err.invalid_arg, ra8_dfu_enc_key_load(null, 0, bad_slot));

    // Misaligned slot passed to zeroize still scrubs all @sizeOf(EncKeySlot) bytes safely.
    ra8_dfu_enc_key_zeroize(bad_slot);
    try std.testing.expect(std.mem.allEqual(u8, raw_slot[1 .. 1 + @sizeOf(EncKeySlot)], 0x00));
    try std.testing.expectEqual(@as(u8, 0xCC), raw_slot[0]);

    // Misaligned trailer fails closed on verify and returns version 0.
    var raw_trailer: [128]u8 align(8) = @splat(0x55);
    const bad_trailer: *const anyopaque = @ptrCast(&raw_trailer[1]);
    try std.testing.expectEqual(Err.validation_failed, ra8_rot_verify_image(&raw_prov, 16, bad_trailer));
    try std.testing.expectEqual(@as(u32, 0), ra8_rot_trailer_image_version(bad_trailer));

    // Misaligned envelope offset returns null.
    try std.testing.expectEqual(@as(?*const dec.Envelope, null), ra8_dfu_enc_envelope_after(&raw_prov[1], 16));
}

test "ActiveCrypto fails closed on null vtable callbacks and copy_and_verify zeroes version on fault" {
    const saved = registered_crypto;
    defer registered_crypto = saved;

    registered_crypto = .{ .ecdh_p256 = null, .aes128_ctr = null, .sha256 = null };
    const scalar: [32]u8 = @splat(1);
    const pubkey: [65]u8 = @splat(0x04);
    var shared: [32]u8 = @splat(0);
    try std.testing.expectEqual(ActiveCrypto.EcdhStatus.fault, ActiveCrypto.ecdhP256(&scalar, &pubkey, &shared));

    const key: [16]u8 = @splat(0x11);
    const iv: [16]u8 = @splat(0x22);
    const in4: [4]u8 = @splat(0x33);
    var out4: [4]u8 = @splat(0);
    try std.testing.expect(!ActiveCrypto.aes128Ctr(&key, &iv, &in4, &out4));

    var digest: [32]u8 = @splat(0);
    try std.testing.expect(!ActiveCrypto.sha256(&in4, &digest));

    var version: u32 = 0xDEAD_BEEF;
    try std.testing.expectEqual(Err.null_ptr, ra8_dfu_decrypt_copy_and_verify(null, 16, &out4, 16, null, &version));
    try std.testing.expectEqual(@as(u32, 0), version);
}
