//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Register write protection (PRCR, HUM Ch 13). The Zig twin of the C
//! `RA8_PROTECTED_WRITE` scope:
//!
//! const window = prcr.open(reg, prcr.unlock_sar);
//! defer window.close();
//!
//! check_attribution_gates.py treats everything from `prcr.open(` to the
//! end of the enclosing block as gated (RA8FW-546).

/// PRCR_S, R_SYSTEM 0x4001E000 + 0x3FA.
pub const addr: usize = 0x4001E3FA;
/// Mandatory PRCR write-protection key in the upper byte.
pub const key: u16 = 0xA500;
/// PRC0: clock generation registers.
pub const grp0_cgc: u16 = 0x0001;
/// PRC1: low-power and VBATT registers.
pub const grp1_lpm: u16 = 0x0002;
/// PRC3: voltage monitor / PVD (LVD) registers (HUM Ch 13.2.1).
pub const grp3_pvd: u16 = 0x0008;
/// PRC4: security attribution registers.
pub const grp4_sar: u16 = 0x0010;
/// PRC5: reset control registers.
pub const grp5_rst: u16 = 0x0020;
/// PRCR unlock word for CGC (PRC0).
pub const unlock_cgc: u16 = key | grp0_cgc;
/// PRCR unlock word for LPM/VBATT (PRC1).
pub const unlock_lpm: u16 = key | grp1_lpm;
/// PRCR unlock word for PVD/LVD (PRC3).
pub const unlock_pvd: u16 = key | grp3_pvd;
/// PRCR unlock word for SAR (PRC4).
pub const unlock_sar: u16 = key | grp4_sar;
/// PRCR unlock word for reset control (PRC5).
pub const unlock_rst: u16 = key | grp5_rst;
/// PRCR lock-all word: password key with every group bit clear.
pub const lock_all: u16 = key;

/// An open protection window; `close` re-locks every group.
pub const Window = struct {
    reg: *volatile u16,

    /// Re-lock every protection group (`ra8_sys_prcr_lock_all`).
    pub fn close(window: Window) void {
        window.reg.* = lock_all;
    }
};

/// Unlock the groups in `unlock` (password included) and return the window.
pub fn open(reg: *volatile u16, unlock: u16) Window {
    reg.* = unlock;
    return .{ .reg = reg };
}
