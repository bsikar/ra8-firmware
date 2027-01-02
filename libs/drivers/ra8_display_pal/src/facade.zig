//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module root for `ra8_display_pal` (zero `export fn` / `extern fn` emissions).

pub const core = @import("internal/root.zig");
pub const pal = @import("ra8_display_pal.zig");
pub const lcd = @import("ra8_display_pal_lcd.zig");
pub const eink = @import("ra8_display_pal_eink.zig");
pub const backlight = @import("ra8_display_pal_backlight.zig");

pub const Rect = core.Rect;
pub const Caps = core.Caps;
pub const Fb = core.Fb;
pub const Policy = core.Policy;
pub const Decision = core.Decision;
pub const BackendIface = pal.BackendIface;
pub const Config = pal.Config;
pub const Handle = pal.Handle;
pub const backend_lcd_ra8_glcdc = lcd.backend_lcd_ra8_glcdc;
pub const backend_eink_it8951 = eink.backend_eink_it8951;

pub const display_init = pal.display_init;
pub const display_get_caps = pal.display_get_caps;
pub const display_get_framebuffer = pal.display_get_framebuffer;
pub const display_flush = pal.display_flush;
pub const display_clear = pal.display_clear;
pub const display_deinit = pal.display_deinit;
pub const display_full_rect = pal.display_full_rect;
pub const display_policy_init = pal.display_policy_init;
pub const display_policy_decide = pal.display_policy_decide;
pub const LcdBoardHooks = lcd.LcdBoardHooks;
pub const GlcdcTiming = lcd.GlcdcTiming;
pub const er_tft070_6_timing = lcd.er_tft070_6_timing;
pub const GptPwmAdapter = backlight.GptPwmAdapter;
pub const GptBacklightCfg = backlight.GptBacklightCfg;
pub const display_pal_bind_glcdc = lcd.display_pal_bind_glcdc;
pub const display_pal_bind_glcdc_with_hooks = lcd.display_pal_bind_glcdc_with_hooks;
pub const ra8_display_pal_eink_luma_from_rgb565 = eink.ra8_display_pal_eink_luma_from_rgb565;

pub const abi = struct {
    pub const display_init = pal.display_init;
    pub const display_get_caps = pal.display_get_caps;
    pub const display_get_framebuffer = pal.display_get_framebuffer;
    pub const display_flush = pal.display_flush;
    pub const display_clear = pal.display_clear;
    pub const display_deinit = pal.display_deinit;
    pub const display_full_rect = pal.display_full_rect;
    pub const display_policy_init = pal.display_policy_init;
    pub const display_policy_decide = pal.display_policy_decide;
    pub const display_pal_bind_glcdc = lcd.display_pal_bind_glcdc;
    pub const ra8_display_pal_eink_luma_from_rgb565 = eink.ra8_display_pal_eink_luma_from_rgb565;
};
