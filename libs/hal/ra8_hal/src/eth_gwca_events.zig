//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for GWCA status, handler attach and dispatch (RA8FW-847). s_gwca_fn
//! and s_gwca_ctx are defined here under their C names; eth_gwca_life.zig
//! clears them in init and deinit through extern declarations.

const common = @import("hal_common.zig");
const ev = @import("internal/eth_gwca_events.zig");

const tag = "ETHGWC";
/// `k_ra8_gwca0_base_addr`.
const gwca0_base: usize = 0x403CE000;

/// Active event callback; null means none.
pub const ra8_gwca_fn_slot = common.SharedVar(?ev.EventFn, "__ra8_hal_eth_gwca_events_ra8_gwca_fn", null);
/// Context handed to s_gwca_fn.
pub const ra8_gwca_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_eth_gwca_events_ra8_gwca_ctx", null);

fn regs() *volatile ev.Regs {
    return @ptrFromInt(gwca0_base);
}

pub fn ra8_eth_gwca_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        common.logError(tag, "out_mask must not be nullptr");
        return common.err_null_ptr;
    };
    out.* = regs().sts;
    return common.ok;
}

pub fn ra8_eth_gwca_clear_status(mask: u32) u16 {
    ev.clearStatus(regs(), mask);
    return common.ok;
}

pub fn ra8_eth_gwca_attach_handler(f: ?ev.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    ra8_gwca_fn_slot.ptr().* = f;
    ra8_gwca_ctx_slot.ptr().* = ctx;
    return common.ok;
}

pub fn ra8_eth_gwca_dispatch() void {
    ev.dispatch(regs(), ra8_gwca_fn_slot.ptr().*, ra8_gwca_ctx_slot.ptr().*);
}
