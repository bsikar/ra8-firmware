//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the callback-driven PHY driver in ra8_rmac_phy (RA8FW-765),
//! which replaces ra8_rmac_phy. Logic is in internal/rmac_phy_drv.zig.

const common = @import("hal_common.zig");
const drv = @import("internal/rmac_phy_drv.zig");

const tag = "RMPHY";

const ReadFn = *const fn (?*anyopaque, u8, u8, ?*u16) callconv(.c) u16;
const WriteFn = *const fn (?*anyopaque, u8, u8, u16) callconv(.c) u16;

/// Mirror of ra8_rmac_phy_io_t.
const IoCfg = extern struct { read: ?ReadFn, write: ?WriteFn, ctx: ?*anyopaque };

/// Mirror of ra8_rmac_phy_cfg_t.
const Cfg = extern struct {
    io: IoCfg,
    lsi_type: u8,
    phy_address: u8,
    reset_poll_max: u16,
    local_advertise: u16,
    gbit_advertise: u16,
};

const State = struct {
    opened: bool = false,
    phy_address: u8 = 0,
    lsi_type: u8 = 0,
    local_advertise: u16 = 0,
    gbit_advertise: u16 = 0,
    io: IoCfg = .{ .read = null, .write = null, .ctx = null },
    last_bmsr: u16 = 0,
};

pub const state_slot = common.SharedVar(State, "__ra8_hal_rmac_phy_drv_state", .{});

/// Binds the stored callbacks to the stored PHY address.
const Io = struct {
    st: *const State,
    pub fn read(self: Io, reg: u8, out: *u16) u16 {
        const read_fn = self.st.io.read orelse return common.err_null_ptr;
        return read_fn(self.st.io.ctx, self.st.phy_address, reg, out);
    }
    pub fn write(self: Io, reg: u8, value: u16) u16 {
        const write_fn = self.st.io.write orelse return common.err_null_ptr;
        return write_fn(self.st.io.ctx, self.st.phy_address, reg, value);
    }
};

fn io() Io {
    return .{ .st = &state_slot.ptr().* };
}

fn validate(c: *const Cfg) u16 {
    if (c.io.read == null) return common.nullPtr(tag, "io.read required");
    if (c.io.write == null) return common.nullPtr(tag, "io.write required");
    if (c.phy_address > drv.addr_max) return common.err_invalid_arg;
    if (c.lsi_type >= drv.lsi_count) return common.err_invalid_arg;
    return common.ok;
}

pub fn ra8_rmac_phy_open(cfg: ?*const Cfg) u16 {
    const c = cfg orelse return common.nullPtr(tag, "cfg must not be nullptr");
    const varg = validate(c);
    if (varg != common.ok) return varg;
    if (state_slot.ptr().*.opened) return common.err_exists;
    state_slot.ptr().* = .{
        .opened = true,
        .phy_address = c.phy_address,
        .lsi_type = c.lsi_type,
        .local_advertise = c.local_advertise,
        .gbit_advertise = c.gbit_advertise,
        .io = c.io,
        .last_bmsr = 0,
    };
    const poll_max = if (c.reset_poll_max == 0) drv.reset_poll_default else c.reset_poll_max;
    var err = drv.resetAndWait(io(), poll_max);
    if (err == common.ok) err = drv.programAdvertise(io(), state_slot.ptr().*.local_advertise, state_slot.ptr().*.gbit_advertise);
    if (err != common.ok) {
        state_slot.ptr().*.opened = false;
        return err;
    }
    common.logInfoVal(tag, "rmac phy lsi", c.lsi_type);
    return common.ok;
}

pub fn ra8_rmac_phy_close() u16 {
    if (!state_slot.ptr().*.opened) return common.err_invalid_state;
    state_slot.ptr().*.opened = false;
    return common.ok;
}

pub fn ra8_rmac_phy_mdio_read(reg_addr: u8, out_data: ?*u16) u16 {
    const out = out_data orelse return common.nullPtr(tag, "out_data must not be nullptr");
    if (!state_slot.ptr().*.opened) return common.err_not_initialized;
    if (reg_addr > drv.reg_max) return common.err_invalid_arg;
    return io().read(reg_addr, out);
}

pub fn ra8_rmac_phy_mdio_write(reg_addr: u8, data: u16) u16 {
    if (!state_slot.ptr().*.opened) return common.err_not_initialized;
    if (reg_addr > drv.reg_max) return common.err_invalid_arg;
    return io().write(reg_addr, data);
}

pub fn ra8_rmac_phy_auto_negotiate_start() u16 {
    if (!state_slot.ptr().*.opened) return common.err_not_initialized;
    return io().write(drv.reg_control, drv.bmcr_an_enable | drv.bmcr_an_restart);
}

pub fn ra8_rmac_phy_link_status_get(out_link: ?*drv.Link) u16 {
    const out = out_link orelse return common.nullPtr(tag, "out must not be nullptr");
    if (!state_slot.ptr().*.opened) return common.err_not_initialized;
    var bmsr: u16 = 0;
    const err = io().read(drv.reg_status, &bmsr);
    if (err != common.ok) return err;
    state_slot.ptr().*.last_bmsr = bmsr;
    if (drv.fromBmsr(bmsr, out)) drv.resolve(io(), state_slot.ptr().*.gbit_advertise, out);
    return common.ok;
}

pub fn ra8_rmac_phy_lsi_get(out_lsi: ?*u8) u16 {
    const out = out_lsi orelse return common.nullPtr(tag, "out must not be nullptr");
    if (!state_slot.ptr().*.opened) return common.err_not_initialized;
    out.* = state_slot.ptr().*.lsi_type;
    return common.ok;
}
