//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `glcdc` (kept external symbols only; pure-Zig implementation in `direct/glcdc.zig`).

const impl = @import("direct/glcdc.zig");
const glcdc = @import("internal/glcdc.zig");

export fn ra8_glcdc_init(cfg: ?*const glcdc.Config) u16 {
    return impl.ra8_glcdc_init(cfg);
}

export fn ra8_glcdc_start(enable: bool) u16 {
    return impl.ra8_glcdc_start(enable);
}

export fn ra8_glcdc_deinit() u16 {
    return impl.ra8_glcdc_deinit();
}

export fn ra8_glcdc_get_status(out_mask: ?*u32) u16 {
    return impl.ra8_glcdc_get_status(out_mask);
}
