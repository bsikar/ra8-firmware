//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RP2350 DW_apb_i2c I2C0/I2C1 HAL adapter implementing `fw_if_api.i2c` and
//! `fw_if.i2c_bus_ops.BusOps` (RA8FW-1829).

const std = @import("std");
const builtin = @import("builtin");
const fw_if_api = @import("fw_if_api");
const fw_if = @import("fw_if");

const core = fw_if_api.err;
const i2c = fw_if_api.i2c;
const bus_ops = fw_if.i2c_bus_ops;

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

pub const instance_count: usize = 2;
pub const default_peri_clk_hz: u32 = 150_000_000;

/// RP2350 DW_apb_i2c register map (RP2350 Datasheet Ch. 12.2).
pub const regs = struct {
    pub const i2c0_base: usize = 0x4009_0000;
    pub const i2c1_base: usize = 0x4009_8000;

    pub const ic_con_off: usize = 0x000;
    pub const ic_tar_off: usize = 0x004;
    pub const ic_data_cmd_off: usize = 0x010;
    pub const ic_ss_scl_hcnt_off: usize = 0x014;
    pub const ic_ss_scl_lcnt_off: usize = 0x018;
    pub const ic_fs_scl_hcnt_off: usize = 0x01C;
    pub const ic_fs_scl_lcnt_off: usize = 0x020;
    pub const ic_enable_off: usize = 0x06C;
    pub const ic_status_off: usize = 0x070;

    pub const con_master_7bit_fast: u32 = (1 << 0) | (0b10 << 1) | (1 << 5) | (1 << 6);
    pub const con_master_7bit_std: u32 = (1 << 0) | (0b01 << 1) | (1 << 5) | (1 << 6);

    pub const data_cmd_read: u32 = 1 << 8;
    pub const data_cmd_stop: u32 = 1 << 9;
    pub const status_tfnf: u32 = 1 << 1;
    pub const status_rfne: u32 = 1 << 3;

    pub fn baseFor(index: u8) ?usize {
        return switch (index) {
            0 => i2c0_base,
            1 => i2c1_base,
            else => null,
        };
    }
};

pub const SclTiming = struct {
    hcnt: u16,
    lcnt: u16,
    con: u32,
};

/// Compute DW_apb_i2c SCL high/low counts for Standard (100 kHz), Fast (400 kHz),
/// or Fast-Mode Plus (1 MHz).
fn computeSclTiming(peri_clk_hz: u32, speed: u8) ?SclTiming {
    if (peri_clk_hz == 0) return null;
    const bus_hz: u32 = switch (speed) {
        i2c.Speed.std => 100_000,
        i2c.Speed.fast => 400_000,
        i2c.Speed.fast_plus => 1_000_000,
        else => return null,
    };
    const period = peri_clk_hz / bus_hz;
    if (period < 16) return null;
    const lcnt: u32 = (period * 3) / 5;
    const hcnt: u32 = period - lcnt;
    if (lcnt > 0xFFFF or hcnt > 0xFFFF) return null;
    const con = if (speed == i2c.Speed.std) regs.con_master_7bit_std else regs.con_master_7bit_fast;
    return .{ .hcnt = @intCast(hcnt), .lcnt = @intCast(lcnt), .con = con };
}

