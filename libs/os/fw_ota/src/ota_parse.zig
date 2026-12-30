//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig configuration validation and manifest decoding helpers for `fw_ota`.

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
    if (impl.trialIfaceConfigured(cfg.trial_wdt) and !impl.trialIfaceComplete(cfg.trial_wdt)) {
        return impl.err.invalid_arg;
    }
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

const abi = @This();

fn resetLog() void {
    abi.setErrorLogHook(&stubEmitError);
    stubReset();
}

fn loggedTag() [:0]const u8 {
    return stubTag();
}

fn loggedMessage() [:0]const u8 {
    return stubMessage();
}

const ok: u16 = 0;
const invalid_arg: u16 = 0x103;
const invalid_size: u16 = 0x105;
const null_ptr: u16 = 0x504;

// Stand-in callbacks: only their addresses matter to the validator.
fn netOpen(_: ?*anyopaque, _: [*:0]const u8, _: *u32) u16 {
    return ok;
}
fn netRead(_: ?*anyopaque, _: [*]u8, _: u32, _: *u32) u16 {
    return ok;
}
fn netClose(_: ?*anyopaque) u16 {
    return ok;
}
fn shaInit(_: ?*anyopaque) u16 {
    return ok;
}
fn shaUpdate(_: ?*anyopaque, _: [*]const u8, _: u32) u16 {
    return ok;
}
fn shaFinal(_: ?*anyopaque, _: [*]u8) u16 {
    return ok;
}
fn ecdsaVerify(_: ?*anyopaque, _: u32, _: [*]const u8, _: [*]const u8, _: u32) u16 {
    return ok;
}
fn flashErase(_: ?*anyopaque, _: u32, _: u32) u16 {
    return ok;
}
fn flashProgram(_: ?*anyopaque, _: u32, _: [*]const u8, _: u32) u16 {
    return ok;
}
fn flashSetStartup(_: ?*anyopaque, _: u8, _: bool) u16 {
    return ok;
}
fn flashReadback(_: ?*anyopaque, _: u32, _: [*]u8, _: u32) u16 {
    return ok;
}

fn goodCfg() impl.Cfg {
    var cfg = impl.Cfg{};
    cfg.net.open = netOpen;
    cfg.net.read = netRead;
    cfg.net.close = netClose;
    cfg.crypto.sha256_init = shaInit;
    cfg.crypto.sha256_update = shaUpdate;
    cfg.crypto.sha256_final = shaFinal;
    cfg.crypto.ecdsa_verify = ecdsaVerify;
    cfg.flash.erase = flashErase;
    cfg.flash.program = flashProgram;
    cfg.flash.set_startup = flashSetStartup;
    cfg.flash.readback = flashReadback;
    cfg.flash.bank_size_bytes = 0x1000;
    const url = "https://example.invalid/manifest.json";
    @memcpy(cfg.manifest_url[0..url.len], url);
    return cfg;
}

var stub_log_calls: usize = 0;
var stub_last_tag: [64]u8 = @splat(0);
var stub_last_message: [96]u8 = @splat(0);

fn stubKeep(buffer: []u8, text: [*:0]const u8) void {
    const span = std.mem.span(text);
    const len = @min(span.len, buffer.len - 1);
    @memcpy(buffer[0..len], span[0..len]);
    buffer[len] = 0;
}

fn stubEmitError(tag_text: [*:0]const u8, message_text: [*:0]const u8) void {
    stub_log_calls += 1;
    stubKeep(&stub_last_tag, tag_text);
    stubKeep(&stub_last_message, message_text);
}

fn stubReset() void {
    stub_log_calls = 0;
    stub_last_tag[0] = 0;
    stub_last_message[0] = 0;
}

fn stubCalls() usize {
    return stub_log_calls;
}

fn stubTag() [:0]const u8 {
    return std.mem.span(@as([*:0]const u8, @ptrCast(&stub_last_tag)));
}

fn stubMessage() [:0]const u8 {
    return std.mem.span(@as([*:0]const u8, @ptrCast(&stub_last_message)));
}

