//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap PDF Standard Security Handler (RA8FW-1763):
//! Supports RC4-40/128 (V=1/2/4), AES-128-CBC (V=4/R=4), and AES-256-CBC
//! (V=5/R=5 PDF 1.7 Ext 3 & V=5/R=6 PDF 2.0 Algorithm 2.B) for empty and
//! user passwords.

const std = @import("std");
const types = @import("types.zig");
const lexer = @import("lexer.zig");

const PdfError = types.PdfError;
const Md5 = std.crypto.hash.Md5;
const Sha256 = std.crypto.hash.sha2.Sha256;
const Sha384 = std.crypto.hash.sha2.Sha384;
const Sha512 = std.crypto.hash.sha2.Sha512;
const Aes128 = std.crypto.core.aes.Aes128;
const Aes256 = std.crypto.core.aes.Aes256;

pub const pdf_padding = [32]u8{
    0x28, 0xBF, 0x4E, 0x5E, 0x4E, 0x75, 0x8A, 0x41,
    0x64, 0x00, 0x4E, 0x56, 0xFF, 0xFA, 0x01, 0x08,
    0x2E, 0x2E, 0x00, 0xB6, 0xD0, 0x68, 0x3E, 0x80,
    0x2F, 0x0C, 0xA9, 0xFE, 0x64, 0x53, 0x69, 0x7A,
};

pub const Cipher = enum {
    none,
    rc4,
    aes128,
    aes256,
};

pub const EncryptParams = struct {
    v: u8 = 0,
    r: u8 = 0,
    key_len: u8 = 5, // bytes (5..32)
    p: i32 = 0,
    encrypt_metadata: bool = true,
    stm_cipher: Cipher = .none,
    str_cipher: Cipher = .none,
    o: [48]u8 = @splat(0),
    o_len: usize = 0,
    u: [48]u8 = @splat(0),
    u_len: usize = 0,
    oe: [32]u8 = @splat(0),
    oe_len: usize = 0,
    ue: [32]u8 = @splat(0),
    ue_len: usize = 0,
    file_id: [64]u8 = @splat(0),
    file_id_len: usize = 0,
};

