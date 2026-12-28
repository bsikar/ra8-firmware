//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `ra8_rot` (zero `export fn` / `extern fn`).

pub const rot_api = @import("rot_api");
pub const antirollback_api = @import("antirollback_api");
pub const enc_key_api = @import("enc_key_api");
pub const dfu_decrypt_api = @import("dfu_decrypt_api");

pub const rot = @import("rot");
pub const antirollback = @import("antirollback");
pub const enc_key = @import("enc_key");
pub const dfu_decrypt = @import("dfu_decrypt");

/// Compatibility namespace (direct Zig functions, zero C-ABI indirection).
pub const abi = struct {
    pub fn ra8_dfu_enc_key_default_provider() *const anyopaque {
        return @ptrCast(enc_key_api.ra8_dfu_enc_key_default_provider());
    }
    pub fn ra8_dfu_enc_key_load(provider: ?*const anyopaque, slot_id: u32, out_slot: ?*anyopaque) u16 {
        return enc_key_api.ra8_dfu_enc_key_load(@ptrCast(@alignCast(provider)), slot_id, @ptrCast(@alignCast(out_slot)));
    }
    pub fn ra8_dfu_enc_key_zeroize(slot: ?*anyopaque) void {
        enc_key_api.ra8_dfu_enc_key_zeroize(@ptrCast(@alignCast(slot)));
    }
    pub const ra8_dfu_enc_key_validate_scalar = enc_key_api.ra8_dfu_enc_key_validate_scalar;
    pub const ra8_dfu_enc_key_record_validate = enc_key_api.ra8_dfu_enc_key_record_validate;
    pub const ra8_dfu_enc_key_record_seal = enc_key_api.ra8_dfu_enc_key_record_seal;
    pub const ra8_dfu_enc_key_record_zeroize = enc_key_api.ra8_dfu_enc_key_record_zeroize;
    pub const ra8_dfu_enc_key_provision_otp = enc_key_api.ra8_dfu_enc_key_provision_otp;
    pub const ra8_dfu_enc_key_reset_host_otp = enc_key_api.ra8_dfu_enc_key_reset_host_otp;

    pub fn ra8_rot_trailer_after(image_base: ?*const anyopaque, body_len: u32) ?*const anyopaque {
        return @ptrCast(rot_api.ra8_rot_trailer_after(image_base, body_len));
    }
    pub fn ra8_rot_verify_image(body: ?[*]const u8, body_len: u32, trailer: ?*const anyopaque) u16 {
        return rot_api.ra8_rot_verify_image(body, body_len, @ptrCast(@alignCast(trailer)));
    }
    pub fn ra8_rot_trailer_image_version(trailer: ?*const anyopaque) u32 {
        return rot_api.ra8_rot_trailer_image_version(@ptrCast(@alignCast(trailer)));
    }
    pub const ra8_rot_root_public_key = rot_api.ra8_rot_root_public_key;

    pub fn ra8_rot_antirollback_default_store() *const anyopaque {
        return @ptrCast(antirollback_api.ra8_rot_antirollback_default_store());
    }
    pub fn ra8_rot_antirollback_verify(store: ?*const anyopaque, image_version: u32) u16 {
        return antirollback_api.ra8_rot_antirollback_verify(@ptrCast(@alignCast(store)), image_version);
    }
    pub fn ra8_rot_antirollback_verify_no_commit(store: ?*const anyopaque, image_version: u32) u16 {
        return antirollback_api.ra8_rot_antirollback_verify_no_commit(@ptrCast(@alignCast(store)), image_version);
    }

    pub fn ra8_dfu_enc_classify_image(slot_base: ?*const anyopaque, body_len: u32) u8 {
        return dfu_decrypt_api.ra8_dfu_enc_classify_image(slot_base, body_len);
    }
    pub fn ra8_dfu_decrypt_copy_and_verify(slot_base: ?*const anyopaque, body_len: u32, run_dst: ?[*]u8, run_dst_cap: u32, key_provider: ?*const anyopaque, out_img_version: ?*u32) u16 {
        return dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(slot_base, body_len, run_dst, run_dst_cap, key_provider, out_img_version);
    }
    pub const ra8_dfu_decrypt_zeroize = dfu_decrypt_api.ra8_dfu_decrypt_zeroize;
    pub const ra8_dfu_enc_envelope_validate = dfu_decrypt_api.ra8_dfu_enc_envelope_validate;
    pub const ra8_dfu_enc_envelope_after = dfu_decrypt_api.ra8_dfu_enc_envelope_after;
    pub const ra8_dfu_enc_rot_trailer_after = dfu_decrypt_api.ra8_dfu_enc_rot_trailer_after;
    pub const ra8_dfu_decrypt_set_crypto = dfu_decrypt_api.ra8_dfu_decrypt_set_crypto;
    pub const ra8_dfu_decrypt_set_key_provider = dfu_decrypt_api.ra8_dfu_decrypt_set_key_provider;
    pub const ra8_dfu_decrypt_body_with_key = dfu_decrypt_api.ra8_dfu_decrypt_body_with_key;
};
