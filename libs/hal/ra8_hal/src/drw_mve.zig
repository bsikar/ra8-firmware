//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_drw_mve.c (RA8FW-1525): Helium MVE pixel-format converters.

const common = @import("hal_common.zig");
const mve = @import("internal/drw_mve.zig");

const tag = "DRW";

const C = struct {
    pub fn logError(_: C, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_drw_mve_rgb888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return mve.rgb888ToRgb565(C{}, src, dst, pixel_count);
}

export fn ra8_drw_mve_gray8_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return mve.gray8ToRgb565(C{}, src, dst, pixel_count);
}

export fn ra8_drw_mve_rgba8888_to_rgb565(src: ?[*]const u8, dst: ?[*]u16, pixel_count: u32) u16 {
    return mve.rgba8888ToRgb565(C{}, src, dst, pixel_count);
}

export fn ra8_drw_mve_convert_rect_to_rgb565(conv: ?*const mve.RectConv) u16 {
    return mve.convertRectToRgb565(C{}, conv);
}

export fn ra8_drw_mve_is_hardware_enabled() bool {
    return mve.isHardwareEnabled();
}
