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
export var ra8_gwca_fn: ?ev.EventFn = null;
/// Context handed to s_gwca_fn.
export var ra8_gwca_ctx: ?*anyopaque = null;

fn regs() *volatile ev.Regs {
    return @ptrFromInt(gwca0_base);
}

export fn ra8_eth_gwca_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        common.logError(tag, "out_mask must not be nullptr");
        return common.err_null_ptr;
    };
    out.* = regs().sts;
    return common.ok;
}

export fn ra8_eth_gwca_clear_status(mask: u32) u16 {
    ev.clearStatus(regs(), mask);
    return common.ok;
}

export fn ra8_eth_gwca_attach_handler(f: ?ev.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    ra8_gwca_fn = f;
    ra8_gwca_ctx = ctx;
    return common.ok;
}

export fn ra8_eth_gwca_dispatch() void {
    ev.dispatch(regs(), ra8_gwca_fn, ra8_gwca_ctx);
}
