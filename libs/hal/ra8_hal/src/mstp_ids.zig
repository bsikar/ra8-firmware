//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the packed MSTP id decoders (RA8FW-704), moved out of
//! ra8_mstp.c. Prototypes stay in `ra8_mstp` registers.

const ids = @import("internal/mstp_ids.zig");

/// `Ra8MstpReg ra8_mstp_id_reg(Ra8Mstp)`; both enums are fixed-width.
export fn ra8_mstp_id_reg(id: u16) u8 {
    return ids.reg(id);
}

/// `uint8_t ra8_mstp_id_bit(Ra8Mstp)`.
export fn ra8_mstp_id_bit(id: u16) u8 {
    return ids.bit(id);
}
