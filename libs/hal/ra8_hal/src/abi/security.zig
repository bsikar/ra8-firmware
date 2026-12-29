//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for RSIP, SAU, CRC, and SRAM security.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const direct = @import("../direct.zig");
const root = @import("../ra8_hal.zig");
const sau = root.sau;
const rsip = root.rsip;
pub inline fn ra8_rsip_get_backend(_p0: u8) u8 {
    const target = @import("../rsip.zig").ra8_rsip_get_backend;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u8, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_trng_read(_p0: ?[*]u8, _p1: u32) Err {
    const target = @import("../rsip.zig").ra8_rsip_trng_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_sha256(_p0: ?[*]const u8, _p1: u32, _p2: ?[*]u8) Err {
    const target = @import("../rsip.zig").ra8_rsip_sha256;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_sau_configure(cfg: *const sau.Cfg) Err {
    return direct.ra8_sau_configure(cfg);
}
pub inline fn ra8_sau_region_count() u8 {
    return direct.ra8_sau_region_count();
}
pub inline fn ra8_sram_set_boundary(_p0: u8, _p1: u32) Err {
    const target = @import("../sram_security.zig").ra8_sram_set_boundary;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_aes128_install_plain(_p0: ?[*]const u8, _p1: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_aes128_install_plain;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_aes256_install_plain(_p0: ?[*]const u8, _p1: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_aes256_install_plain;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_aes_gcm(_p0: ?*const anyopaque, _p1: u8, _p2: ?[*]const u8, _p3: ?[*]const u8, _p4: u32, _p5: ?[*]const u8, _p6: ?[*]u8, _p7: u32, _p8: ?[*]u8) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_aes_gcm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7), hal_common.coerceArg(P[8].?, _p8)));
}
pub inline fn ra8_rsip_chacha20_install_plain(_p0: ?[*]const u8, _p1: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_chacha20_install_plain;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_chacha20_poly1305(_p0: ?*const anyopaque, _p1: u8, _p2: ?[*]const u8, _p3: ?[*]const u8, _p4: u32, _p5: ?[*]const u8, _p6: ?[*]u8, _p7: u32, _p8: ?[*]u8) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_chacha20_poly1305;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7), hal_common.coerceArg(P[8].?, _p8)));
}
pub inline fn ra8_crc_init(poly: u8) Err {
    return direct.ra8_crc_init(poly);
}
pub inline fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) Err {
    return direct.ra8_crc_compute(data, len, out_crc);
}
pub inline fn ra8_rsip_aes192_install_plain(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_aes192_install_plain;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_aes_ccm(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: ?*const anyopaque, _p4: u32, _p5: ?*const anyopaque, _p6: ?*anyopaque, _p7: u32, _p8: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_aes_ccm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7), hal_common.coerceArg(P[8].?, _p8)));
}
pub inline fn ra8_rsip_aes_cipher(_p0: ?*const anyopaque, _p1: u8, _p2: u8, _p3: ?*const anyopaque, _p4: ?*const anyopaque, _p5: ?*anyopaque, _p6: u32) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_aes_cipher;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6)));
}
pub inline fn ra8_rsip_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../rsip.zig").ra8_rsip_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_backend_name(_p0: u8) [*:0]const u8 {
    const target = @import("../rsip.zig").ra8_rsip_backend_name;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet([*:0]const u8, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_chacha20(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque, _p5: ?*anyopaque, _p6: u32) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_chacha20;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6)));
}
pub inline fn ra8_rsip_clear_status(_p0: u32) Err {
    const target = @import("../rsip.zig").ra8_rsip_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_debug_level_get(_p0: ?*anyopaque) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_debug_level_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_debug_level_set(_p0: u8) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_debug_level_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_deinit() Err {
    const target = @import("../rsip.zig").ra8_rsip_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rsip_dispatch() void {
    const target = @import("../rsip.zig").ra8_rsip_dispatch;
    target();
}
pub inline fn ra8_rsip_dotf_route(_p0: u8, _p1: u8, _p2: bool) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_dotf_route;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rsip_dpa_arm(_p0: bool) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_dpa_arm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_ecdh_compute(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: ?*const anyopaque, _p4: ?*anyopaque) Err {
    const target = @import("../rsip_ecc.zig").ra8_rsip_ecdh_compute;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_ecdsa_sign(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
    const target = @import("../rsip_ecc.zig").ra8_rsip_ecdsa_sign;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_ecdsa_verify(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque) Err {
    const target = @import("../rsip_ecc.zig").ra8_rsip_ecdsa_verify;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_eddsa_sign(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../rsip_ecc.zig").ra8_rsip_eddsa_sign;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_eddsa_verify(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*const anyopaque) Err {
    const target = @import("../rsip_ecc.zig").ra8_rsip_eddsa_verify;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_enter_stop() Err {
    const target = @import("../rsip.zig").ra8_rsip_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rsip_exit_stop() Err {
    const target = @import("../rsip.zig").ra8_rsip_exit_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rsip_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../rsip.zig").ra8_rsip_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_hash(_p0: u32, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque, _p4: u32) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_hash;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_hmac(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque, _p4: u32) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_hmac;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_hmac_install_plain(_p0: u32, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_hmac_install_plain;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_hmac_sha256_final(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../rsip.zig").ra8_rsip_hmac_sha256_final;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_hmac_sha256_init(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u32) Err {
    const target = @import("../rsip.zig").ra8_rsip_hmac_sha256_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rsip_hmac_sha256_update(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u32) Err {
    const target = @import("../rsip.zig").ra8_rsip_hmac_sha256_update;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rsip_init(_p0: ?*const anyopaque) Err {
    const target = @import("../rsip.zig").ra8_rsip_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_kdf(_p0: u32, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque, _p5: u32, _p6: u32, _p7: ?*anyopaque) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_kdf;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6), hal_common.coerceArg(P[7].?, _p7)));
}
pub inline fn ra8_rsip_key_inject_aes(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u16) Err {
    const target = @import("../rsip_key_injection.zig").ra8_rsip_key_inject_aes;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rsip_key_inject_ecc(_p0: ?*anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: bool) Err {
    const target = @import("../rsip_key_injection.zig").ra8_rsip_key_inject_ecc;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_key_inject_rsa(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: u16) Err {
    const target = @import("../rsip_key_injection.zig").ra8_rsip_key_inject_rsa;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_key_unwrap(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_key_unwrap;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_key_validate(_p0: ?*const anyopaque, _p1: u32) Err {
    const target = @import("../rsip_key_injection.zig").ra8_rsip_key_validate;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_key_wrap(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_key_wrap;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_kv_count(_p0: ?*anyopaque) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_kv_count;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_kv_erase(_p0: u8) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_kv_erase;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_kv_read(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_kv_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_kv_write(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_kv_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_life_advance(_p0: u32) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_life_advance;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_life_get(_p0: ?*anyopaque) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_life_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_oem_bl_version_get(_p0: ?*anyopaque) Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_get;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_oem_bl_version_increment() Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_increment;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rsip_oem_bl_version_lock() Err {
    const target = @import("../rsip_asym.zig").ra8_rsip_oem_bl_version_lock;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rsip_oem_install(_p0: u32, _p1: ?*const anyopaque, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_oem_install;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_poly1305(_p0: ?*const anyopaque, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../rsip_cipher.zig").ra8_rsip_poly1305;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_protected_aes_decrypt(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: u32) Err {
    const target = @import("../rsip_protected.zig").ra8_rsip_protected_aes_decrypt;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rsip_protected_aes_encrypt(_p0: ?*const anyopaque, _p1: ?*anyopaque, _p2: u32) Err {
    const target = @import("../rsip_protected.zig").ra8_rsip_protected_aes_encrypt;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rsip_protected_aes_finish() Err {
    const target = @import("../rsip_protected.zig").ra8_rsip_protected_aes_finish;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rsip_protected_aes_init(_p0: ?*const anyopaque, _p1: u16, _p2: u8, _p3: ?*const anyopaque) Err {
    const target = @import("../rsip_protected.zig").ra8_rsip_protected_aes_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_rsip_protected_ecdsa_sign(_p0: ?*const anyopaque, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
    const target = @import("../rsip_protected.zig").ra8_rsip_protected_ecdsa_sign;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_protected_rsa_decrypt(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
    const target = @import("../rsip_protected.zig").ra8_rsip_protected_rsa_decrypt;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_rsip_rsa_decrypt(_p0: ?*const anyopaque, _p1: u16, _p2: u32, _p3: ?*const anyopaque, _p4: ?*anyopaque, _p5: u32, _p6: ?*anyopaque) Err {
    const target = @import("../rsip_rsa.zig").ra8_rsip_rsa_decrypt;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5), hal_common.coerceArg(P[6].?, _p6)));
}
pub inline fn ra8_rsip_rsa_encrypt(_p0: ?*const anyopaque, _p1: u16, _p2: u32, _p3: ?*const anyopaque, _p4: u32, _p5: ?*anyopaque) Err {
    const target = @import("../rsip_rsa.zig").ra8_rsip_rsa_encrypt;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_rsip_rsa_sign(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque) Err {
    const target = @import("../rsip_rsa.zig").ra8_rsip_rsa_sign;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_rsa_verify(_p0: ?*const anyopaque, _p1: u16, _p2: ?*const anyopaque, _p3: u32, _p4: ?*const anyopaque) Err {
    const target = @import("../rsip_rsa.zig").ra8_rsip_rsa_verify;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_rsip_sha256_final(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../rsip.zig").ra8_rsip_sha256_final;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rsip_sha256_init(_p0: ?*anyopaque) Err {
    const target = @import("../rsip.zig").ra8_rsip_sha256_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_sha256_update(_p0: ?*anyopaque, _p1: ?*const anyopaque, _p2: u32) Err {
    const target = @import("../rsip.zig").ra8_rsip_sha256_update;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_rsip_tamper_ack(_p0: u32) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_tamper_ack;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_tamper_enable(_p0: u32) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_tamper_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rsip_tamper_status(_p0: ?*anyopaque) Err {
    const target = @import("../rsip_devsec.zig").ra8_rsip_tamper_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_attach_bank_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
    const target = @import("../sram_security.zig").ra8_sram_attach_bank_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_sram_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../sram_security.zig").ra8_sram_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sram_clear_address(_p0: u8, _p1: u8) Err {
    const target = @import("../sram.zig").ra8_sram_clear_address;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sram_clear_status(_p0: u16) Err {
    const target = @import("../sram.zig").ra8_sram_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_deinit() Err {
    const target = @import("../sram.zig").ra8_sram_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_sram_dispatch(_p0: u8, _p1: bool, _p2: usize) void {
    const target = @import("../sram_security.zig").ra8_sram_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2));
}
pub inline fn ra8_sram_dispatch_from_esr(_p0: ?*anyopaque) Err {
    const target = @import("../sram_security.zig").ra8_sram_dispatch_from_esr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_enter_stop(_p0: u8) Err {
    const target = @import("../sram.zig").ra8_sram_enter_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_exit_stop(_p0: u8) Err {
    const target = @import("../sram.zig").ra8_sram_exit_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_get_bank_info(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../sram.zig").ra8_sram_get_bank_info;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sram_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../sram.zig").ra8_sram_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_init(_p0: ?*const anyopaque) Err {
    const target = @import("../sram.zig").ra8_sram_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_self_test(_p0: u8, _p1: u32, _p2: bool, _p3: ?*anyopaque) Err {
    const target = @import("../sram.zig").ra8_sram_self_test;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_sram_set_ecc_security(_p0: bool) Err {
    const target = @import("../sram_security.zig").ra8_sram_set_ecc_security;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_set_eccrgn(_p0: u8, _p1: u8) Err {
    const target = @import("../sram.zig").ra8_sram_set_eccrgn;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sram_set_mode(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../sram.zig").ra8_sram_set_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sram_set_security(_p0: u32) Err {
    const target = @import("../sram_security.zig").ra8_sram_set_security;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sram_set_wait_state_for_clock(_p0: u32, _p1: u32) Err {
    const target = @import("../sram.zig").ra8_sram_set_wait_state_for_clock;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sram_zero_init_bank(_p0: u8) Err {
    const target = @import("../sram.zig").ra8_sram_zero_init_bank;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
