//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the RSIP protected-mode session API (RA8FW-789).
//! Rules live in internal/rsip_protected.zig; the engine lives in rsip.zig.

const std = @import("std");
const common = @import("hal_common.zig");
const rsip = @import("internal/rsip.zig");
const hw_rsip = @import("hw_rsip.zig");
const p = @import("internal/rsip_protected.zig");

const tag = "RSIP_P";
const ok = p.ok;

const Handle = rsip.Handle;

comptime {
    std.debug.assert(@sizeOf(Handle) == 1048);
}

pub const aes_handle_slot = common.SharedVar(Handle, "__ra8_hal_rsip_protected_aes_handle", .{});
pub const aes_iv_slot = common.SharedVar([p.iv_bytes]u8, "__ra8_hal_rsip_protected_aes_iv", @splat(0));
pub const aes_iv_set_slot = common.SharedVar(bool, "__ra8_hal_rsip_protected_aes_iv_set", false);
pub const aes_mode_slot = common.SharedVar(u8, "__ra8_hal_rsip_protected_aes_mode", 0);
pub const aes_active_slot = common.SharedVar(bool, "__ra8_hal_rsip_protected_aes_active", false);

/// RA8_CHECK_NULL_PTR: log the message and return null_ptr.
fn nullCheck(ptr: anytype, message: [:0]const u8) ?u16 {
    if (ptr != null) return null;
    common.logError(tag, message);
    return p.err_null_ptr;
}

fn aesInstall(raw: [*]const u8, bits: u16, out: *Handle) u16 {
    return switch (bits) {
        128 => hw_rsip.aes128InstallPlain(raw, out),
        192 => hw_rsip.aes192InstallPlain(raw, out),
        256 => hw_rsip.aes256InstallPlain(raw, out),
        else => p.err_invalid_arg,
    };
}

fn sessionIv(iv: ?[*]const u8) void {
    aes_iv_set_slot.ptr().* = iv != null;
    if (iv) |src| {
        @memcpy(&aes_iv_slot.ptr().*, src[0..p.iv_bytes]);
    } else {
        p.scrub(&aes_iv_slot.ptr().*);
    }
}

pub fn ra8_rsip_protected_aes_init(wrapped_key: ?[*]const u8, key_bits: u16, mode: u8, iv: ?[*]const u8) u16 {
    if (nullCheck(wrapped_key, "p_aes_init: wrapped_key")) |e| return e;
    const wk = wrapped_key.?;
    const rc = hw_rsip.keyValidate(wk, p.type_aes);
    if (rc != ok) return rc;
    var raw: [p.aes_max_bytes]u8 = @splat(0);
    const n = p.keyBytes(key_bits) orelse return p.err_invalid_arg;
    @memcpy(raw[0..n], wk[p.off_payload..][0..n]);
    var handle: Handle = .{};
    defer p.scrub(std.mem.asBytes(&handle));
    const irc = aesInstall(&raw, key_bits, &handle);
    p.scrub(raw[0..n]);
    if (irc != ok) return irc;
    aes_handle_slot.ptr().* = handle;
    aes_mode_slot.ptr().* = mode;
    sessionIv(iv);
    aes_active_slot.ptr().* = true;
    return ok;
}

fn cipher(dir: u8, in: [*]const u8, out: [*]u8, len: u32) u16 {
    const iv: ?[*]const u8 = if (aes_iv_set_slot.ptr().*) &aes_iv_slot.ptr().* else null;
    return hw_rsip.aesCipher(&aes_handle_slot.ptr().*, aes_mode_slot.ptr().*, dir, iv, in, out, len);
}

pub fn ra8_rsip_protected_aes_encrypt(plaintext: ?[*]const u8, ciphertext: ?[*]u8, len: u32) u16 {
    if (!aes_active_slot.ptr().*) return p.err_invalid_state;
    if (nullCheck(plaintext, "p_aes_encrypt: plaintext")) |e| return e;
    if (nullCheck(ciphertext, "p_aes_encrypt: ciphertext")) |e| return e;
    return cipher(p.dir_encrypt, plaintext.?, ciphertext.?, len);
}

