//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for RSIP symmetric ciphers and key install. Guarded behind `insecure_stub_crypto || off_target`.

const common = @import("hal_common.zig");
const options = @import("ra8_hal_options");
const rsip = @import("internal/rsip.zig");
const cipher = @import("internal/rsip_cipher.zig");

const tag: [*:0]const u8 = "RSIP";
const guarded = options.insecure_stub_crypto or options.off_target;

const Hw = struct {
    fn reg32(off: u16) *volatile u32 {
        return @ptrFromInt(rsip.base + @as(usize, off));
    }
    pub fn read32(_: Hw, off: u16) u32 {
        return reg32(off).*;
    }
    pub fn write32(_: Hw, off: u16, val: u32) void {
        reg32(off).* = val;
    }
    pub fn pollBit(_: Hw, off: u16, iter: u32, cond: bool) bool {
        return common.waitEval(reg32(off), iter, cond);
    }
    pub fn logErr(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_rsip_aes128_install_plain(key: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return cipher.installPlain(Hw{}, guarded, rsip.oem_cmd_aes128, 16, key, out);
}

export fn ra8_rsip_aes192_install_plain(key: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return cipher.installPlain(Hw{}, guarded, rsip.oem_cmd_aes192, 24, key, out);
}

export fn ra8_rsip_aes256_install_plain(key: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return cipher.installPlain(Hw{}, guarded, rsip.oem_cmd_aes256, 32, key, out);
}

export fn ra8_rsip_chacha20_install_plain(key: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return cipher.installPlain(Hw{}, guarded, rsip.oem_cmd_chacha20, 32, key, out);
}

export fn ra8_rsip_hmac_install_plain(alg: u32, key: ?[*]const u8, key_len: u32, out: ?*rsip.Handle) u16 {
    return cipher.hmacInstallPlain(Hw{}, guarded, alg, key, key_len, out);
}

export fn ra8_rsip_oem_install(cmd: u32, iv: ?[*]const u8, oem_blob: ?[*]const u8, blob_len: u32, out: ?*rsip.Handle) u16 {
    return cipher.oemInstallPublic(Hw{}, guarded, cmd, iv, oem_blob, blob_len, out);
}

export fn ra8_rsip_aes_cipher(key: ?*const rsip.Handle, mode: u8, dir: u8, iv: ?[*]const u8, in: ?[*]const u8, out: ?[*]u8, len: u32) u16 {
    return cipher.aesCipher(Hw{}, guarded, key, mode, dir, iv, in, out, len);
}

export fn ra8_rsip_aes_gcm(key: ?*const rsip.Handle, dir: u8, iv: ?[*]const u8, aad: ?[*]const u8, aad_len: u32, in: ?[*]const u8, out: ?[*]u8, in_len: u32, tag_buf: ?[*]u8) u16 {
    return cipher.aesAead(Hw{}, guarded, 3, key, dir, iv, aad, aad_len, in, out, in_len, tag_buf);
}

export fn ra8_rsip_aes_ccm(key: ?*const rsip.Handle, dir: u8, iv: ?[*]const u8, aad: ?[*]const u8, aad_len: u32, in: ?[*]const u8, out: ?[*]u8, in_len: u32, tag_buf: ?[*]u8) u16 {
    return cipher.aesAead(Hw{}, guarded, 4, key, dir, iv, aad, aad_len, in, out, in_len, tag_buf);
}

export fn ra8_rsip_chacha20(key: ?*const rsip.Handle, dir: u8, nonce: ?[*]const u8, counter: u32, in: ?[*]const u8, out: ?[*]u8, len: u32) u16 {
    return cipher.chacha20(Hw{}, guarded, key, dir, nonce, counter, in, out, len);
}

export fn ra8_rsip_chacha20_poly1305(key: ?*const rsip.Handle, dir: u8, nonce: ?[*]const u8, aad: ?[*]const u8, aad_len: u32, in: ?[*]const u8, out: ?[*]u8, in_len: u32, tag_buf: ?[*]u8) u16 {
    return cipher.chacha20Poly1305(Hw{}, guarded, key, dir, nonce, aad, aad_len, in, out, in_len, tag_buf);
}

export fn ra8_rsip_poly1305(one_time_key: ?[*]const u8, msg: ?[*]const u8, msg_len: u32, tag_buf: ?[*]u8) u16 {
    return cipher.poly1305(Hw{}, guarded, one_time_key, msg, msg_len, tag_buf);
}