pub const SecurityHandler = struct {
    params: EncryptParams = .{},
    file_key: [32]u8 = @splat(0),
    file_key_len: usize = 0,
    authenticated: bool = false,

    pub fn parseEncryptDict(encrypt_dict: []const u8, file_id: []const u8) PdfError!SecurityHandler {
        var h = SecurityHandler{};
        const filter_val = (try lexer.dictLookup(encrypt_dict, "Filter")) orelse return PdfError.UnsupportedEncryption;
        const filter_name = filter_val.asName() orelse return PdfError.UnsupportedEncryption;
        if (!lexer.nameEql(filter_name, "Standard")) return PdfError.UnsupportedEncryption;

        const v_int = ((try lexer.dictLookup(encrypt_dict, "V")) orelse return PdfError.UnsupportedEncryption).asInt() orelse return PdfError.UnsupportedEncryption;
        const r_int = ((try lexer.dictLookup(encrypt_dict, "R")) orelse return PdfError.UnsupportedEncryption).asInt() orelse return PdfError.UnsupportedEncryption;
        if (v_int < 1 or v_int > 5 or r_int < 2 or r_int > 6) return PdfError.UnsupportedEncryption;

        h.params.v = @intCast(v_int);
        h.params.r = @intCast(r_int);

        const default_bits: u32 = switch (h.params.v) {
            1 => 40,
            2, 4 => 128,
            5 => 256,
            else => 40,
        };
        const bits: u32 = if (try lexer.dictLookup(encrypt_dict, "Length")) |lv|
            lv.asU32() orelse default_bits
        else
            default_bits;
        if (bits < 40 or bits > 256 or (bits % 8) != 0) return PdfError.UnsupportedEncryption;
        h.params.key_len = @intCast(bits / 8);

        if (try lexer.dictLookup(encrypt_dict, "P")) |pv| {
            if (pv.asInt()) |pi| h.params.p = @truncate(pi);
        }
        if (try lexer.dictLookup(encrypt_dict, "EncryptMetadata")) |emv| {
            if (emv.asBool()) |b| h.params.encrypt_metadata = b;
        }

        const o_sv = ((try lexer.dictLookup(encrypt_dict, "O")) orelse return PdfError.UnsupportedEncryption).asString() orelse return PdfError.UnsupportedEncryption;
        const o_dec = try o_sv.decode(&h.params.o);
        h.params.o_len = o_dec.len;

        const u_sv = ((try lexer.dictLookup(encrypt_dict, "U")) orelse return PdfError.UnsupportedEncryption).asString() orelse return PdfError.UnsupportedEncryption;
        const u_dec = try u_sv.decode(&h.params.u);
        h.params.u_len = u_dec.len;

        if (h.params.r >= 5) {
            if (try lexer.dictLookup(encrypt_dict, "UE")) |uev| {
                if (uev.asString()) |sv| h.params.ue_len = (try sv.decode(&h.params.ue)).len;
            }
            if (try lexer.dictLookup(encrypt_dict, "OE")) |oev| {
                if (oev.asString()) |sv| h.params.oe_len = (try sv.decode(&h.params.oe)).len;
            }
        }

        const id_take = @min(file_id.len, h.params.file_id.len);
        @memcpy(h.params.file_id[0..id_take], file_id[0..id_take]);
        h.params.file_id_len = id_take;

        try resolveCiphers(&h.params, encrypt_dict);
        return h;
    }

    pub fn authenticateUser(self: *SecurityHandler, password: []const u8) PdfError!void {
        if (self.params.r <= 4) {
            try self.authR2to4(password);
        } else {
            try self.authR5to6(password);
        }
        self.authenticated = true;
    }

    fn authR2to4(self: *SecurityHandler, password: []const u8) PdfError!void {
        if (self.params.o_len < 32 or self.params.u_len < 32) return PdfError.UnsupportedEncryption;
        const key_len: usize = @min(@as(usize, self.params.key_len), 16);
        var key: [16]u8 = @splat(0);
        deriveFileKeyR2to4(
            password,
            self.params.o[0..32],
            self.params.p,
            self.params.file_id[0..self.params.file_id_len],
            self.params.r,
            key_len,
            self.params.encrypt_metadata,
            key[0..key_len],
        );

        if (self.params.r == 2) {
            var check: [32]u8 = undefined;
            rc4Apply(key[0..key_len], &pdf_padding, &check);
            if (!std.mem.eql(u8, &check, self.params.u[0..32])) return PdfError.InvalidPassword;
        } else {
            var md5 = Md5.init(.{});
            md5.update(&pdf_padding);
            md5.update(self.params.file_id[0..self.params.file_id_len]);
            var digest: [16]u8 = undefined;
            md5.final(&digest);
            var tmp_key: [16]u8 = undefined;
            var cur = digest;
            for (0..20) |round| {
                for (0..key_len) |i| tmp_key[i] = key[i] ^ @as(u8, @intCast(round));
                var next: [16]u8 = undefined;
                rc4Apply(tmp_key[0..key_len], &cur, &next);
                cur = next;
            }
            if (!std.mem.eql(u8, &cur, self.params.u[0..16])) return PdfError.InvalidPassword;
        }

        @memcpy(self.file_key[0..key_len], key[0..key_len]);
        self.file_key_len = key_len;
    }

    fn authR5to6(self: *SecurityHandler, password: []const u8) PdfError!void {
        if (self.params.u_len < 48 or self.params.ue_len < 32) return PdfError.UnsupportedEncryption;
        const pw = password[0..@min(password.len, 127)];
        const val_salt = self.params.u[32..40];
        const key_salt = self.params.u[40..48];

        var check_hash: [32]u8 = undefined;
        var unwrap_key: [32]u8 = undefined;
        if (self.params.r == 5) {
            var h1 = Sha256.init(.{});
            h1.update(pw);
            h1.update(val_salt);
            h1.final(&check_hash);

            var h2 = Sha256.init(.{});
            h2.update(pw);
            h2.update(key_salt);
            h2.final(&unwrap_key);
        } else {
            check_hash = hashR6(pw, val_salt, &.{});
            unwrap_key = hashR6(pw, key_salt, &.{});
        }

        if (!std.mem.eql(u8, &check_hash, self.params.u[0..32])) return PdfError.InvalidPassword;

        const zero_iv: [16]u8 = @splat(0);
        _ = try aes256CbcDecryptRaw(unwrap_key, zero_iv, self.params.ue[0..32], self.file_key[0..32]);
        self.file_key_len = 32;
    }

    pub fn decryptStream(self: *const SecurityHandler, obj_num: u32, gen: u16, src: []const u8, out: []u8) PdfError![]u8 {
        return self.decryptWithCipher(self.params.stm_cipher, obj_num, gen, src, out);
    }

    pub fn decryptString(self: *const SecurityHandler, obj_num: u32, gen: u16, src: []const u8, out: []u8) PdfError![]u8 {
        return self.decryptWithCipher(self.params.str_cipher, obj_num, gen, src, out);
    }

    fn decryptWithCipher(
        self: *const SecurityHandler,
        cipher: Cipher,
        obj_num: u32,
        gen: u16,
        src: []const u8,
        out: []u8,
    ) PdfError![]u8 {
        if (!self.authenticated) return PdfError.InvalidPassword;
        switch (cipher) {
            .none => {
                if (src.len > out.len) return PdfError.BufferTooSmall;
                @memcpy(out[0..src.len], src);
                return out[0..src.len];
            },
            .rc4 => {
                if (src.len > out.len) return PdfError.BufferTooSmall;
                var okey: [16]u8 = undefined;
                const olen = deriveObjectKey(self.file_key[0..self.file_key_len], obj_num, gen, false, &okey);
                rc4Apply(okey[0..olen], src, out[0..src.len]);
                return out[0..src.len];
            },
            .aes128 => {
                if (src.len < 32 or (src.len % 16) != 0) return PdfError.CorruptStream;
                var okey: [16]u8 = undefined;
                const olen = deriveObjectKey(self.file_key[0..self.file_key_len], obj_num, gen, true, &okey);
                if (olen != 16) return PdfError.UnsupportedEncryption;
                const iv = src[0..16].*;
                return aes128CbcDecryptPkcs7(okey, iv, src[16..], out);
            },
            .aes256 => {
                if (src.len < 32 or (src.len % 16) != 0) return PdfError.CorruptStream;
                if (self.file_key_len != 32) return PdfError.UnsupportedEncryption;
                const iv = src[0..16].*;
                return aes256CbcDecryptPkcs7(self.file_key, iv, src[16..], out);
            },
        }
    }
};

