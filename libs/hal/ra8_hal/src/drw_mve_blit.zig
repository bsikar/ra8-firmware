//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `drw_mve_blit` forwarding to `direct/drw_mve_blit.zig`.

const impl = @import("direct/drw_mve_blit.zig");
const blit_mod = @import("internal/drw_mve_blit.zig");

export fn ra8_drw_mve_blit_band(blit: ?*const blit_mod.BandBlit) u16 {
    return impl.ra8_drw_mve_blit_band(blit);
}
