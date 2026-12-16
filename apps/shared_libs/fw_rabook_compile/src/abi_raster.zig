//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI export for `fw_rabook_raster_encode` (`inc/fw_rabook_raster.h`).

const t = @import("rabook_types");
const impl = @import("fw_rabook_raster.zig");

pub export fn fw_rabook_raster_encode(
    source_opt: ?[*]const u8,
    source_size: usize,
    max_edge: u16,
    pixel_format: u8,
    ws_opt: ?*t.RasterWorkspace,
    encoded_opt: ?[*]u8,
    encoded_cap: usize,
    result_opt: ?*t.RasterResult,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_raster_encode(source_opt, source_size, max_edge, pixel_format, ws_opt, encoded_opt, encoded_cap, result_opt);
}
