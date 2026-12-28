//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `sci_ctl` (kept external symbols only; pure-Zig implementation in `direct/sci_ctl.zig`).

const impl = @import("direct/sci_ctl.zig");
const sd = @import("internal/sci_dma_isr.zig");

export fn ra8_sci_attach_rx_handler(channel: u8, f: ?sd.RxFn, ctx: ?*anyopaque) u16 {
    return impl.ra8_sci_attach_rx_handler(channel, f, ctx);
}
