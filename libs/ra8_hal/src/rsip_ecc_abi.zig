//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const rsip = @import("internal/rsip.zig");
const ecc = @import("internal/rsip_ecc.zig");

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

export fn ra8_rsip_ecdsa_sign(key: ?*const rsip.Handle, curve: u8, digest: ?[*]const u8, digest_len: u32, signature: ?[*]u8) u16 {
    return ecc.ecdsaSign(Hw{}, guarded, key, curve, digest, digest_len, signature);
}

export fn ra8_rsip_ecdsa_verify(key: ?*const rsip.Handle, curve: u8, digest: ?[*]const u8, digest_len: u32, signature: ?[*]const u8) u16 {
    return ecc.ecdsaVerify(Hw{}, guarded, key, curve, digest, digest_len, signature);
}

export fn ra8_rsip_eddsa_sign(key: ?*const rsip.Handle, msg: ?[*]const u8, msg_len: u32, signature: ?[*]u8) u16 {
    return ecc.eddsaSign(Hw{}, guarded, key, msg, msg_len, signature);
}

export fn ra8_rsip_eddsa_verify(key: ?*const rsip.Handle, msg: ?[*]const u8, msg_len: u32, signature: ?[*]const u8) u16 {
    return ecc.eddsaVerify(Hw{}, guarded, key, msg, msg_len, signature);
}

export fn ra8_rsip_ecdh_compute(key: ?*const rsip.Handle, curve: u8, peer_x: ?[*]const u8, peer_y: ?[*]const u8, out: ?*rsip.Handle) u16 {
    return ecc.ecdhCompute(Hw{}, guarded, key, curve, peer_x, peer_y, out);
}
