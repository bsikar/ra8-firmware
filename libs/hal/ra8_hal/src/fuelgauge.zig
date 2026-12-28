//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `fuelgauge` (kept external symbols only; pure-Zig implementation in `direct/fuelgauge.zig`).

const impl = @import("direct/fuelgauge.zig");
const fg = @import("internal/fuelgauge.zig");

export fn ra8_fuelgauge_open(handle: ?*fg.Handle, cfg: ?*const fg.Cfg) u16 {
    return impl.ra8_fuelgauge_open(handle, cfg);
}

export fn ra8_fuelgauge_read(handle: ?*fg.Handle, out: ?*fg.State) u16 {
    return impl.ra8_fuelgauge_read(handle, out);
}
