//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for GWCA LINKFIX install and bring-up (RA8FW-850). The J-Link step
//! globals are defined here as plain Zig vars; eth_gwca_open.zig
//! updates `gwca_open_step` and `gwca_pre_step` directly.

const common = @import("hal_common.zig");
const hw_mode = @import("hw_eth_gwca_mode.zig");
const q = @import("internal/eth_gwca_queue.zig");
const b = @import("internal/eth_gwca_bringup.zig");

const tag = "ETHGWC";
/// GWCA0 base address and GWDCBAC0/1 register offsets.
const gwca0_base: usize = 0x403CE000;
const off_gwdcbac0: usize = 0x0194;
const off_gwdcbac1: usize = 0x0198;

/// Read by J-Link only; firmware never reads them back.
pub var gwca_open_step: u32 = 0;
pub var gwca_pre_step: u32 = 0;
pub var gwca_bring_up_step: u32 = 0;

fn gwcaReg(off: usize) *volatile u32 {
    return @ptrFromInt(gwca0_base + off);
}

const Log = common.Log(tag);

const Ops = struct {
    pub fn setMode(_: Ops, mode: u32) u16 {
        return hw_mode.setOperationMode(mode);
    }
    pub fn axiInit(_: Ops) u16 {
        return hw_mode.axiInit();
    }
    pub fn installLinkfix(_: Ops, table: ?[*]volatile q.Desc, count: u32) u16 {
        return ra8_eth_gwca_install_linkfix(table, count);
    }
    pub fn step(_: Ops, value: u32) void {
        const p: *volatile u32 = &gwca_bring_up_step;
        p.* = value;
    }
};

pub fn ra8_eth_gwca_install_linkfix(table: ?[*]volatile q.Desc, entry_count: u32) u16 {
    return b.installLinkfix(Log{}, table, entry_count, gwcaReg(off_gwdcbac0), gwcaReg(off_gwdcbac1));
}

pub fn ra8_eth_gwca_bring_up(table: ?[*]volatile q.Desc, entry_count: u32) u16 {
    return b.bringUp(Ops{}, table, entry_count);
}
