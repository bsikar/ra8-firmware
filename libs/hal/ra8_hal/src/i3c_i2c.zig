//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for IIC_B controller init, clock, and polling read/write/transfer
//!. Owns s_iic_b_state shared with i3c_i2c_control.

const common = @import("hal_common.zig");
const i2c = @import("internal/i3c_i2c.zig");

const tag = "IIC_B";

export var ra8_iic_b_state: [i2c.channel_count]i2c.State = @splat(.{});

const Hw = struct {
    pub const read32 = common.AbsMmio.read32;
    pub const write32 = common.AbsMmio.write32;
    pub fn poll(_: Hw, addr: usize, iter: u32, flag_set: bool) bool {
        if (!common.hosted) return flag_set;
        return common.mmioPoll(@as(*const volatile anyopaque, @ptrFromInt(addr)), iter, flag_set);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
    pub const infoVal = common.Log(tag).infoVal;
};

export fn priv_i3c_i2c_len_buf_invalid(len: u32, buf: ?*const anyopaque) bool {
    return i2c.lenBufInvalid(len, buf);
}

export fn priv_i3c_i2c_should_dispatch(mask: u8, cb: ?*const anyopaque) bool {
    return i2c.shouldDispatch(mask, cb);
}

export fn ra8_i3c_i2c_init(channel: u8, cfg: ?*const i2c.Cfg) u16 {
    return i2c.init(Hw{}, &ra8_iic_b_state, channel, cfg);
}

export fn ra8_i3c_i2c_deinit(channel: u8) u16 {
    return i2c.deinit(Hw{}, &ra8_iic_b_state, channel);
}

export fn ra8_i3c_i2c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) u16 {
    return i2c.setClock(Hw{}, channel, bus_hz, pclka_hz);
}

export fn ra8_i3c_i2c_write(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
    return i2c.write(Hw{}, &ra8_iic_b_state, channel, target_7b, data, len, restart);
}

export fn ra8_i3c_i2c_read(channel: u8, target_7b: u8, buf: ?[*]u8, len: u32, restart: bool) u16 {
    return i2c.read(Hw{}, &ra8_iic_b_state, channel, target_7b, buf, len, restart);
}

export fn ra8_i3c_i2c_transfer(channel: u8, target_7b: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) u16 {
    return i2c.transfer(Hw{}, &ra8_iic_b_state, channel, target_7b, tx, tx_len, rx, rx_len);
}
