//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Decryption-On-The-Fly (DOTF).

const ctrl_mod = @import("../internal/dotf_ctrl.zig");
const handler_mod = @import("../internal/dotf_handler.zig");
const key_mod = @import("../internal/dotf_key.zig");
const state_mod = @import("../internal/dotf_state.zig");

pub const key_size_128: u32 = ctrl_mod.key_size_128;
pub const key_size_192: u32 = ctrl_mod.key_size_192;
pub const key_size_256: u32 = ctrl_mod.key_size_256;

pub const sca_off: u8 = ctrl_mod.sca_off;
pub const sca_standard: u8 = ctrl_mod.sca_standard;
pub const sca_max: u8 = ctrl_mod.sca_max;

pub const Region = state_mod.Region;
pub const KeyHandle = state_mod.KeyHandle;
pub const OpenCfg = extern struct {
    channel: u8 = 0,
    key: KeyHandle = .{},
    iv_words: [4]u32 = @splat(0),
    region: Region = .{},
    sca_level: u8 = 0,
    enable_after: bool = false,
};
pub const Iv = key_mod.Iv;
pub const EventFn = handler_mod.EventFn;

pub const ra8_dotf_init = @import("../dotf_life.zig").ra8_dotf_init;
pub const ra8_dotf_deinit = @import("../dotf_life.zig").ra8_dotf_deinit;
const dotf_ctrl_unit = @import("../dotf_ctrl.zig");
const dotf_key_unit = @import("../dotf_key.zig");
const dotf_power_unit = @import("../dotf_power.zig");
const dotf_region_unit = @import("../dotf_region.zig");
pub fn ra8_dotf_set_region(channel: u8, region: ?*const Region) u16 {
    return dotf_region_unit.ra8_dotf_set_region(channel, @ptrCast(region));
}
pub const ra8_dotf_select_region = dotf_region_unit.ra8_dotf_select_region;
pub fn ra8_dotf_get_active_region(channel: u8, region: ?*Region) u16 {
    return dotf_region_unit.ra8_dotf_get_active_region(channel, @ptrCast(region));
}
pub fn ra8_dotf_install_key(channel: u8, handle: ?*const KeyHandle) u16 {
    return dotf_key_unit.ra8_dotf_install_key(channel, @ptrCast(handle));
}
pub fn ra8_dotf_rotate_key(channel: u8, new_handle: ?*const KeyHandle, iv_words: ?[*]const u32) u16 {
    const iv: ?*const [4]u32 = if (iv_words) |p| @ptrCast(p) else null;
    return dotf_key_unit.ra8_dotf_rotate_key(channel, @ptrCast(new_handle), iv);
}
pub fn ra8_dotf_set_iv(channel: u8, iv_words: ?[*]const u32) u16 {
    const iv: ?*const [4]u32 = if (iv_words) |p| @ptrCast(p) else null;
    return dotf_key_unit.ra8_dotf_set_iv(channel, iv);
}
pub const ra8_dotf_enable = dotf_ctrl_unit.ra8_dotf_enable;
pub const ra8_dotf_disable = dotf_ctrl_unit.ra8_dotf_disable;
pub const ra8_dotf_set_sca_level = dotf_ctrl_unit.ra8_dotf_set_sca_level;
pub const ra8_dotf_set_key_size = dotf_ctrl_unit.ra8_dotf_set_key_size;
pub const ra8_dotf_run_self_test = @import("../direct/dotf_status.zig").ra8_dotf_run_self_test;
pub const ra8_dotf_get_status = @import("../direct/dotf_status.zig").ra8_dotf_get_status;
pub const ra8_dotf_clear_status = @import("../dotf_state.zig").ra8_dotf_clear_status;
pub const ra8_dotf_attach_handler = @import("../dotf_handler.zig").ra8_dotf_attach_handler;
pub const ra8_dotf_dispatch = @import("../dotf_handler.zig").ra8_dotf_dispatch;
pub fn ra8_dotf_open(cfg: ?*const OpenCfg) u16 {
    return dotf_power_unit.ra8_dotf_open(@ptrCast(cfg));
}
pub const ra8_dotf_close = dotf_power_unit.ra8_dotf_close;
pub const ra8_dotf_set_region_window = dotf_power_unit.ra8_dotf_set_region_window;
pub const ra8_dotf_enter_stop = dotf_power_unit.ra8_dotf_enter_stop;
pub const ra8_dotf_exit_stop = dotf_power_unit.ra8_dotf_exit_stop;
