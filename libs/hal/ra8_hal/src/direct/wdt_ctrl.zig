//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for WDT0/WDT1 init, refresh, status, blocking clear, and
//! counter reads (RA8FW-891, RA8FW-2083).
//! HUM Ch 27.2.1 "WDTRR" p 1257, Ch 27.2.3 "WDTSR" pp 1260-1261.

const common = @import("../hal_common.zig");
const ctrl = @import("../internal/wdt_ctrl.zig");

pub const Cfg = ctrl.Cfg;

const tag = "WDT";
const clear_max_polls: u32 = 0x4000;

const Regs = struct {
    base: usize,

    fn wdtrr(self: Regs) *volatile u8 {
        return @ptrFromInt(self.base + 0x00);
    }
    fn wdtcr(self: Regs) *volatile u16 {
        return @ptrFromInt(self.base + 0x02);
    }
    fn wdtsr(self: Regs) *volatile u16 {
        return @ptrFromInt(self.base + 0x04);
    }
    fn wdtrcr(self: Regs) *volatile u8 {
        return @ptrFromInt(self.base + 0x06);
    }
    fn wdtcstpr(self: Regs) *volatile u8 {
        return @ptrFromInt(self.base + 0x08);
    }
    /// The 0x00 / 0xFF pair arms the counter in register-start mode.
    fn refresh(self: Regs) void {
        self.wdtrr().* = 0x00;
        self.wdtrr().* = 0xFF;
    }
};

const wdt0: Regs = .{ .base = 0x4020_2600 };
const wdt1: Regs = .{ .base = 0x4020_2700 };

fn regsFor(which: u8) ?Regs {
    return switch (which) {
        0 => wdt0,
        1 => wdt1,
        else => null,
    };
}

fn nullOut(message: [:0]const u8) u16 {
    common.logError(tag, message);
    return common.err_null_ptr;
}

pub fn ra8_wdt_init_for(which: u8, cfg_ptr: ?*const ctrl.Cfg) u16 {
    const cfg = (cfg_ptr orelse return nullOut("cfg must not be nullptr")).*;
    const w = regsFor(which) orelse return common.err_invalid_arg;
    if (!ctrl.valid(cfg)) return common.err_invalid_arg;
    w.wdtcr().* = ctrl.packWdtcr(cfg);
    w.wdtrcr().* = ctrl.rcr(cfg);
    w.wdtcstpr().* = ctrl.cstpr(cfg);
    w.refresh();
    common.logInfo(tag, "wdt_init armed");
    return common.ok;
}

pub fn ra8_wdt_init(cfg_ptr: ?*const ctrl.Cfg) u16 {
    return ra8_wdt_init_for(0, cfg_ptr);
}

pub fn ra8_wdt_refresh_deferred() void {
    wdt0.refresh();
}

pub fn ra8_wdt_refresh_for(which: u8) u16 {
    const w = regsFor(which) orelse return common.err_invalid_arg;
    w.refresh();
    return common.ok;
}

pub fn ra8_wdt_get_status_for(which: u8, out_mask: ?*u16) u16 {
    const out = out_mask orelse return nullOut("out_mask must not be nullptr");
    const w = regsFor(which) orelse return common.err_invalid_arg;
    out.* = w.wdtsr().* & ctrl.status_all;
    return common.ok;
}

pub fn ra8_wdt_get_status(out_mask: ?*u16) u16 {
    return ra8_wdt_get_status_for(0, out_mask);
}

/// UNDFF / REFEF are write-0-to-clear (HUM Ch 27.2.3 pp 1260-1261);
/// CNTVAL[13:0] is read-only. Writing 0 clears both flags without an RMW.
pub fn ra8_wdt_clear_status_for(which: u8) u16 {
    const w = regsFor(which) orelse return common.err_invalid_arg;
    w.wdtsr().* = 0;
    return common.ok;
}

pub fn ra8_wdt_clear_status() u16 {
    return ra8_wdt_clear_status_for(0);
}

/// W0C-safe blocking clear: write 0 only to targeted bits in `mask` and 1
/// to un-cleared W0C flags so a concurrent fault flag is never wiped.
pub fn ra8_wdt_clear_status_blocking_for(which: u8, mask: u16) u16 {
    const w = regsFor(which) orelse return common.err_invalid_arg;
    if (!ctrl.clearMaskValid(mask)) return common.err_invalid_arg;
    if (mask == 0) return common.ok;
    const sr = w.wdtsr();
    const w0c_val = ctrl.status_all & ~mask;
    var poll: u32 = 0;
    while (poll < clear_max_polls) : (poll += 1) {
        sr.* = w0c_val;
        const cond = sr.* & mask == 0;
        const cleared = common.mmioPoll(sr, poll, cond);
        if (cleared) return common.ok;
    }
    common.logError(tag, "wdt_clear_status_blocking timed out");
    return common.err_hw_timeout;
}

pub fn ra8_wdt_clear_status_blocking(mask: u16) u16 {
    return ra8_wdt_clear_status_blocking_for(0, mask);
}

pub fn ra8_wdt_get_counter_for(which: u8, out_count: ?*u16) u16 {
    const out = out_count orelse return nullOut("out_count must not be nullptr");
    const w = regsFor(which) orelse return common.err_invalid_arg;
    out.* = w.wdtsr().* & ctrl.counter_mask;
    return common.ok;
}

pub fn ra8_wdt_get_counter(out_count: ?*u16) u16 {
    return ra8_wdt_get_counter_for(0, out_count);
}
