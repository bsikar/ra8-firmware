//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig configuration validation and manifest decoding helpers for `fw_ota`.

const std = @import("std");
const impl = @import("internal/root.zig");

pub const internal = impl;

const fw_core = @import("fw_core");

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var error_log_hook: ?ErrorLogFn = null;

pub fn setErrorLogHook(hook: ?ErrorLogFn) void {
    error_log_hook = hook;
}

fn emitError(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    fw_core.log.emitError(tag_str, message);
}
const tag = "fw_ota";

fn refuseNull(message: [:0]const u8) u16 {
    emitError(tag, message.ptr);
    return impl.err.null_ptr;
}

pub fn charInRange(c: u8, lo: u8, hi: u8) bool {
    return impl.charInRange(c, lo, hi);
}

pub fn downloadStateInvalid(state_idle_val: u32, state_downloading_val: u32, state_val: u32) bool {
    return impl.downloadStateInvalid(state_idle_val, state_downloading_val, state_val);
}

fn validateNet(cfg: *const impl.Cfg) u16 {
    if (cfg.net.open == null) return refuseNull("net.open");
    if (cfg.net.read == null) return refuseNull("net.read");
    if (cfg.net.close == null) return refuseNull("net.close");
    return impl.err.ok;
}

fn validateCrypto(cfg: *const impl.Cfg) u16 {
    if (cfg.crypto.sha256_init == null) return refuseNull("crypto.sha256_init");
    if (cfg.crypto.sha256_update == null) return refuseNull("crypto.sha256_update");
    if (cfg.crypto.sha256_final == null) return refuseNull("crypto.sha256_final");
    if (cfg.crypto.ecdsa_verify == null) return refuseNull("crypto.ecdsa_verify");
    return impl.err.ok;
}

fn validateFlash(cfg: *const impl.Cfg) u16 {
    if (cfg.flash.erase == null) return refuseNull("flash.erase");
    if (cfg.flash.program == null) return refuseNull("flash.program");
    if (cfg.flash.set_startup == null) return refuseNull("flash.set_startup");
    if (cfg.flash.readback == null) return refuseNull("flash.readback");
    return impl.bankSizeStatus(cfg.flash.bank_size_bytes);
}

pub fn validateCfg(cfg_or_null: ?*const impl.Cfg) u16 {
    const cfg = cfg_or_null orelse return refuseNull("cfg");

    const net_status = validateNet(cfg);
    if (net_status != impl.err.ok) return net_status;

    const crypto_status = validateCrypto(cfg);
    if (crypto_status != impl.err.ok) return crypto_status;

    const flash_status = validateFlash(cfg);
    if (flash_status != impl.err.ok) return flash_status;

    if (impl.manifestUrlEmpty(cfg.manifest_url[0])) return impl.err.invalid_arg;
    return impl.err.ok;
}

pub fn jsonU32(json: []const u8, key: []const u8, out_v: *u32) u16 {
    return impl.jsonU32(json, key, out_v);
}

fn decodeCrypto(json: []const u8, out: *impl.Manifest) u16 {
    var hex: [impl.hex_buf_bytes]u8 = undefined;

    const digest_status = impl.jsonStr(json, "\"sha256\"", hex[0..]);
    if (digest_status != impl.err.ok) return digest_status;
    const decoded_digest = impl.hexDecode(hex[0..], out.image_sha256[0..]);
    if (decoded_digest != impl.sha256_bytes) return impl.err.invalid_arg;

    const signature_status = impl.jsonStr(json, "\"signature\"", hex[0..]);
    if (signature_status != impl.err.ok) return signature_status;
    const decoded_signature = impl.hexDecode(hex[0..], out.signature[0..]);
    if (decoded_signature == 0) return impl.err.invalid_arg;

    out.signature_len = @intCast(decoded_signature);
    return impl.err.ok;
}

pub fn manifestDecode(json: []const u8, out: *impl.Manifest) u16 {
    out.* = .{};

    const version_status = impl.jsonStr(json, "\"version\"", out.version[0..]);
    if (version_status != impl.err.ok) return version_status;

    const url_status = impl.jsonStr(json, "\"url\"", out.image_url[0..]);
    if (url_status != impl.err.ok) return url_status;

    const size_status = impl.jsonU32(json, "\"size\"", &out.image_size_bytes);
    if (size_status != impl.err.ok) return size_status;

    const bound_status = impl.manifestSizeStatus(out.image_size_bytes);
    if (bound_status != impl.err.ok) return bound_status;

    return decodeCrypto(json, out);
}

test "charInRange and downloadStateInvalid preserve MC/DC semantics" {
    try std.testing.expect(charInRange('c', 'a', 'f'));
    try std.testing.expect(!charInRange('g', 'a', 'f'));
    try std.testing.expect(!charInRange('A', 'a', 'f'));

    try std.testing.expect(!downloadStateInvalid(0, 1, 0));
    try std.testing.expect(!downloadStateInvalid(0, 1, 1));
    try std.testing.expect(downloadStateInvalid(0, 1, 2));
}
