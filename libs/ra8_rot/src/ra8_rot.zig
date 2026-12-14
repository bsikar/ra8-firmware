//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_rot` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_dfu_enc_key_default_provider() callconv(.c) *const anyopaque;
    pub extern fn ra8_dfu_enc_key_load(provider: ?*const anyopaque, slot_id: u32, out_slot: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_dfu_enc_key_zeroize(slot: ?*anyopaque) callconv(.c) void;
    pub extern fn ra8_rot_trailer_after(image_base: ?*const anyopaque, body_len: u32) callconv(.c) ?*const anyopaque;
    pub extern fn ra8_rot_verify_image(body: ?[*]const u8, body_len: u32, trailer: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_rot_trailer_image_version(trailer: ?*const anyopaque) callconv(.c) u32;
    pub extern fn ra8_rot_antirollback_default_store() callconv(.c) *const anyopaque;
    pub extern fn ra8_rot_antirollback_verify(store: ?*const anyopaque, image_version: u32) callconv(.c) u16;
    pub extern fn ra8_rot_antirollback_verify_no_commit(store: ?*const anyopaque, image_version: u32) callconv(.c) u16;
    pub extern fn ra8_dfu_enc_classify_image(slot_base: ?*const anyopaque, body_len: u32) callconv(.c) u8;
    pub extern fn ra8_dfu_decrypt_copy_and_verify(slot_base: ?*const anyopaque, body_len: u32, run_dst: ?[*]u8, run_dst_cap: u32, key_provider: ?*const anyopaque, out_img_version: ?*u32) callconv(.c) u16;
    pub extern fn ra8_dfu_decrypt_zeroize(buf: ?[*]u8, len: u32) callconv(.c) void;
};
