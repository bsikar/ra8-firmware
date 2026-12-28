//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for DOTF handler attach and dispatch (RA8FW-834). s_dotf_fn and
//! s_dotf_ctx are defined here under their C names; dotf_life.zig clears
//! them in init/deinit through extern declarations.

const common = @import("hal_common.zig");
const handler = @import("internal/dotf_handler.zig");

/// Active event callback; null means none.
pub const ra8_dotf_fn_slot = common.SharedVar(?handler.EventFn, "__ra8_hal_dotf_handler_ra8_dotf_fn", null);
/// Context handed to s_dotf_fn.
pub const ra8_dotf_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_dotf_handler_ra8_dotf_ctx", null);

pub fn ra8_dotf_attach_handler(f: ?handler.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    ra8_dotf_fn_slot.ptr().* = f;
    ra8_dotf_ctx_slot.ptr().* = ctx;
    return common.ok;
}

pub fn ra8_dotf_dispatch(channel: u8) void {
    handler.dispatch(ra8_dotf_fn_slot.ptr().*, ra8_dotf_ctx_slot.ptr().*, channel);
}
