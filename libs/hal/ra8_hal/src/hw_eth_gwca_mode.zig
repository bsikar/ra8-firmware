//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig MMIO helpers for GWCA operation mode & AXI init.

const common = @import("hal_common.zig");
const m = @import("internal/eth_gwca_mode.zig");

const tag = "ETHGWC";
const gwca0_base: usize = 0x403CE000;
const off_gwarirm: usize = 0x0000;
const off_gwmc: usize = 0x0004;
const off_gwms: usize = 0x0008;

const Hw = struct {
    pub fn eval(_: Hw, reg: *volatile u32, iter: u32, cond: bool) bool {
        return common.waitEval(reg, iter, cond);
    }
    pub fn logError(_: Hw, msg: [:0]const u8) void {
        common.logError(tag, msg);
    }
};

fn gwcaReg(off: usize) *volatile u32 {
    return @ptrFromInt(gwca0_base + off);
}

pub fn setOperationMode(mode: u32) u16 {
    return m.setMode(Hw{}, gwcaReg(off_gwmc), gwcaReg(off_gwms), mode);
}

pub fn axiInit() u16 {
    return m.axiInit(Hw{}, gwcaReg(off_gwarirm));
}
