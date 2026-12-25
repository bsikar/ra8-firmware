//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_display_pal` (zero `export fn` emissions).

pub const internal = @import("internal/root.zig");
pub const backlight = @import("internal/backlight.zig");
pub const Rect = internal.Rect;
pub const Caps = internal.Caps;
pub const Fb = internal.Fb;
pub const Policy = internal.Policy;
pub const Decision = internal.Decision;
pub const CfgView = internal.CfgView;
pub const BacklightPolicy = backlight.BacklightPolicy;
pub const BacklightPolicyCfg = backlight.BacklightPolicyCfg;
pub const BacklightPolicyDecision = backlight.BacklightPolicyDecision;

pub const BackendIface = extern struct {
    init: ?*const fn (cfg: ?*const Config, out_ctx: ?*?*anyopaque) callconv(.c) u16 = null,
    get_caps: ?*const fn (ctx: ?*const anyopaque, out: ?*Caps) callconv(.c) u16 = null,
    get_framebuffer: ?*const fn (ctx: ?*anyopaque, out: ?*Fb) callconv(.c) u16 = null,
    flush: ?*const fn (ctx: ?*anyopaque, rect: Rect, hint: u8) callconv(.c) u16 = null,
    clear: ?*const fn (ctx: ?*anyopaque, color: u32) callconv(.c) u16 = null,
    deinit: ?*const fn (ctx: ?*anyopaque) callconv(.c) u16 = null,
};

pub const Config = extern struct {
    iface: ?*const BackendIface = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
    panel_timing: ?*const anyopaque = null,
};

pub const Handle = extern struct {
    iface: ?*const BackendIface = null,
    ctx: ?*anyopaque = null,
};

pub const abi = struct {
    pub extern fn display_init(cfg: ?*const Config, out_handle: ?*?*Handle) callconv(.c) u16;
    pub extern fn display_get_caps(d: ?*const Handle, out: ?*Caps) callconv(.c) u16;
    pub extern fn display_get_framebuffer(d: ?*const Handle, out: ?*Fb) callconv(.c) u16;
    pub extern fn display_flush(d: ?*const Handle, rect: Rect, hint: u8) callconv(.c) u16;
    pub extern fn display_clear(d: ?*const Handle, color: u32) callconv(.c) u16;
    pub extern fn display_deinit(d: ?*const Handle) callconv(.c) u16;
    pub extern fn display_full_rect(d: ?*const Handle) callconv(.c) Rect;
    pub extern fn display_policy_init(p: ?*Policy, kind: u8, clean_every: u16) callconv(.c) u16;
    pub extern fn display_policy_decide(p: ?*Policy, event: u8, out: ?*Decision) callconv(.c) u16;
    pub extern fn display_policy_full_rect(w: u16, h: u16, out: ?*Rect) callconv(.c) u16;
    pub extern fn display_backlight_percent_to_q16(percent: u8, out_q16: ?*u32) callconv(.c) u16;
    pub extern fn display_backlight_init(dev: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) u16;
    pub extern fn display_backlight_deinit(dev: ?*anyopaque) callconv(.c) u16;
    pub extern fn display_backlight_set_brightness(dev: ?*anyopaque, percent: u8) callconv(.c) u16;
    pub extern fn display_backlight_apply_decision(dev: ?*anyopaque, decision: ?*const BacklightPolicyDecision) callconv(.c) u16;
    pub extern fn display_backlight_policy_init(policy: ?*BacklightPolicy, cfg: ?*const BacklightPolicyCfg, now_ms: u32) callconv(.c) u16;
    pub extern fn display_backlight_policy_activity(policy: ?*BacklightPolicy, now_ms: u32, out: ?*BacklightPolicyDecision) callconv(.c) u16;
    pub extern fn display_backlight_policy_step(policy: ?*BacklightPolicy, now_ms: u32, out: ?*BacklightPolicyDecision) callconv(.c) u16;
    pub extern fn display_pal_bind_glcdc(out: ?*?*Handle, fb: ?*const anyopaque, timing: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_display_pal_eink_luma_from_rgb565(px: u16) callconv(.c) u8;
};
