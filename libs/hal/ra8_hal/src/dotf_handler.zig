//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for DOTF handler attach and dispatch (RA8FW-834). s_dotf_fn and
//! s_dotf_ctx are defined here under their C names; dotf_life.zig clears
//! them in init/deinit through extern declarations.

const common = @import("hal_common.zig");
const handler = @import("internal/dotf_handler.zig");

/// Active event callback; null means none.
export var ra8_dotf_fn: ?handler.EventFn = null;
/// Context handed to s_dotf_fn.
export var ra8_dotf_ctx: ?*anyopaque = null;

export fn ra8_dotf_attach_handler(f: ?handler.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    ra8_dotf_fn = f;
    ra8_dotf_ctx = ctx;
    return common.ok;
}

export fn ra8_dotf_dispatch(channel: u8) void {
    handler.dispatch(ra8_dotf_fn, ra8_dotf_ctx, channel);
}
