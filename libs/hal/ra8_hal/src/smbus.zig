//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_smbus (RA8FW-621). The C
//! ra8_i2c_bus_ops_t function pointers are wrapped as the `Bus` value.

const std = @import("std");
const common = @import("hal_common.zig");
const sm = @import("internal/smbus.zig");

const tag = "SMBUS";

const BusOps = @import("fw_if").i2c_bus_ops.BusOps;

/// ra8_smbus_cfg_t.
const Cfg = extern struct { bus: BusOps, pec_enabled: bool };

const CBus = struct {
    ops: BusOps,

    pub fn write(b: CBus, addr: u8, data: []const u8, stop: bool) u16 {
        const write_fn = b.ops.write orelse return common.err_null_ptr;
        const n = std.math.cast(u32, data.len) orelse return common.err_invalid_size;
        return write_fn(b.ops.ctx, addr, data.ptr, n, stop);
    }
    pub fn read(b: CBus, addr: u8, data: []u8) u16 {
        const read_fn = b.ops.read orelse return common.err_null_ptr;
        const n = std.math.cast(u32, data.len) orelse return common.err_invalid_size;
        return read_fn(b.ops.ctx, addr, data.ptr, n);
    }
    pub fn transfer(b: CBus, addr: u8, wr: []const u8, rd: []u8) u16 {
        const transfer_fn = b.ops.transfer orelse return common.err_null_ptr;
        const wr_n = std.math.cast(u32, wr.len) orelse return common.err_invalid_size;
        const rd_n = std.math.cast(u32, rd.len) orelse return common.err_invalid_size;
        return transfer_fn(b.ops.ctx, addr, wr.ptr, wr_n, rd.ptr, rd_n);
    }
    pub const logError = common.Log(tag).logError;
};

pub const state_slot = common.SharedVar(sm.Smbus(CBus), "__ra8_hal_smbus_state", .{});

fn fail(msg: [:0]const u8, code: u16) u16 {
    common.logError(tag, msg);
    return code;
}

pub fn ra8_smbus_pec(data: ?[*]const u8, len: u32) u8 {
    const p = data orelse return sm.pec_init;
    return sm.pec(p[0..len]);
}

pub fn ra8_smbus_init(cfg: ?*const Cfg) u16 {
    const c = cfg orelse return fail("smbus_init: cfg", common.err_null_ptr);
    if (c.bus.write == null) return fail("init: bus.write missing", common.err_invalid_arg);
    if (c.bus.read == null) return fail("init: bus.read missing", common.err_invalid_arg);
    if (c.bus.transfer == null) return fail("init: bus.transfer missing", common.err_invalid_arg);
    return state_slot.ptr().*.init(.{ .ops = c.bus }, c.pec_enabled);
}

pub fn ra8_smbus_deinit() u16 {
    return state_slot.ptr().*.deinit();
}

pub fn ra8_smbus_send_byte(target_7b: u8, data: u8) u16 {
    return state_slot.ptr().*.sendByte(target_7b, data);
}

pub fn ra8_smbus_receive_byte(target_7b: u8, out_data: ?*u8) u16 {
    const out = out_data orelse return fail("receive_byte: out_data", common.err_null_ptr);
    return state_slot.ptr().*.receiveByte(target_7b, out);
}

pub fn ra8_smbus_write_byte_data(target_7b: u8, cmd: u8, data: u8) u16 {
    return state_slot.ptr().*.writeByteData(target_7b, cmd, data);
}

pub fn ra8_smbus_read_byte_data(target_7b: u8, cmd: u8, out_data: ?*u8) u16 {
    const out = out_data orelse return fail("read_byte_data: out_data", common.err_null_ptr);
    return state_slot.ptr().*.readByteData(target_7b, cmd, out);
}

pub fn ra8_smbus_block_write(target_7b: u8, cmd: u8, data: ?[*]const u8, len: u8) u16 {
    return state_slot.ptr().*.blockWrite(target_7b, cmd, data, len);
}

pub fn ra8_smbus_block_read(target_7b: u8, cmd: u8, buf: ?[*]u8, cap: u8, out_len: ?*u8) u16 {
    const b = buf orelse return fail("block_read: buf", common.err_null_ptr);
    const n = out_len orelse return fail("block_read: out_len", common.err_null_ptr);
    return state_slot.ptr().*.blockRead(target_7b, cmd, b, cap, n);
}

pub fn ra8_smbus_alert_register_callback(f: ?sm.AlertFn, ctx: ?*anyopaque) u16 {
    return state_slot.ptr().*.alertRegister(f, ctx);
}

pub fn ra8_smbus_alert_dispatch() u16 {
    return state_slot.ptr().*.alertDispatch();
}
