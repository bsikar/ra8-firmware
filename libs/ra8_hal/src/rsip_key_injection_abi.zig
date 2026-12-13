//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const rsip = @import("internal/rsip.zig");
const ki = @import("internal/rsip_key_injection.zig");

const tag: [*:0]const u8 = "RSIP_KI";
const guarded = options.insecure_stub_crypto or options.off_target;

extern fn ra8_ct_equal(a: *const anyopaque, b: *const anyopaque, len: usize) bool;

const Hw = struct {
    pub fn ctEqual(_: Hw, a: [*]const u8, b: [*]const u8, len: usize) bool {
        return ra8_ct_equal(a, b, len);
    }
    pub fn logErr(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_rsip_key_inject_aes(installed_key_buf: ?[*]u8, raw_key: ?[*]const u8, key_bits: u16) u16 {
    return ki.injectAes(Hw{}, guarded, installed_key_buf, raw_key, key_bits);
}

export fn ra8_rsip_key_inject_rsa(installed_key_buf: ?[*]u8, raw_modulus: ?[*]const u8, raw_exponent: ?[*]const u8, size: u16) u16 {
    return ki.injectRsa(Hw{}, guarded, installed_key_buf, raw_modulus, raw_exponent, size);
}

export fn ra8_rsip_key_inject_ecc(installed_key_buf: ?[*]u8, curve: u8, raw_priv_or_pub: ?[*]const u8, is_private: bool) u16 {
    return ki.injectEcc(Hw{}, guarded, installed_key_buf, curve, raw_priv_or_pub, is_private);
}

export fn ra8_rsip_key_validate(installed_key_buf: ?[*]const u8, expected_type: u32) u16 {
    return ki.validate(Hw{}, guarded, installed_key_buf, expected_type);
}
