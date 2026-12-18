//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `libs/fw_ota`: exposes the OTA ABI structs,
//! state constants, and extern C ABI entry points without exporting symbols.

pub const internal = @import("internal/root.zig");

pub const err = internal.err;
pub const state = internal.state;

pub const chunk_bytes = internal.chunk_bytes;
pub const manifest_max_bytes = internal.manifest_max_bytes;
pub const sha256_bytes = internal.sha256_bytes;
pub const signature_max_bytes = internal.signature_max_bytes;
pub const url_max_bytes = internal.url_max_bytes;
pub const version_str_bytes = internal.version_str_bytes;
pub const max_image_bytes = internal.max_image_bytes;

pub const NetIface = internal.NetIface;
pub const CryptoIface = internal.CryptoIface;
pub const FlashIface = internal.FlashIface;
pub const Cfg = internal.Cfg;
pub const Manifest = internal.Manifest;
pub const Progress = internal.Progress;

pub const abi = struct {
    pub extern fn fw_ota_init(cfg: ?*const Cfg) callconv(.c) u16;
    pub extern fn fw_ota_deinit() callconv(.c) u16;
    pub extern fn fw_ota_get_state() callconv(.c) u8;
    pub extern fn fw_ota_check_for_update(out_manifest: ?*Manifest) callconv(.c) u16;
    pub extern fn fw_ota_download_to_inactive_bank(manifest: ?*const Manifest) callconv(.c) u16;
    pub extern fn fw_ota_verify_signature(manifest: ?*const Manifest) callconv(.c) u16;
    pub extern fn fw_ota_commit_and_reboot() callconv(.c) u16;
    pub extern fn fw_ota_run_step() callconv(.c) u16;
    pub extern fn fw_ota_run_full_update() callconv(.c) u16;
};
