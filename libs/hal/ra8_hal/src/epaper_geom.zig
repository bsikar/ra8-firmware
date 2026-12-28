//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `epaper_geom` forwarding to `direct/epaper_geom.zig`.

const impl = @import("direct/epaper_geom.zig");
const geom = @import("internal/epaper_geom.zig");

export fn ra8_epaper_bits_per_pixel(pf: u8) u8 {
    return impl.ra8_epaper_bits_per_pixel(pf);
}

export fn ra8_epaper_image_bytes(area: ?*const geom.Area, pf: u8, out_bytes: ?*usize) u16 {
    return impl.ra8_epaper_image_bytes(area, pf, out_bytes);
}

export fn ra8_epaper_area_is_aligned(area: ?*const geom.Area, pf: u8) bool {
    return impl.ra8_epaper_area_is_aligned(area, pf);
}

export fn ra8_epaper_align_area(area: ?*geom.Area, pf: u8, panel_width: u16) u16 {
    return impl.ra8_epaper_align_area(area, pf, panel_width);
}

export fn ra8_epaper_waveform_cfg_for_lut(lut_version: ?[*:0]const u8, out_cfg: ?*geom.Waveform) u16 {
    return impl.ra8_epaper_waveform_cfg_for_lut(lut_version, out_cfg);
}

export fn ra8_epaper_validate_cfg(cfg: ?*const geom.Cfg) u16 {
    return impl.ra8_epaper_validate_cfg(cfg);
}

export fn ra8_epaper_geometry_agrees(info: ?*const geom.InfoHead, cfg: ?*const geom.Cfg) bool {
    return impl.ra8_epaper_geometry_agrees(info, cfg);
}
