// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Typed Zig facade for `apps/shared_libs/fw_zoom` (no `export fn`).

const core = @import("zoom_abi_core.zig");

pub const zoom = core.zoom;
pub const book = core.book;
pub const mem = core.mem;
pub const popup = core.popup;
pub const render = core.render;
pub const tiles = core.tiles;
pub const For = core.For;
pub const RealSeams = core.RealSeams;

pub const Err = zoom.Err;
pub const View = zoom.View;
pub const Source = zoom.Source;
pub const Cfg = zoom.Cfg;
pub const Rect = zoom.Rect;
pub const Present = zoom.Present;
pub const Scratch = zoom.Scratch;
pub const Popup = popup.Popup;
pub const PopupCfg = popup.PopupCfg;
pub const PopupZone = popup.PopupZone;
pub const PopupAction = popup.PopupAction;
pub const MemSrc = mem.MemSrc;

pub const abi = struct {
    pub extern fn zoom_mem_src_init(out: ?*MemSrc, pixels: ?[*]const u8, width: u32, height: u32, stride: u32) callconv(.c) Err;
    pub extern fn zoom_mem_src_bind(src: ?*const MemSrc, out: ?*Source) callconv(.c) Err;
    pub extern fn zoom_popup_open(p: ?*Popup, cfg: ?*const PopupCfg) callconv(.c) Err;
    pub extern fn zoom_popup_close(p: ?*Popup) callconv(.c) Err;
    pub extern fn zoom_popup_active(p: ?*const Popup) callconv(.c) bool;
    pub extern fn zoom_popup_tick(p: ?*Popup, now_ms: u32) callconv(.c) bool;
    pub extern fn zoom_popup_tap(p: ?*Popup, x: i32, y: i32, now_ms: u32, out_action: ?*PopupAction) callconv(.c) Err;
    pub extern fn zoom_popup_present(p: ?*Popup, out: ?*Present) callconv(.c) Err;
    pub extern fn zoom_popup_render(p: ?*Popup) callconv(.c) Err;
};
