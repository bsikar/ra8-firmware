//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const rsip = @import("internal/rsip.zig");
const rsa = @import("internal/rsip_rsa.zig");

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

export fn ra8_rsip_rsa_sign(key: ?*const rsip.Handle, size: u16, digest: ?[*]const u8, digest_len: u32, signature: ?[*]u8) u16 {
    return rsa.sign(Hw{}, guarded, key, size, digest, digest_len, signature);
}

export fn ra8_rsip_rsa_verify(key: ?*const rsip.Handle, size: u16, digest: ?[*]const u8, digest_len: u32, signature: ?[*]const u8) u16 {
    return rsa.verify(Hw{}, guarded, key, size, digest, digest_len, signature);
}

export fn ra8_rsip_rsa_encrypt(key: ?*const rsip.Handle, size: u16, pad: u32, plaintext: ?[*]const u8, plaintext_len: u32, ciphertext: ?[*]u8) u16 {
    return rsa.encrypt(Hw{}, guarded, key, size, pad, plaintext, plaintext_len, ciphertext);
}

export fn ra8_rsip_rsa_decrypt(key: ?*const rsip.Handle, size: u16, pad: u32, ciphertext: ?[*]const u8, plaintext: ?[*]u8, plaintext_cap: u32, recovered_len: ?*u32) u16 {
    return rsa.decrypt(Hw{}, guarded, key, size, pad, ciphertext, plaintext, plaintext_cap, recovered_len);
}
