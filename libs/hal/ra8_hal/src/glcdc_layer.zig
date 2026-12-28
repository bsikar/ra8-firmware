//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `glcdc_layer` (kept external symbols only; pure-Zig implementation in `direct/glcdc_layer.zig`).

const impl = @import("direct/glcdc_layer.zig");
const layer = @import("internal/glcdc_layer.zig");

export fn ra8_glcdc_set_layer2(cfg: ?*const layer.Layer2Cfg) u16 {
    return impl.ra8_glcdc_set_layer2(cfg);
}

export fn ra8_glcdc_set_blend(mode: u8, global_alpha: u8) u16 {
    return impl.ra8_glcdc_set_blend(mode, global_alpha);
}

export fn ra8_glcdc_set_background_color(argb: u32) u16 {
    return impl.ra8_glcdc_set_background_color(argb);
}

export fn ra8_glcdc_layer1_show(fb_addr: usize) u16 {
    return impl.ra8_glcdc_layer1_show(fb_addr);
}
