//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Module Stop Control (MSTP).

const unit = @import("../mstp.zig");
const d_ids = @import("../direct/mstp_ids.zig");

pub const ids = @import("ra8_regs").mstp;

pub const init = unit.ra8_mstp_init;
pub const enable = unit.ra8_mstp_enable;
pub const disable = unit.ra8_mstp_disable;
pub const getRefcount = unit.ra8_mstp_get_refcount;
pub const isStopped = unit.ra8_mstp_is_stopped;
pub const idReg = d_ids.ra8_mstp_id_reg;
pub const idBit = d_ids.ra8_mstp_id_bit;

pub fn nsMask(reg: u8) u32 {
    const mstp_int = @import("../internal/mstp.zig");
    const Hw = struct {
        pub fn psar(_: @This(), r: u8) u32 {
            const addr = mstp_int.psar_addrs[r];
            if (addr == 0) return 0;
            return @as(*volatile u32, @ptrFromInt(addr)).*;
        }
    };
    return mstp_int.nsMask(Hw{}, reg);
}