test "a fully wired configuration validates with no log line" {
    resetLog();
    var cfg = goodCfg();
    try std.testing.expectEqual(ok, abi.validateCfg(&cfg));
    try std.testing.expectEqual(@as(usize, 0), stubCalls());
}

test "a null configuration is refused first, under the fw_ota tag" {
    resetLog();
    try std.testing.expectEqual(null_ptr, abi.validateCfg(null));
    try std.testing.expectEqual(@as(usize, 1), stubCalls());
    try std.testing.expectEqualStrings("fw_ota", loggedTag());
    try std.testing.expectEqualStrings("cfg", loggedMessage());
}

test "the net block is judged before crypto and flash, in declaration order" {
    const cases = [_]struct { clear: []const u8, message: []const u8 }{
        .{ .clear = "open", .message = "net.open" },
        .{ .clear = "read", .message = "net.read" },
        .{ .clear = "close", .message = "net.close" },
    };
    inline for (cases) |case| {
        resetLog();
        var cfg = goodCfg();
        // Break one net pointer and also a later one, to prove the order.
        @field(cfg.net, case.clear) = null;
        cfg.crypto.sha256_init = null;
        cfg.flash.erase = null;
        try std.testing.expectEqual(null_ptr, abi.validateCfg(&cfg));
        try std.testing.expectEqualStrings(case.message, loggedMessage());
    }
}

test "the crypto block is judged before flash, in declaration order" {
    const cases = [_]struct { clear: []const u8, message: []const u8 }{
        .{ .clear = "sha256_init", .message = "crypto.sha256_init" },
        .{ .clear = "sha256_update", .message = "crypto.sha256_update" },
        .{ .clear = "sha256_final", .message = "crypto.sha256_final" },
        .{ .clear = "ecdsa_verify", .message = "crypto.ecdsa_verify" },
    };
    inline for (cases) |case| {
        resetLog();
        var cfg = goodCfg();
        @field(cfg.crypto, case.clear) = null;
        cfg.flash.erase = null;
        try std.testing.expectEqual(null_ptr, abi.validateCfg(&cfg));
        try std.testing.expectEqualStrings(case.message, loggedMessage());
    }
}

test "every flash callback is judged in declaration order" {
    const cases = [_]struct { clear: []const u8, message: []const u8 }{
        .{ .clear = "erase", .message = "flash.erase" },
        .{ .clear = "program", .message = "flash.program" },
        .{ .clear = "set_startup", .message = "flash.set_startup" },
        .{ .clear = "readback", .message = "flash.readback" },
    };
    inline for (cases) |case| {
        resetLog();
        var cfg = goodCfg();
        @field(cfg.flash, case.clear) = null;
        try std.testing.expectEqual(null_ptr, abi.validateCfg(&cfg));
        try std.testing.expectEqualStrings(case.message, loggedMessage());
    }
}

test "the bank size gates answer invalid_arg and emit no log line" {
    resetLog();
    var zero = goodCfg();
    zero.flash.bank_size_bytes = 0;
    try std.testing.expectEqual(invalid_arg, abi.validateCfg(&zero));
    try std.testing.expectEqual(@as(usize, 0), stubCalls());

    resetLog();
    var over = goodCfg();
    over.flash.bank_size_bytes = impl.max_image_bytes + 1;
    try std.testing.expectEqual(invalid_arg, abi.validateCfg(&over));
    try std.testing.expectEqual(@as(usize, 0), stubCalls());

    var edge = goodCfg();
    edge.flash.bank_size_bytes = impl.max_image_bytes;
    try std.testing.expectEqual(ok, abi.validateCfg(&edge));
}

test "an empty manifest URL is the last gate and answers invalid_arg silently" {
    resetLog();
    var cfg = goodCfg();
    cfg.manifest_url[0] = 0;
    try std.testing.expectEqual(invalid_arg, abi.validateCfg(&cfg));
    try std.testing.expectEqual(@as(usize, 0), stubCalls());
}