pub const Controller = struct {
    peri_clk_hz: u32 = default_peri_clk_hz,
    configured: [instance_count]bool = @splat(false),
    last_target: [instance_count]u8 = @splat(0),
    last_hcnt: [instance_count]u16 = @splat(0),
    last_lcnt: [instance_count]u16 = @splat(0),
    /// Host-test register file (64 bytes) for mock I2C target read/write.
    mock_regs: [64]u8 = @splat(0),
    mock_last_written_len: usize = 0,
    bus_ops_index: u8 = 0,
    hardware_mmio: bool = is_cortex_m33,

    pub fn init(peri_clk_hz: u32, hardware_mmio: bool) Controller {
        return .{
            .peri_clk_hz = peri_clk_hz,
            .hardware_mmio = hardware_mmio and is_cortex_m33,
        };
    }

    pub fn bind(self: *Controller, out: *i2c.I2c) core.Err {
        return i2c.bind(out, &vtable, self);
    }

    pub fn asBusOps(self: *Controller) bus_ops.BusOps {
        return .{
            .write = &busWrite,
            .read = &busRead,
            .transfer = &busTransfer,
            .ctx = self,
        };
    }

    pub fn configureBus(self: *Controller, index: u8, cfg: i2c.Config) core.Err {
        const base = regs.baseFor(index) orelse return core.err_not_found;
        const timing = computeSclTiming(self.peri_clk_hz, cfg.speed) orelse return core.err_invalid_arg;

        self.last_hcnt[index] = timing.hcnt;
        self.last_lcnt[index] = timing.lcnt;
        self.configured[index] = true;

        if (self.hardware_mmio) {
            @as(*volatile u32, @ptrFromInt(base + regs.ic_enable_off)).* = 0;
            @as(*volatile u32, @ptrFromInt(base + regs.ic_con_off)).* = timing.con;
            if (cfg.speed == i2c.Speed.std) {
                @as(*volatile u32, @ptrFromInt(base + regs.ic_ss_scl_hcnt_off)).* = timing.hcnt;
                @as(*volatile u32, @ptrFromInt(base + regs.ic_ss_scl_lcnt_off)).* = timing.lcnt;
            } else {
                @as(*volatile u32, @ptrFromInt(base + regs.ic_fs_scl_hcnt_off)).* = timing.hcnt;
                @as(*volatile u32, @ptrFromInt(base + regs.ic_fs_scl_lcnt_off)).* = timing.lcnt;
            }
            @as(*volatile u32, @ptrFromInt(base + regs.ic_enable_off)).* = 1;
        }
        return core.ok;
    }

    pub fn writeBytes(
        self: *Controller,
        index: u8,
        target: u8,
        bytes: []const u8,
        send_stop: bool,
    ) core.Err {
        const base = regs.baseFor(index) orelse return core.err_not_found;
        if (!self.configured[index]) return core.err_invalid_state;
        if (target > 0x7F) return core.err_invalid_arg;
        self.last_target[index] = target;

        if (self.hardware_mmio) {
            @as(*volatile u32, @ptrFromInt(base + regs.ic_enable_off)).* = 0;
            @as(*volatile u32, @ptrFromInt(base + regs.ic_tar_off)).* = target;
            @as(*volatile u32, @ptrFromInt(base + regs.ic_enable_off)).* = 1;
            for (0..bytes.len) |i| {
                while ((@as(*volatile u32, @ptrFromInt(base + regs.ic_status_off)).* & regs.status_tfnf) == 0) {}
                const stop_bit: u32 = if (send_stop and i + 1 == bytes.len) regs.data_cmd_stop else 0;
                @as(*volatile u32, @ptrFromInt(base + regs.ic_data_cmd_off)).* = @as(u32, bytes[i]) | stop_bit;
            }
        } else {
            const copy_len = @min(bytes.len, self.mock_regs.len);
            for (0..copy_len) |i| self.mock_regs[i] = bytes[i];
            self.mock_last_written_len = copy_len;
        }
        return core.ok;
    }

    pub fn readBytes(self: *Controller, index: u8, target: u8, out: []u8) core.Err {
        const base = regs.baseFor(index) orelse return core.err_not_found;
        if (!self.configured[index]) return core.err_invalid_state;
        if (target > 0x7F) return core.err_invalid_arg;
        self.last_target[index] = target;

        if (self.hardware_mmio) {
            @as(*volatile u32, @ptrFromInt(base + regs.ic_enable_off)).* = 0;
            @as(*volatile u32, @ptrFromInt(base + regs.ic_tar_off)).* = target;
            @as(*volatile u32, @ptrFromInt(base + regs.ic_enable_off)).* = 1;
            for (0..out.len) |i| {
                while ((@as(*volatile u32, @ptrFromInt(base + regs.ic_status_off)).* & regs.status_tfnf) == 0) {}
                const stop_bit: u32 = if (i + 1 == out.len) regs.data_cmd_stop else 0;
                @as(*volatile u32, @ptrFromInt(base + regs.ic_data_cmd_off)).* = regs.data_cmd_read | stop_bit;
                while ((@as(*volatile u32, @ptrFromInt(base + regs.ic_status_off)).* & regs.status_rfne) == 0) {}
                out[i] = @truncate(@as(*volatile u32, @ptrFromInt(base + regs.ic_data_cmd_off)).*);
            }
        } else {
            for (0..out.len) |i| {
                out[i] = if (i < self.mock_regs.len) self.mock_regs[i] else 0xFF;
            }
        }
        return core.ok;
    }
};

