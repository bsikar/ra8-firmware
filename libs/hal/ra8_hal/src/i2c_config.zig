//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_i2c_init / ra8_i2c_deinit (RA8FW-702), the last part of
//! ra8_i2c_config. The per-channel state table is defined in
//! i2c_xfer.zig, shared with the transfer and peripheral planes.

const common = @import("hal_common.zig");
const cfg = @import("internal/i2c_config.zig");

/// Mirrors `ra8_i2c_state_t` field for field.
pub const State = extern struct {
    initialized: bool = false,
    bus_held: bool = false,
    peripheral_active: bool = false,
    peripheral_handler: ?*const anyopaque = null,
    peripheral_ctx: ?*anyopaque = null,
};

/// Mirrors `ra8_i2c_cfg_t`.
pub const Cfg = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

/// Owned by i2c_xfer.zig, declared in ra8_i2c_internal.
const tag: [:0]const u8 = "I2C";
inline fn ra8_i2c_state_ptr() *[cfg.channel_count]State {
    return @ptrCast(@alignCast(&@import("i2c_xfer.zig").ra8_i2c_state));
}
/// Exported by i2c_clock.zig (RA8FW-695).
const i2c_br = @import("internal/i2c_bitrate.zig");
fn i2c_internal_bitrate(bus_hz: u32, pclkb_hz: u32, out_cks: ?*u8, out_brh: ?*u8, out_brl: ?*u8) u16 {
    const cks = out_cks orelse return common.err_null_ptr;
    const brh = out_brh orelse return common.err_null_ptr;
    if ((bus_hz == 0 or pclkb_hz == 0)) return common.err_invalid_arg;
    const r = i2c_br.solve(bus_hz, pclkb_hz);
    cks.* = r.cks;
    brh.* = r.brh;
    if (out_brl) |brl| brl.* = r.brl;
    return common.ok;
}

/// RA8_RETURN_ON_ERROR: log the message and the code, hand the code back.
fn fail(err: u16, message: [:0]const u8) u16 {
    common.logError(tag, message);
    common.logErrorVal(tag, "Error", err);
    return err;
}

fn regs(channel: u8) ?[*]volatile u8 {
    const addr = cfg.regsAddr(channel) orelse return null;
    return @ptrFromInt(addr);
}

pub fn ra8_i2c_init(channel: u8, config: ?*const Cfg) u16 {
    const c = config orelse {
        common.logError(tag, "i2c_init: cfg");
        return common.err_null_ptr;
    };
    var rate: cfg.Rate = .{ .cks = 0, .brh = 0, .brl = 0 };
    const br_err = i2c_internal_bitrate(c.bus_hz, c.pclkb_hz, &rate.cks, &rate.brh, &rate.brl);
    if (br_err != common.ok) return fail(br_err, "i2c_init: bitrate");

    const reg = regs(channel) orelse return common.err_invalid_arg;
    const mst_err = common.ra8_mstp_enable(cfg.mstpId(channel));
    if (mst_err != common.ok) return fail(mst_err, "i2c_init: mstp");

    cfg.applyInit(reg, rate, c.bus_hz >= cfg.fast_plus_hz);
    ra8_i2c_state_ptr().*[channel].initialized = true;
    ra8_i2c_state_ptr().*[channel].bus_held = false;
    common.logInfoVal(tag, "i2c_init channel", channel);
    return common.ok;
}

pub fn ra8_i2c_deinit(channel: u8) u16 {
    const reg = regs(channel) orelse return common.err_invalid_arg;
    // ICE = 0 puts SCL/SDA back in the inactive state (HUM 39.2.1, p 2369).
    reg[cfg.off_iccr1] = 0;
    ra8_i2c_state_ptr().*[channel].initialized = false;
    ra8_i2c_state_ptr().*[channel].bus_held = false;
    return common.ra8_mstp_disable(cfg.mstpId(channel));
}