test "jsonU32 is reachable through the membrane" {
    var v: u32 = 0;
    try std.testing.expectEqual(ok, abi.jsonU32("{\"size\": 65536}", "\"size\"", &v));
    try std.testing.expectEqual(@as(u32, 65536), v);
    try std.testing.expectEqual(
        invalid_arg,
        abi.jsonU32("{\"size\": 65536}", "\"nope\"", &v),
    );
}

fn hexOf(comptime byte: u8, comptime count: usize) [count * 2]u8 {
    var out: [count * 2]u8 = undefined;
    const digits = "0123456789abcdef";
    var i: usize = 0;
    while (i < count) : (i += 1) {
        out[i * 2] = digits[byte >> 4];
        out[(i * 2) + 1] = digits[byte & 0x0F];
    }
    return out;
}

const digest_hex = hexOf(0xAB, 32);
const signature_hex = hexOf(0x5C, 70);

fn manifestJson(comptime size_text: []const u8) [:0]const u8 {
    return "{\"version\": \"2.0.1\", \"url\": \"https://example.invalid/fw.bin\", " ++
        "\"size\": " ++ size_text ++ ", \"sha256\": \"" ++ &digest_hex ++
        "\", \"signature\": \"" ++ &signature_hex ++ "\"}";
}

test "a complete manifest decodes every field" {
    var m = impl.Manifest{};
    try std.testing.expectEqual(ok, abi.manifestDecode(manifestJson("4096"), &m));
    try std.testing.expectEqualStrings("2.0.1", std.mem.sliceTo(m.version[0..], 0));
    try std.testing.expectEqualStrings(
        "https://example.invalid/fw.bin",
        std.mem.sliceTo(m.image_url[0..], 0),
    );
    try std.testing.expectEqual(@as(u32, 4096), m.image_size_bytes);
    try std.testing.expectEqual(@as(u16, 70), m.signature_len);
    for (m.image_sha256) |b| try std.testing.expectEqual(@as(u8, 0xAB), b);
    for (m.signature[0..70]) |b| try std.testing.expectEqual(@as(u8, 0x5C), b);
    // The tail past signature_len stays zeroed by the leading memset.
    for (m.signature[70..]) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "the manifest size gates keep their two different codes" {
    var m = impl.Manifest{};
    try std.testing.expectEqual(invalid_arg, abi.manifestDecode(manifestJson("0"), &m));

    var over = impl.Manifest{};
    try std.testing.expectEqual(
        invalid_size,
        abi.manifestDecode(manifestJson("524289"), &over),
    );

    var edge = impl.Manifest{};
    try std.testing.expectEqual(ok, abi.manifestDecode(manifestJson("524288"), &edge));
}

test "a manifest decode zeroes the destination before it starts" {
    var m = impl.Manifest{};
    m.signature_len = 0x7777;
    @memset(m.version[0..], 'Z');
    // No "version" key at all: the decode fails on the first field.
    try std.testing.expectEqual(
        invalid_arg,
        abi.manifestDecode("{\"url\": \"x\"}", &m),
    );
    try std.testing.expectEqual(@as(u16, 0), m.signature_len);
    for (m.version) |b| try std.testing.expectEqual(@as(u8, 0), b);
}

test "a wrong-length digest and an undecodable signature are both invalid_arg" {
    const short_digest = "{\"version\": \"1\", \"url\": \"u\", \"size\": 8, " ++
        "\"sha256\": \"abcd\", \"signature\": \"" ++ &signature_hex ++ "\"}";
    var m = impl.Manifest{};
    try std.testing.expectEqual(invalid_arg, abi.manifestDecode(short_digest, &m));

    const odd_signature = "{\"version\": \"1\", \"url\": \"u\", \"size\": 8, " ++
        "\"sha256\": \"" ++ &digest_hex ++ "\", \"signature\": \"abc\"}";
    var n = impl.Manifest{};
    try std.testing.expectEqual(invalid_arg, abi.manifestDecode(odd_signature, &n));
}
