//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/secrets/dfu_enc_key_provision.py: generate/load NIST P-256
//! device DFU decryption key, emit 64-byte CRC32-sealed Extra-MRAM OTP record,
//! Intel HEX targeting 0x02E076A0, opt-in C dev header, and verify-record.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const record_magic: u32 = 0x5238444B; // "R8DK"
pub const record_version: u32 = 1;
pub const flag_ecies_p256: u32 = 0x00000001;
pub const flag_dev_only: u32 = 0x80000000;
pub const flag_valid_mask: u32 = flag_ecies_p256 | flag_dev_only;
pub const privkey_bytes: usize = 32;
pub const pubkey_bytes: usize = 65;
pub const fingerprint_bytes: usize = 12;
pub const record_crc_span: usize = 60;
pub const record_bytes: usize = 64;
pub const extra_mram_addr: u32 = 0x02E076A0;

const p256_order_be = [32]u8{
    0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xbc, 0xe6, 0xfa, 0xad, 0xa7, 0x17, 0x9e, 0x84,
    0xf3, 0xb9, 0xca, 0xc2, 0xfc, 0x63, 0x25, 0x51,
};

pub fn validateP256Scalar(scalar: []const u8) bool {
    if (scalar.len != privkey_bytes) return false;
    var all_zero = true;
    var all_ff = true;
    for (scalar) |b| {
        if (b != 0) all_zero = false;
        if (b != 0xff) all_ff = false;
    }
    if (all_zero or all_ff) return false;
    return std.mem.order(u8, scalar, &p256_order_be) == .lt;
}

pub fn pubkeyFingerprint(pubkey65: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(pubkey65, &out, .{});
    return out;
}

pub fn buildOtpRecord(scalar32: []const u8, pubkey65: []const u8, key_id: u32, dev_only: bool) ![record_bytes]u8 {
    if (!validateP256Scalar(scalar32)) return error.InvalidP256Scalar;
    if (pubkey65.len != pubkey_bytes or pubkey65[0] != 0x04) return error.InvalidPubkey;
    const fp = pubkeyFingerprint(pubkey65);
    var rec: [record_bytes]u8 = @splat(0);
    const flags: u32 = flag_ecies_p256 | (if (dev_only) flag_dev_only else 0);
    std.mem.writeInt(u32, rec[0..4], record_magic, .little);
    std.mem.writeInt(u32, rec[4..8], record_version, .little);
    std.mem.writeInt(u32, rec[8..12], flags, .little);
    std.mem.writeInt(u32, rec[12..16], key_id, .little);
    @memcpy(rec[16..48], scalar32);
    @memcpy(rec[48..60], fp[0..fingerprint_bytes]);
    const crc = std.hash.Crc32.hash(rec[0..record_crc_span]);
    std.mem.writeInt(u32, rec[60..64], crc, .little);
    return rec;
}

pub const VerifiedRecord = struct {
    magic: u32,
    version: u32,
    flags: u32,
    key_id: u32,
    crc32: u32,
    fp12: [fingerprint_bytes]u8,
};

pub fn verifyOtpRecord(record: []const u8, expected_pubkey65: ?[]const u8) !VerifiedRecord {
    if (record.len != record_bytes) return error.InvalidRecordLength;
    var all_ff = true;
    var all_zero = true;
    for (record) |b| {
        if (b != 0xff) all_ff = false;
        if (b != 0x00) all_zero = false;
    }
    if (all_ff or all_zero) return error.BlankRecord;
    const magic = std.mem.readInt(u32, record[0..4], .little);
    const version = std.mem.readInt(u32, record[4..8], .little);
    const flags = std.mem.readInt(u32, record[8..12], .little);
    const key_id = std.mem.readInt(u32, record[12..16], .little);
    if (magic != record_magic) return error.InvalidMagic;
    if (version != record_version) return error.InvalidVersion;
    if ((flags & ~flag_valid_mask) != 0 or (flags & flag_ecies_p256) == 0) return error.InvalidFlags;
    const stored_crc = std.mem.readInt(u32, record[60..64], .little);
    const computed_crc = std.hash.Crc32.hash(record[0..record_crc_span]);
    if (stored_crc != computed_crc) return error.CrcMismatch;
    if (!validateP256Scalar(record[16..48])) return error.InvalidP256Scalar;
    var fp12: [fingerprint_bytes]u8 = undefined;
    @memcpy(&fp12, record[48..60]);
    if (expected_pubkey65) |pub_bytes| {
        const want = pubkeyFingerprint(pub_bytes);
        if (!std.mem.eql(u8, &fp12, want[0..fingerprint_bytes])) return error.FingerprintMismatch;
    }
    return .{
        .magic = magic,
        .version = version,
        .flags = flags,
        .key_id = key_id,
        .crc32 = stored_crc,
        .fp12 = fp12,
    };
}

