//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig MMIO helpers for RSIP shared across RSIP HAL units.

const common = @import("hal_common.zig");
const options = @import("ra8_hal_options");
const rsip = @import("internal/rsip.zig");
const cipher = @import("internal/rsip_cipher.zig");
const ki = @import("internal/rsip_key_injection.zig");
const rsa = @import("internal/rsip_rsa.zig");
const ecc = @import("internal/rsip_ecc.zig");

const tag: [:0]const u8 = "RSIP";
const ki_tag: [:0]const u8 = "RSIP_KI";
pub const guarded = options.insecure_stub_crypto or options.off_target;

extern fn fw_ct_equal(a: *const anyopaque, b: *const anyopaque, len: usize) bool;

pub const Hw = struct {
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
    pub fn logErr(_: Hw, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

pub const KiHw = struct {
    pub fn ctEqual(_: KiHw, a: [*]const u8, b: [*]const u8, len: usize) bool {
        return fw_ct_equal(a, b, len);
    }
    pub fn logErr(_: KiHw, msg: [:0]const u8) void {
        common.logError(ki_tag, msg);
    }
};

pub fn keyValidate(installed_key_buf: ?[*]const u8, expected_type: u32) u16 {
    return ki.validate(KiHw{}, guarded, installed_key_buf, expected_type);
}

pub fn aes128InstallPlain(key: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return cipher.installPlain(Hw{}, guarded, rsip.oem_cmd_aes128, 16, key, out);
}

pub fn aes192InstallPlain(key: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return cipher.installPlain(Hw{}, guarded, rsip.oem_cmd_aes192, 24, key, out);
}

pub fn aes256InstallPlain(key: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return cipher.installPlain(Hw{}, guarded, rsip.oem_cmd_aes256, 32, key, out);
}

pub fn aesCipher(key: ?*const rsip.Handle, mode: u8, dir: u8, iv: ?[*]const u8, in: ?[*]const u8, out: ?[*]u8, len: u32) u16 {
    return cipher.aesCipher(Hw{}, guarded, key, mode, dir, iv, in, out, len);
}

pub fn oemInstall(cmd: u32, iv: ?[*]const u8, oem_blob: ?[*]const u8, blob_len: u32, out: ?*rsip.Handle) u16 {
    return cipher.oemInstallPublic(Hw{}, guarded, cmd, iv, oem_blob, blob_len, out);
}

pub fn rsaSign(key: ?*const rsip.Handle, size: u16, digest: ?[*]const u8, digest_len: u32, signature: ?[*]u8) u16 {
    return rsa.sign(Hw{}, guarded, key, size, digest, digest_len, signature);
}

pub fn ecdsaSign(key: ?*const rsip.Handle, curve: u8, digest: ?[*]const u8, digest_len: u32, signature: ?[*]u8) u16 {
    return ecc.ecdsaSign(Hw{}, guarded, key, curve, digest, digest_len, signature);
}
