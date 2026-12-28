//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `sci_dma_isr` (kept external symbols only; pure-Zig implementation in `direct/sci_dma_isr.zig`).

const impl = @import("direct/sci_dma_isr.zig");

export fn ra8_sci_dispatch_txi(channel: u8) void {
    impl.ra8_sci_dispatch_txi(channel);
}

export fn ra8_sci_dispatch_rxi(channel: u8) void {
    impl.ra8_sci_dispatch_rxi(channel);
}

export fn ra8_sci_dispatch_eri(channel: u8) void {
    impl.ra8_sci_dispatch_eri(channel);
}