pub fn renderIhex(alloc: std.mem.Allocator, data: []const u8, base_addr: u32) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var cur_hi: u16 = @truncate(base_addr >> 16);
    const init_ela = [_]u8{ 2, 0, 0, 4, @intCast((cur_hi >> 8) & 0xFF), @intCast(cur_hi & 0xFF) };
    try appendHexRecord(alloc, &out, &init_ela);

    var off: usize = 0;
    while (off < data.len) {
        const off_u32 = std.math.cast(u32, off) orelse return error.AddressOverflow;
        const abs_addr = std.math.add(u32, base_addr, off_u32) catch return error.AddressOverflow;
        const hi: u16 = @truncate(abs_addr >> 16);
        if (hi != cur_hi) {
            cur_hi = hi;
            const ela = [_]u8{ 2, 0, 0, 4, @intCast((cur_hi >> 8) & 0xFF), @intCast(cur_hi & 0xFF) };
            try appendHexRecord(alloc, &out, &ela);
        }
        const addr: u16 = @truncate(abs_addr);
        const until_boundary: usize = @as(usize, 0x10000) - @as(usize, addr);
        const take: usize = @min(@min(data.len - off, @as(usize, 16)), until_boundary);
        const chunk = data[off .. off + take];
        var buf: [20]u8 = undefined;
        buf[0] = @intCast(chunk.len);
        buf[1] = @intCast((addr >> 8) & 0xFF);
        buf[2] = @intCast(addr & 0xFF);
        buf[3] = 0;
        @memcpy(buf[4 .. 4 + chunk.len], chunk);
        try appendHexRecord(alloc, &out, buf[0 .. 4 + chunk.len]);
        off += take;
    }
    try out.appendSlice(alloc, ":00000001FF\n");
    return out.toOwnedSlice(alloc);
}

fn appendHexRecord(alloc: std.mem.Allocator, out: *std.ArrayList(u8), rec: []const u8) !void {
    try out.append(alloc, ':');
    var sum: u32 = 0;
    for (rec) |b| {
        sum +%= b;
        try out.appendSlice(alloc, &std.fmt.bytesToHex(&[_]u8{b}, .upper));
    }
    const csum: u8 = @intCast((0 -% sum) & 0xFF);
    try out.appendSlice(alloc, &std.fmt.bytesToHex(&[_]u8{csum}, .upper));
    try out.append(alloc, '\n');
}