fn resolveCiphers(p: *EncryptParams, encrypt_dict: []const u8) PdfError!void {
    switch (p.v) {
        1, 2 => {
            p.stm_cipher = .rc4;
            p.str_cipher = .rc4;
        },
        4, 5 => {
            const default_c: Cipher = if (p.v == 5) .aes256 else .aes128;
            p.stm_cipher = default_c;
            p.str_cipher = default_c;
            const cf_dict = if (try lexer.dictLookup(encrypt_dict, "CF")) |v| v.asDict() else null;
            if (try lexer.dictLookup(encrypt_dict, "StmF")) |v| {
                if (v.asName()) |n| p.stm_cipher = try lookupCfMethod(cf_dict, n, default_c);
            }
            if (try lexer.dictLookup(encrypt_dict, "StrF")) |v| {
                if (v.asName()) |n| p.str_cipher = try lookupCfMethod(cf_dict, n, default_c);
            }
        },
        else => return PdfError.UnsupportedEncryption,
    }
}

fn lookupCfMethod(cf_dict: ?[]const u8, filter_name: []const u8, fallback: Cipher) PdfError!Cipher {
    if (lexer.nameEql(filter_name, "Identity")) return .none;
    const cf = cf_dict orelse return fallback;
    const entry_val = (try lexer.dictLookup(cf, filter_name)) orelse return fallback;
    const entry_dict = entry_val.asDict() orelse return fallback;
    const cfm_val = (try lexer.dictLookup(entry_dict, "CFM")) orelse return fallback;
    const cfm = cfm_val.asName() orelse return fallback;
    if (lexer.nameEql(cfm, "None")) return .none;
    if (lexer.nameEql(cfm, "V2")) return .rc4;
    if (lexer.nameEql(cfm, "AESV2")) return .aes128;
    if (lexer.nameEql(cfm, "AESV3")) return .aes256;
    return PdfError.UnsupportedEncryption;
}

pub fn padPassword(password: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    const take = @min(password.len, 32);
    @memcpy(out[0..take], password[0..take]);
    if (take < 32) @memcpy(out[take..32], pdf_padding[0 .. 32 - take]);
    return out;
}

pub fn deriveFileKeyR2to4(
    password: []const u8,
    o_val: *const [32]u8,
    p_val: i32,
    file_id: []const u8,
    r: u8,
    key_len: usize,
    encrypt_metadata: bool,
    out_key: []u8,
) void {
    const padded = padPassword(password);
    var md5 = Md5.init(.{});
    md5.update(&padded);
    md5.update(o_val);
    var p_le: [4]u8 = undefined;
    std.mem.writeInt(i32, &p_le, p_val, .little);
    md5.update(&p_le);
    md5.update(file_id);
    if (r >= 4 and !encrypt_metadata) {
        md5.update(&[4]u8{ 0xFF, 0xFF, 0xFF, 0xFF });
    }
    var digest: [16]u8 = undefined;
    md5.final(&digest);
    if (r >= 3) {
        for (0..50) |_| {
            var h = Md5.init(.{});
            h.update(digest[0..key_len]);
            h.final(&digest);
        }
    }
    @memcpy(out_key[0..key_len], digest[0..key_len]);
}