fn ifaceConfigure(ctx: ?*anyopaque, index: u8, cfg: i2c.Config) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.configureBus(index, cfg);
}

fn ifaceWrite(ctx: ?*anyopaque, index: u8, target: u8, bytes: ?[*]const u8, len: usize) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    const ptr = bytes orelse return core.err_invalid_arg;
    return ctrl.writeBytes(index, target, ptr[0..len], true);
}

fn ifaceRead(ctx: ?*anyopaque, index: u8, target: u8, out: ?[*]u8, len: usize) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    const ptr = out orelse return core.err_invalid_arg;
    return ctrl.readBytes(index, target, ptr[0..len]);
}

pub const vtable: i2c.Iface = .{
    .configure = &ifaceConfigure,
    .write = &ifaceWrite,
    .read = &ifaceRead,
};

fn busWrite(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) u16 {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    if (len == 0) return core.ok;
    const ptr = data orelse return core.err_invalid_arg;
    return ctrl.writeBytes(ctrl.bus_ops_index, addr, ptr[0..len], send_stop);
}

fn busRead(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) callconv(.c) u16 {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    if (len == 0) return core.ok;
    const ptr = data orelse return core.err_invalid_arg;
    return ctrl.readBytes(ctrl.bus_ops_index, addr, ptr[0..len]);
}

fn busTransfer(
    ctx: ?*anyopaque,
    addr: u8,
    wr: ?[*]const u8,
    wr_len: u32,
    rd: ?[*]u8,
    rd_len: u32,
) callconv(.c) u16 {
    if (wr_len > 0) {
        const rc = busWrite(ctx, addr, wr, wr_len, rd_len == 0);
        if (rc != core.ok) return rc;
    }
    if (rd_len > 0) {
        return busRead(ctx, addr, rd, rd_len);
    }
    return core.ok;
}

test "DW_apb_i2c SCL timing computes valid standard and fast mode counts" {
    const fast = computeSclTiming(150_000_000, i2c.Speed.fast).?;
    try std.testing.expectEqual(@as(u16, 150), fast.hcnt);
    try std.testing.expectEqual(@as(u16, 225), fast.lcnt);
    try std.testing.expect(computeSclTiming(150_000_000, i2c.Speed.none) == null);
}

test "RP2350 I2C adapter binds to fw_if_api.i2c and BusOps" {
    var ctrl = Controller.init(default_peri_clk_hz, false);
    var handle: i2c.I2c = .{ .iface = null, .ctx = null, .bound = false };
    try std.testing.expectEqual(core.ok, ctrl.bind(&handle));

    try std.testing.expectEqual(core.ok, i2c.configure(&handle, 0, .{ .speed = i2c.Speed.fast }));
    const wr = [_]u8{ 0x0F, 0xA5 };
    try std.testing.expectEqual(core.ok, i2c.write(&handle, 0, 0x6A, &wr, wr.len));
    try std.testing.expectEqual(@as(u8, 0x6A), ctrl.last_target[0]);

    var rd = [_]u8{ 0, 0 };
    try std.testing.expectEqual(core.ok, i2c.read(&handle, 0, 0x6A, &rd, rd.len));
    try std.testing.expectEqualSlices(u8, &wr, &rd);

    // Reject 8-bit address > 0x7F through neutral facade.
    try std.testing.expectEqual(core.err_invalid_arg, i2c.write(&handle, 0, 0x80, &wr, wr.len));

    const ops = ctrl.asBusOps();
    var rd2 = [_]u8{ 0, 0 };
    try std.testing.expectEqual(core.ok, ops.transfer.?(ops.ctx, 0x6A, &wr, wr.len, &rd2, rd2.len));
    try std.testing.expectEqualSlices(u8, &wr, &rd2);
}