pub fn renderDevCHeader(alloc: std.mem.Allocator, rec: []const u8, pubkey_sha256: [32]u8) ![]u8 {
    const info = try verifyOtpRecord(rec, null);
    const fp_hex = std.fmt.bytesToHex(&pubkey_sha256, .lower);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    try out.appendSlice(alloc, try std.fmt.allocPrint(alloc,
        \\/* DEVELOPMENT BENCH KEY ONLY -- DO NOT COMMIT TO GIT OR SHIP IN PRODUCTION.
        \\ * Public-key SHA-256 fingerprint: {s}
        \\ */
        \\#pragma once
        \\
        \\#ifdef RA8_PRODUCTION_BUILD
        \\#error "Development DFU decryption key header must never be included in production"
        \\#endif
        \\
        \\#ifdef RA8_DFU_ENC_DEV_KEY_OPT_IN
        \\#include "ra8_dfu_enc_key.h"
        \\
        \\static const ra8_dfu_enc_key_record_t k_ra8_dfu_enc_dev_key_record = {{
        \\  .magic   = 0x{X:0>8}U,
        \\  .version = 0x{X:0>8}U,
        \\  .flags   = 0x{X:0>8}U,
        \\  .key_id  = 0x{X:0>8}U,
        \\  .priv_scalar = {{
        \\
    , .{ &fp_hex, info.magic, info.version, info.flags, info.key_id }));
    var i: usize = 16;
    while (i < 48) : (i += 8) {
        try out.appendSlice(alloc, "   ");
        for (rec[i .. i + 8]) |b| {
            try out.appendSlice(alloc, try std.fmt.allocPrint(alloc, " 0x{X:0>2}U,", .{b}));
        }
        try out.append(alloc, '\n');
    }
    try out.appendSlice(alloc, "  },\n  .pub_fingerprint = {\n   ");
    for (rec[48..60]) |b| {
        try out.appendSlice(alloc, try std.fmt.allocPrint(alloc, " 0x{X:0>2}U,", .{b}));
    }
    try out.appendSlice(alloc, try std.fmt.allocPrint(alloc,
        \\
        \\  }},
        \\  .crc32 = 0x{X:0>8}U,
        \\}};
        \\#endif /* RA8_DFU_ENC_DEV_KEY_OPT_IN */
        \\
    , .{info.crc32}));
    return out.toOwnedSlice(alloc);
}

fn parseHexDigit(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return null;
}

fn parseHexFieldBytes(alloc: std.mem.Allocator, text: []const u8, label: []const u8) ![]u8 {
    const idx = std.mem.indexOf(u8, text, label) orelse return error.MissingKeyField;
    var cur = idx + label.len;
    var bytes: std.ArrayList(u8) = .empty;
    var hi: ?u8 = null;
    while (cur < text.len) : (cur += 1) {
        const ch = text[cur];
        if (ch == ' ' or ch == '\n' or ch == '\r' or ch == '\t' or ch == ':') continue;
        if (parseHexDigit(ch)) |d| {
            if (hi) |h| {
                try bytes.append(alloc, (h << 4) | d);
                hi = null;
            } else {
                hi = d;
            }
        } else break;
    }
    return bytes.toOwnedSlice(alloc);
}

