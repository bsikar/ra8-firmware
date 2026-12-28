//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `dmac` (kept external symbols only; pure-Zig implementation in `direct/dmac.zig`).

const impl = @import("direct/dmac.zig");
const dma = @import("internal/dma.zig");

export fn ra8_dmac_start(channel: u8, cfg: ?*const dma.Config) u16 {
    return impl.ra8_dmac_start(channel, cfg);
}

export fn ra8_dmac_stop(channel: u8) u16 {
    return impl.ra8_dmac_stop(channel);
}

export fn ra8_dmac_start_block(channel: u8, cfg: ?*const dma.Config) u16 {
    return impl.ra8_dmac_start_block(channel, cfg);
}

export fn ra8_dmac_software_trigger(channel: u8) u16 {
    return impl.ra8_dmac_software_trigger(channel);
}

export fn ra8_dmac_wait_idle(channel: u8, poll_limit: u32) u16 {
    return impl.ra8_dmac_wait_idle(channel, poll_limit);
}
