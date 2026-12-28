//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `drw_mve` forwarding to `direct/drw_mve.zig`.

const impl = @import("direct/drw_mve.zig");
const mve = @import("internal/drw_mve.zig");

export fn ra8_drw_mve_rgb888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return impl.ra8_drw_mve_rgb888_to_rgb565(src, dst, pixel_count);
}

export fn ra8_drw_mve_gray8_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return impl.ra8_drw_mve_gray8_to_rgb565(src, dst, pixel_count);
}

export fn ra8_drw_mve_rgba8888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return impl.ra8_drw_mve_rgba8888_to_rgb565(src, dst, pixel_count);
}

export fn ra8_drw_mve_convert_rect_to_rgb565(conv: ?*const mve.RectConv) u16 {
    return impl.ra8_drw_mve_convert_rect_to_rgb565(conv);
}

export fn ra8_drw_mve_is_hardware_enabled() bool {
    return impl.ra8_drw_mve_is_hardware_enabled();
}