fn extractKeyMaterial(alloc: std.mem.Allocator, io: std.Io, secret_pem: []const u8) !struct { scalar: [32]u8, pubkey: [65]u8 } {
    const res = try fs_util.runCmd(alloc, io, &.{ "openssl", "ec", "-in", secret_pem, "-text", "-noout" }, null);
    if (res.term != .exited or res.term.exited != 0) return error.OpenSslFailed;
    const secret_raw = try parseHexFieldBytes(alloc, res.stdout, "priv:");
    defer std.crypto.secureZero(u8, secret_raw);
    const pub_raw = try parseHexFieldBytes(alloc, res.stdout, "pub:");
    if (pub_raw.len != pubkey_bytes or pub_raw[0] != 0x04) return error.InvalidPubkey;
    var trimmed_priv = secret_raw;
    while (trimmed_priv.len > privkey_bytes and trimmed_priv[0] == 0) {
        trimmed_priv = trimmed_priv[1..];
    }
    var scalar: [32]u8 = @splat(0);
    if (trimmed_priv.len == 0 or trimmed_priv.len > privkey_bytes) return error.InvalidP256Scalar;
    @memcpy(scalar[privkey_bytes - trimmed_priv.len ..], trimmed_priv);
    if (!validateP256Scalar(&scalar)) {
        std.crypto.secureZero(u8, &scalar);
        return error.InvalidP256Scalar;
    }
    var pubkey: [65]u8 = undefined;
    @memcpy(&pubkey, pub_raw);
    return .{ .scalar = scalar, .pubkey = pubkey };
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    if (args.len == 0 or std.mem.eql(u8, args[0], "--selftest") or std.mem.eql(u8, args[0], "selftest")) {
        return try runSelftest(alloc, io, stdout, stderr);
    }
    const sub = args[0];
    const rest = args[1..];
    if (std.mem.eql(u8, sub, "verify-record")) {
        var otp_bin: ?[]const u8 = null;
        var pub_bin: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            if (std.mem.eql(u8, rest[i], "--otp-bin") and i + 1 < rest.len) {
                i += 1;
                otp_bin = rest[i];
            } else if (std.mem.eql(u8, rest[i], "--pubkey-bin") and i + 1 < rest.len) {
                i += 1;
                pub_bin = rest[i];
            }
        }
        const otp_path = otp_bin orelse {
            try stderr.writeAll("dfu-enc-key verify-record: --otp-bin required\n");
            try stderr.flush();
            return 2;
        };
        const rec = try fs_util.readFileAlloc(alloc, io, otp_path, 1024);
        const pub_opt: ?[]const u8 = if (pub_bin) |pb| try fs_util.readFileAlloc(alloc, io, pb, 1024) else null;
        const info = verifyOtpRecord(rec, pub_opt) catch |e| {
            try stderr.print("dfu-enc-key verify-record failed: {s}\n", .{@errorName(e)});
            try stderr.flush();
            return 1;
        };
        const fp_hex = std.fmt.bytesToHex(&info.fp12, .lower);
        try stdout.print("valid OTP record: key_id={d} flags=0x{X:0>8} fp12={s} crc32=0x{X:0>8}\n", .{ info.key_id, info.flags, &fp_hex, info.crc32 });
        try stdout.flush();
        return 0;
    }

    if (std.mem.eql(u8, sub, "provision")) {
        var secret_pem: ?[]const u8 = null;
        var existing_pem: ?[]const u8 = null;
        var pub_pem: ?[]const u8 = null;
        var pub_bin: ?[]const u8 = null;
        var otp_bin: ?[]const u8 = null;
        var otp_hex: ?[]const u8 = null;
        var dev_hdr: ?[]const u8 = null;
        var key_id: u32 = 1;
        var dev_only = false;
        var otp_addr: u32 = extra_mram_addr;
        var force = false;

        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            const a = rest[i];
            if (std.mem.eql(u8, a, "--priv-pem") and i + 1 < rest.len) {
                i += 1;
                secret_pem = rest[i];
            } else if (std.mem.eql(u8, a, "--existing-priv-pem") and i + 1 < rest.len) {
                i += 1;
                existing_pem = rest[i];
            } else if (std.mem.eql(u8, a, "--pubkey-pem") and i + 1 < rest.len) {
                i += 1;
                pub_pem = rest[i];
            } else if (std.mem.eql(u8, a, "--pubkey-bin") and i + 1 < rest.len) {
                i += 1;
                pub_bin = rest[i];
            } else if (std.mem.eql(u8, a, "--otp-bin") and i + 1 < rest.len) {
                i += 1;
                otp_bin = rest[i];
            } else if (std.mem.eql(u8, a, "--otp-hex") and i + 1 < rest.len) {
                i += 1;
                otp_hex = rest[i];
            } else if (std.mem.eql(u8, a, "--dev-key-c") and i + 1 < rest.len) {
                i += 1;
                dev_hdr = rest[i];
            } else if (std.mem.eql(u8, a, "--key-id") and i + 1 < rest.len) {
                i += 1;
                key_id = try std.fmt.parseInt(u32, rest[i], 0);
            } else if (std.mem.eql(u8, a, "--otp-addr") and i + 1 < rest.len) {
                i += 1;
                otp_addr = try std.fmt.parseInt(u32, rest[i], 0);
            } else if (std.mem.eql(u8, a, "--dev-key")) {
                dev_only = true;
            } else if (std.mem.eql(u8, a, "--force")) {
                force = true;
            }
        }
        if (existing_pem != null and secret_pem != null) {
            try stderr.writeAll("dfu-enc-key provision: --priv-pem and --existing-priv-pem are mutually exclusive\n");
            try stderr.flush();
            return 2;
        }
        const active_pem = existing_pem orelse secret_pem orelse {
            try stderr.writeAll("dfu-enc-key provision: --priv-pem or --existing-priv-pem required\n");
            try stderr.flush();
            return 2;
        };
        if (existing_pem == null) {
            const gen = try fs_util.runCmd(alloc, io, &.{ "openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout" }, null);
            if (gen.term != .exited or gen.term.exited != 0) return 1;
            try fs_util.writeSecretFile(io, active_pem, gen.stdout, force);
        }
        var km = try extractKeyMaterial(alloc, io, active_pem);
        defer std.crypto.secureZero(u8, &km.scalar);
        const rec = try buildOtpRecord(&km.scalar, &km.pubkey, key_id, dev_only);
        if (pub_pem) |pp| {
            const pub_res = try fs_util.runCmd(alloc, io, &.{ "openssl", "ec", "-in", active_pem, "-pubout" }, null);
            if (pub_res.term != .exited or pub_res.term.exited != 0) return 1;
            try fs_util.writePublicFile(io, pp, pub_res.stdout);
        }
        if (pub_bin) |pb| try fs_util.writePublicFile(io, pb, &km.pubkey);
        if (otp_bin) |ob| try fs_util.writeSecretFile(io, ob, &rec, force);
        if (otp_hex) |oh| {
            const hex_txt = try renderIhex(alloc, &rec, otp_addr);
            try fs_util.writeSecretFile(io, oh, hex_txt, force);
        }
        if (dev_hdr) |dh| {
            const dev_rec = try buildOtpRecord(&km.scalar, &km.pubkey, key_id, true);
            const hdr_txt = try renderDevCHeader(alloc, &dev_rec, pubkeyFingerprint(&km.pubkey));
            try fs_util.writeSecretFile(io, dh, hdr_txt, force);
        }
        try stdout.writeAll("dfu-enc-key: provisioned cleanly.\n");
        try stdout.flush();
        return 0;
    }

    try stderr.print("dfu-enc-key: unknown subcommand '{s}'\n", .{sub});
    try stderr.flush();
    return 2;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    _ = io;
    var scalar: [32]u8 = @splat(0x11);
    scalar[31] = 0x22;
    var pubkey: [65]u8 = @splat(0x33);
    pubkey[0] = 0x04;
    const rec = try buildOtpRecord(&scalar, &pubkey, 7, false);
    const info = try verifyOtpRecord(&rec, &pubkey);
    if (info.key_id != 7 or info.flags != flag_ecies_p256) {
        try stderr.writeAll("FAIL dfu-enc-key selftest: record round-trip mismatch\n");
        try stderr.flush();
        return 1;
    }
    const ihex = try renderIhex(alloc, &rec, extra_mram_addr);
    if (!std.mem.startsWith(u8, ihex, ":0200000402E018\n") or
        std.mem.indexOf(u8, ihex, "\n:1076A000") == null or
        !std.mem.endsWith(u8, ihex, ":00000001FF\n"))
    {
        try stderr.writeAll("FAIL dfu-enc-key selftest: Intel HEX format mismatch\n");
        try stderr.flush();
        return 1;
    }
    const cross_hex = try renderIhex(alloc, &[_]u8{ 0xAA, 0xBB, 0xCC, 0xDD }, 0x0001_FFFE);
    if (!std.mem.startsWith(u8, cross_hex, ":020000040001F9\n") or
        std.mem.indexOf(u8, cross_hex, "\n:02FFFE00AABB") == null or
        std.mem.indexOf(u8, cross_hex, "\n:020000040002F8\n:02000000CCDD") == null)
    {
        try stderr.writeAll("FAIL dfu-enc-key selftest: 64KiB boundary IHEX split mismatch\n");
        try stderr.flush();
        return 1;
    }
    const hdr = try renderDevCHeader(alloc, &rec, pubkeyFingerprint(&pubkey));
    if (std.mem.indexOf(u8, hdr, "RA8_DFU_ENC_DEV_KEY_OPT_IN") == null) {
        try stderr.writeAll("FAIL dfu-enc-key selftest: C header guard missing\n");
        try stderr.flush();
        return 1;
    }
    try stdout.writeAll("ra8_ci_tools dfu-enc-key --selftest: PASS (record, crc32, ihex, header)\n");
    try stdout.flush();
    return 0;
}