pub fn deriveObjectKey(file_key: []const u8, obj_num: u32, gen: u16, is_aes: bool, out: *[16]u8) usize {
    var md5 = Md5.init(.{});
    md5.update(file_key);
    const suffix = [5]u8{
        @truncate(obj_num),
        @truncate(obj_num >> 8),
        @truncate(obj_num >> 16),
        @truncate(gen),
        @truncate(gen >> 8),
    };
    md5.update(&suffix);
    if (is_aes) md5.update("sAlT");
    md5.final(out);
    return @min(file_key.len + 5, 16);
}

/// PDF 2.0 Algorithm 2.B iterative hash for Standard Security Handler R=6.
pub fn hashR6(password: []const u8, salt: *const [8]u8, user_key: []const u8) [32]u8 {
    // ISO 32000-2 Algorithm 2.B truncates passwords to 127 bytes and user_key to 48 bytes.
    const pwd = password[0..@min(password.len, 127)];
    const ukey = user_key[0..@min(user_key.len, 48)];
    var k: [64]u8 = @splat(0);
    var k_len: usize = 32;
    {
        var h = Sha256.init(.{});
        h.update(pwd);
        h.update(salt);
        h.update(ukey);
        h.final(k[0..32]);
    }

    // Max single K1 block = 127 + 64 + 48 = 239 bytes; x64 = 15296 bytes.
    var k1_buf: [64 * 240]u8 = undefined;
    var e_buf: [64 * 240]u8 = undefined;

    var round: u32 = 0;
    while (round < 256) : (round += 1) {
        const unit_len = pwd.len + k_len + ukey.len;
        const total_len = unit_len * 64;
        var off: usize = 0;
        for (0..64) |_| {
            @memcpy(k1_buf[off .. off + pwd.len], pwd);
            off += pwd.len;
            @memcpy(k1_buf[off .. off + k_len], k[0..k_len]);
            off += k_len;
            @memcpy(k1_buf[off .. off + ukey.len], ukey);
            off += ukey.len;
        }

        // AES-128-CBC encrypt K1 with key K[0..16], IV K[16..32]
        const ctx = Aes128.initEnc(k[0..16].*);
        var iv = k[16..32].*;
        var bpos: usize = 0;
        while (bpos < total_len) : (bpos += 16) {
            var block: [16]u8 = undefined;
            for (0..16) |j| block[j] = k1_buf[bpos + j] ^ iv[j];
            ctx.encrypt(e_buf[bpos..][0..16], &block);
            iv = e_buf[bpos..][0..16].*;
        }

        // Sum first 16 bytes of E modulo 3 (big-endian integer mod 3 == byte sum mod 3 since 256 == 1 mod 3)
        var mod3: u32 = 0;
        for (e_buf[0..16]) |b| mod3 += b;
        switch (mod3 % 3) {
            0 => {
                Sha256.hash(e_buf[0..total_len], k[0..32], .{});
                k_len = 32;
            },
            1 => {
                Sha384.hash(e_buf[0..total_len], k[0..48], .{});
                k_len = 48;
            },
            2 => {
                Sha512.hash(e_buf[0..total_len], k[0..64], .{});
                k_len = 64;
            },
            else => unreachable,
        }

        const last_byte = e_buf[total_len - 1];
        if (round >= 63 and last_byte <= (round + 1 - 32)) break;
    }
    return k[0..32].*;
}

pub fn rc4Apply(key: []const u8, src: []const u8, out: []u8) void {
    var s: [256]u8 = undefined;
    for (0..256) |i| s[i] = @intCast(i);
    if (key.len > 0) {
        var j: u8 = 0;
        for (0..256) |i| {
            j = j +% s[i] +% key[i % key.len];
            std.mem.swap(u8, &s[i], &s[j]);
        }
    }
    var i: u8 = 0;
    var j: u8 = 0;
    for (src, 0..) |b, idx| {
        i +%= 1;
        j +%= s[i];
        std.mem.swap(u8, &s[i], &s[j]);
        out[idx] = b ^ s[s[i] +% s[j]];
    }
}

