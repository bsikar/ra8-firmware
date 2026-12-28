//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the Clause-22 Ethernet PHY (internal/ether_phy.zig,
//! RA8FW-558). Built as its own object in libra8_hal.a (RA8FW-542). Owns
//! the single module state the deleted ra8_ether_phy kept in s_state.

const common = @import("../hal_common.zig");
const phy = @import("../internal/ether_phy.zig");
const val_ok = common.ok;
const val_err_null_ptr = common.err_null_ptr;

const tag = "EPHY";

pub const state_slot = common.SharedVar(phy.State, "__ra8_hal_direct_ether_phy_state", .{});

/// `RA8_CHECK_NULL_PTR`'s failure path.
/// `ra8_err_t ra8_ether_phy_open(const ra8_ether_phy_cfg_t* cfg)`.
pub fn ra8_ether_phy_open(cfg: ?*const phy.Cfg) u16 {
    const c = cfg orelse return common.nullPtr(tag, "cfg must not be nullptr");
    if (c.io.read == null) return common.nullPtr(tag, "io.read required");
    if (c.io.write == null) return common.nullPtr(tag, "io.write required");
    const err = state_slot.ptr().*.open(c.*);
    if (err == val_ok) common.logInfoVal(tag, "phy ready addr", c.phy_address);
    return err;
}

/// `ra8_err_t ra8_ether_phy_close(void)`.
pub fn ra8_ether_phy_close() u16 {
    return state_slot.ptr().*.close();
}

/// `ra8_err_t ra8_ether_phy_mdio_read(uint8_t reg_addr, uint16_t* out_data)`.
pub fn ra8_ether_phy_mdio_read(reg_addr: u8, out_data: ?*u16) u16 {
    const out = out_data orelse return common.nullPtr(tag, "out_data must not be nullptr");
    return state_slot.ptr().*.mdioRead(reg_addr, out);
}

/// `ra8_err_t ra8_ether_phy_mdio_write(uint8_t reg_addr, uint16_t data)`.
pub fn ra8_ether_phy_mdio_write(reg_addr: u8, data: u16) u16 {
    return state_slot.ptr().*.mdioWrite(reg_addr, data);
}

/// `ra8_err_t ra8_ether_phy_auto_negotiate_start(void)`.
pub fn ra8_ether_phy_auto_negotiate_start() u16 {
    return state_slot.ptr().*.autoNegotiateStart();
}

/// `ra8_err_t ra8_ether_phy_link_status_get(ra8_ether_phy_link_t* out)`.
pub fn ra8_ether_phy_link_status_get(out: ?*phy.Link) u16 {
    const o = out orelse return common.nullPtr(tag, "out must not be nullptr");
    return state_slot.ptr().*.linkStatus(o);
}
