//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for IIC_B controller init, clock, and polling read/write/transfer
//! (was ra8_i3c_i2c.c). Owns s_iic_b_state shared with i3c_i2c_control_abi.

const common = @import("abi_common.zig");
const i2c = @import("internal/i3c_i2c.zig");

const tag = "IIC_B";

export var s_iic_b_state: [i2c.channel_count]i2c.State = @splat(.{});

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

const seam = struct {
    extern fn ra8_fake_mmio_poll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;
};

const Hw = struct {
    pub fn read32(_: Hw, addr: usize) u32 {
        return @as(*const volatile u32, @ptrFromInt(addr)).*;
    }
    pub fn write32(_: Hw, addr: usize, val: u32) void {
        @as(*volatile u32, @ptrFromInt(addr)).* = val;
    }
    pub fn poll(_: Hw, addr: usize, iter: u32, flag_set: bool) bool {
        if (!common.hosted) return flag_set;
        return seam.ra8_fake_mmio_poll(@as(*const volatile anyopaque, @ptrFromInt(addr)), iter, flag_set);
    }
    pub fn mstpEnable(_: Hw, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Hw, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn err(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
    pub fn infoVal(_: Hw, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
};

export fn priv_i3c_i2c_len_buf_invalid(len: u32, buf: ?*const anyopaque) bool {
    return i2c.lenBufInvalid(len, buf);
}

export fn priv_i3c_i2c_should_dispatch(mask: u8, cb: ?*const anyopaque) bool {
    return i2c.shouldDispatch(mask, cb);
}

export fn priv_i3c_i2c_start(reg: *anyopaque) void {
    i2c.start(Hw{}, @intFromPtr(reg));
}

export fn priv_i3c_i2c_stop(reg: *anyopaque) void {
    i2c.stop(Hw{}, @intFromPtr(reg));
}

export fn priv_i3c_i2c_clear_bst(reg: *anyopaque) void {
    i2c.clearBst(Hw{}, @intFromPtr(reg));
}

export fn priv_i3c_i2c_send_address(reg: *anyopaque, address_byte: u8) u16 {
    return i2c.sendAddress(Hw{}, @intFromPtr(reg), address_byte);
}

export fn ra8_i3c_i2c_init(channel: u8, cfg: ?*const i2c.Cfg) u16 {
    return i2c.init(Hw{}, &s_iic_b_state, channel, cfg);
}

export fn ra8_i3c_i2c_deinit(channel: u8) u16 {
    return i2c.deinit(Hw{}, &s_iic_b_state, channel);
}

export fn ra8_i3c_i2c_set_clock(channel: u8, bus_hz: u32, pclka_hz: u32) u16 {
    return i2c.setClock(Hw{}, channel, bus_hz, pclka_hz);
}

export fn ra8_i3c_i2c_write(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
    return i2c.write(Hw{}, &s_iic_b_state, channel, target_7b, data, len, restart);
}

export fn ra8_i3c_i2c_read(channel: u8, target_7b: u8, buf: ?[*]u8, len: u32, restart: bool) u16 {
    return i2c.read(Hw{}, &s_iic_b_state, channel, target_7b, buf, len, restart);
}

export fn ra8_i3c_i2c_transfer(channel: u8, target_7b: u8, tx: ?[*]const u8, tx_len: u32, rx: ?[*]u8, rx_len: u32) u16 {
    return i2c.transfer(Hw{}, &s_iic_b_state, channel, target_7b, tx, tx_len, rx, rx_len);
}