pub fn aes128CbcEncryptPkcs7(key: [16]u8, iv: [16]u8, plain: []const u8, out: []u8) PdfError![]u8 {
    const pad: usize = 16 - (plain.len % 16);
    const total = plain.len + pad;
    if (out.len < 16 + total) return PdfError.BufferTooSmall;
    @memcpy(out[0..16], &iv);
    const ctx = Aes128.initEnc(key);
    var prev = iv;
    var pos: usize = 0;
    while (pos < total) : (pos += 16) {
        var blk: [16]u8 = undefined;
        for (0..16) |j| {
            const p_byte: u8 = if (pos + j < plain.len) plain[pos + j] else @intCast(pad);
            blk[j] = p_byte ^ prev[j];
        }
        ctx.encrypt(out[16 + pos ..][0..16], &blk);
        prev = out[16 + pos ..][0..16].*;
    }
    return out[0 .. 16 + total];
}

pub fn aes128CbcDecryptPkcs7(key: [16]u8, iv: [16]u8, cipher: []const u8, out: []u8) PdfError![]u8 {
    if (cipher.len == 0 or (cipher.len % 16) != 0) return PdfError.CorruptStream;
    if (out.len < cipher.len) return PdfError.BufferTooSmall;
    const ctx = Aes128.initDec(key);
    var prev = iv;
    var pos: usize = 0;
    while (pos < cipher.len) : (pos += 16) {
        var dec: [16]u8 = undefined;
        ctx.decrypt(&dec, cipher[pos..][0..16]);
        for (0..16) |j| out[pos + j] = dec[j] ^ prev[j];
        prev = cipher[pos..][0..16].*;
    }
    return unpadPkcs7(out[0..cipher.len]);
}

pub fn aes256CbcEncryptRaw(key: [32]u8, iv: [16]u8, plain: []const u8, out: []u8) PdfError![]u8 {
    if (plain.len == 0 or (plain.len % 16) != 0) return PdfError.CorruptStream;
    if (out.len < plain.len) return PdfError.BufferTooSmall;
    const ctx = Aes256.initEnc(key);
    var prev = iv;
    var pos: usize = 0;
    while (pos < plain.len) : (pos += 16) {
        var blk: [16]u8 = undefined;
        for (0..16) |j| blk[j] = plain[pos + j] ^ prev[j];
        ctx.encrypt(out[pos..][0..16], &blk);
        prev = out[pos..][0..16].*;
    }
    return out[0..plain.len];
}

pub fn aes256CbcDecryptRaw(key: [32]u8, iv: [16]u8, cipher: []const u8, out: []u8) PdfError![]u8 {
    if (cipher.len == 0 or (cipher.len % 16) != 0) return PdfError.CorruptStream;
    if (out.len < cipher.len) return PdfError.BufferTooSmall;
    const ctx = Aes256.initDec(key);
    var prev = iv;
    var pos: usize = 0;
    while (pos < cipher.len) : (pos += 16) {
        var dec: [16]u8 = undefined;
        ctx.decrypt(&dec, cipher[pos..][0..16]);
        for (0..16) |j| out[pos + j] = dec[j] ^ prev[j];
        prev = cipher[pos..][0..16].*;
    }
    return out[0..cipher.len];
}

pub fn aes256CbcEncryptPkcs7(key: [32]u8, iv: [16]u8, plain: []const u8, out: []u8) PdfError![]u8 {
    const pad: usize = 16 - (plain.len % 16);
    const total = plain.len + pad;
    if (out.len < 16 + total) return PdfError.BufferTooSmall;
    @memcpy(out[0..16], &iv);
    const ctx = Aes256.initEnc(key);
    var prev = iv;
    var pos: usize = 0;
    while (pos < total) : (pos += 16) {
        var blk: [16]u8 = undefined;
        for (0..16) |j| {
            const p_byte: u8 = if (pos + j < plain.len) plain[pos + j] else @intCast(pad);
            blk[j] = p_byte ^ prev[j];
        }
        ctx.encrypt(out[16 + pos ..][0..16], &blk);
        prev = out[16 + pos ..][0..16].*;
    }
    return out[0 .. 16 + total];
}

pub fn aes256CbcDecryptPkcs7(key: [32]u8, iv: [16]u8, cipher: []const u8, out: []u8) PdfError![]u8 {
    const raw = try aes256CbcDecryptRaw(key, iv, cipher, out);
    return unpadPkcs7(raw);
}

fn unpadPkcs7(data: []u8) PdfError![]u8 {
    if (data.len == 0) return PdfError.CorruptStream;
    const pad = data[data.len - 1];
    if (pad == 0 or pad > 16 or pad > data.len) return PdfError.CorruptStream;
    for (data[data.len - pad ..]) |b| {
        if (b != pad) return PdfError.CorruptStream;
    }
    return data[0 .. data.len - pad];
}