pub fn ra8_rsip_protected_aes_decrypt(ciphertext: ?[*]const u8, plaintext: ?[*]u8, len: u32) u16 {
    if (!aes_active_slot.ptr().*) return p.err_invalid_state;
    if (nullCheck(ciphertext, "p_aes_decrypt: ciphertext")) |e| return e;
    if (nullCheck(plaintext, "p_aes_decrypt: plaintext")) |e| return e;
    return cipher(p.dir_decrypt, ciphertext.?, plaintext.?, len);
}

pub fn ra8_rsip_protected_aes_finish() u16 {
    if (!aes_active_slot.ptr().*) return p.err_invalid_state;
    p.scrub(std.mem.asBytes(&aes_handle_slot.ptr().*));
    p.scrub(&aes_iv_slot.ptr().*);
    aes_iv_set_slot.ptr().* = false;
    aes_active_slot.ptr().* = false;
    return ok;
}

fn rsaValidate(wrapped: [*]const u8) u16 {
    if (hw_rsip.keyValidate(wrapped, p.type_rsa_pub) == ok) return ok;
    return hw_rsip.keyValidate(wrapped, p.type_rsa_priv);
}

fn rsaInstall(wrapped: [*]const u8, size: u16, mod_bytes: u32, out: *Handle) u16 {
    var modulus: [p.wrapped_max_payload]u8 = @splat(0);
    @memcpy(modulus[0..mod_bytes], wrapped[p.off_payload..][0..mod_bytes]);
    const iv: [p.iv_bytes]u8 = @splat(0);
    const rc = hw_rsip.oemInstall(p.installCmd(size), &iv, &modulus, mod_bytes, out);
    p.scrub(modulus[0..mod_bytes]);
    return rc;
}

pub fn ra8_rsip_protected_rsa_decrypt(wrapped_priv: ?[*]const u8, size: u16, ciphertext: ?[*]const u8, ciphertext_len: u32, plaintext_out: ?[*]u8, plaintext_cap: u32) u16 {
    if (nullCheck(wrapped_priv, "p_rsa_decrypt: wrapped_priv")) |e| return e;
    if (nullCheck(ciphertext, "p_rsa_decrypt: ciphertext")) |e| return e;
    if (nullCheck(plaintext_out, "p_rsa_decrypt: plaintext_out")) |e| return e;
    const rc = rsaValidate(wrapped_priv.?);
    if (rc != ok) return rc;
    const mod_bytes = p.modBytes(size) orelse return p.err_invalid_arg;
    if (plaintext_cap < mod_bytes or ciphertext_len > mod_bytes) return p.err_invalid_arg;
    var handle: Handle = .{};
    defer p.scrub(std.mem.asBytes(&handle));
    const irc = rsaInstall(wrapped_priv.?, size, mod_bytes, &handle);
    if (irc != ok) return irc;
    return hw_rsip.rsaSign(&handle, size, ciphertext.?, ciphertext_len, plaintext_out.?);
}

pub fn ra8_rsip_protected_ecdsa_sign(wrapped_priv: ?[*]const u8, curve: u8, hash: ?[*]const u8, hash_len: u32, sig_out: ?[*]u8) u16 {
    if (nullCheck(wrapped_priv, "p_ecdsa_sign: wrapped_priv")) |e| return e;
    if (nullCheck(hash, "p_ecdsa_sign: hash")) |e| return e;
    if (nullCheck(sig_out, "p_ecdsa_sign: sig_out")) |e| return e;
    const wp = wrapped_priv.?;
    const rc = hw_rsip.keyValidate(wp, p.type_ecc_priv);
    if (rc != ok) return rc;
    const params = p.eccParams(curve) orelse return p.err_invalid_arg;
    var handle: Handle = .{ .alg = params.alg, .body_words = params.priv_bytes / 4 };
    const body = std.mem.asBytes(&handle.body)[0..params.priv_bytes];
    @memcpy(body, wp[p.off_payload..][0..params.priv_bytes]);
    const src = hw_rsip.ecdsaSign(&handle, curve, hash.?, hash_len, sig_out.?);
    p.scrub(body);
    return src;
}
