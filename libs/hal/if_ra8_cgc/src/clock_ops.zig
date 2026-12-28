//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The three `fw_if_clock` ops over `ra8_cgc` and `ra8_mstp`, parameterized
//! over an injectable `Backend` (or `MmioBus`-backed register bank) so host
//! unit tests exercise all clock/gating paths without external HAL archives.

const std = @import("std");
const builtin = @import("builtin");
const abi = @import("clock_map_unit");
const fw_clock = @import("fw_if_api").clock;
const ra8_hal = @import("ra8_hal");
const hal = ra8_hal.abi;
pub const MmioBus = ra8_hal.mmio.MmioBus;

const Err = abi.Err;
const ErrCode = abi.ErrCode;
const Module = abi.Module;
const Row = abi.Row;

pub const Iface = fw_clock.Iface;
pub const Handle = fw_clock.Clock;

/// Injectable backend seam for clock-rate queries and MSTP gating.
pub const Backend = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        get_clock_hz: *const fn (ptr: *anyopaque, domain: u8, out_hz: *u32) ErrCode,
        mstp_enable: *const fn (ptr: *anyopaque, gate: u16) ErrCode,
        mstp_disable: *const fn (ptr: *anyopaque, gate: u16) ErrCode,
    };

    pub fn getClockHz(self: Backend, domain: u8, out_hz: *u32) ErrCode {
        return self.vtable.get_clock_hz(self.ptr, domain, out_hz);
    }

    pub fn mstpEnable(self: Backend, gate: u16) ErrCode {
        return self.vtable.mstp_enable(self.ptr, gate);
    }

    pub fn mstpDisable(self: Backend, gate: u16) ErrCode {
        return self.vtable.mstp_disable(self.ptr, gate);
    }

    const hal_vtable: VTable = .{
        .get_clock_hz = struct {
            fn f(_: *anyopaque, domain: u8, out_hz: *u32) ErrCode {
                if (comptime builtin.is_test) return Err.not_supported;
                return hal.ra8_cgc_get_clock_hz(domain, out_hz);
            }
        }.f,
        .mstp_enable = struct {
            fn f(_: *anyopaque, gate: u16) ErrCode {
                if (comptime builtin.is_test) return Err.not_supported;
                return hal.ra8_mstp_enable(gate);
            }
        }.f,
        .mstp_disable = struct {
            fn f(_: *anyopaque, gate: u16) ErrCode {
                if (comptime builtin.is_test) return Err.not_supported;
                return hal.ra8_mstp_disable(gate);
            }
        }.f,
    };

    const hal_token: u8 = 0;

    /// Default production backend forwarding to `ra8_cgc` / `ra8_mstp`.
    pub fn hardware() Backend {
        return .{
            .ptr = @ptrCast(@constCast(&hal_token)),
            .vtable = &hal_vtable,
        };
    }
};

/// Direct `MmioBus`-backed MSTP/clock adapter for standalone register-bank tests
/// and pure-Zig callers.
pub const MmioClockBackend = struct {
    bus: MmioBus,
    mstp_base: usize = 0x4020_3000,
    domain_rates: [16]u32 = @splat(0),

    fn regAddr(self: *const MmioClockBackend, gate: u16) usize {
        const reg_idx: usize = @intCast(gate >> 8);
        return self.mstp_base + reg_idx * 4;
    }

    pub fn getClockHz(self: *MmioClockBackend, domain: u8, out_hz: *u32) ErrCode {
        if (domain >= self.domain_rates.len or self.domain_rates[domain] == 0) {
            return Err.not_supported;
        }
        out_hz.* = self.domain_rates[domain];
        return Err.ok;
    }

    pub fn mstpEnable(self: *MmioClockBackend, gate: u16) ErrCode {
        const bit: u5 = @intCast(gate & 0x1F);
        self.bus.rmw32(self.regAddr(gate), @as(u32, 1) << bit, 0);
        return Err.ok;
    }

    pub fn mstpDisable(self: *MmioClockBackend, gate: u16) ErrCode {
        const bit: u5 = @intCast(gate & 0x1F);
        self.bus.rmw32(self.regAddr(gate), 0, @as(u32, 1) << bit);
        return Err.ok;
    }

    const vtable: Backend.VTable = .{
        .get_clock_hz = struct {
            fn f(p: *anyopaque, domain: u8, out_hz: *u32) ErrCode {
                const s: *MmioClockBackend = @ptrCast(@alignCast(p));
                return s.getClockHz(domain, out_hz);
            }
        }.f,
        .mstp_enable = struct {
            fn f(p: *anyopaque, gate: u16) ErrCode {
                const s: *MmioClockBackend = @ptrCast(@alignCast(p));
                return s.mstpEnable(gate);
            }
        }.f,
        .mstp_disable = struct {
            fn f(p: *anyopaque, gate: u16) ErrCode {
                const s: *MmioClockBackend = @ptrCast(@alignCast(p));
                return s.mstpDisable(gate);
            }
        }.f,
    };

    pub fn backend(self: *MmioClockBackend) Backend {
        return .{ .ptr = @ptrCast(self), .vtable = &vtable };
    }
};

/// Pure-Zig clock operations parameterized over `Backend`.
pub const ClockOps = struct {
    backend: Backend,

    pub fn rateFor(self: ClockOps, module: Module, out_hz: ?*u32) ErrCode {
        const out = out_hz orelse return Err.invalid_arg;
        var row: Row = undefined;
        const err = abi.fill(module, &row);
        if (err != Err.ok) return err;
        if (!row.has_domain) return Err.not_supported;
        return self.backend.getClockHz(row.domain, out);
    }

    pub fn setGate(self: ClockOps, module: Module, on: bool) ErrCode {
        var row: Row = undefined;
        const err = abi.fill(module, &row);
        if (err != Err.ok) return err;
        if (!row.has_gate) return Err.not_supported;
        return if (on) self.backend.mstpEnable(row.gate) else self.backend.mstpDisable(row.gate);
    }

    pub fn hasModule(_: ClockOps, module: Module, out_present: ?*bool) ErrCode {
        const present = out_present orelse return Err.invalid_arg;
        var row: Row = undefined;
        const err = abi.fill(module, &row);
        if (err == Err.invalid_arg) {
            present.* = false;
            return Err.invalid_arg;
        }
        present.* = (err == Err.ok);
        return Err.ok;
    }
};

fn activeOps() ClockOps {
    return .{ .backend = Backend.hardware() };
}

fn rateFor(_: ?*anyopaque, module: Module, out_hz: ?*u32) callconv(.c) ErrCode {
    return activeOps().rateFor(module, out_hz);
}

fn setGate(_: ?*anyopaque, module: Module, on: bool) callconv(.c) ErrCode {
    return activeOps().setGate(module, on);
}

fn hasModule(_: ?*anyopaque, module: Module, out_present: ?*bool) callconv(.c) ErrCode {
    return activeOps().hasModule(module, out_present);
}

/// Static storage with no context, because the RA8 clock tree and module-stop
/// block are chip singletons. The pointer outlives any handle bound to it.
const iface: Iface = .{
    .rate_for = &rateFor,
    .set_gate = &setGate,
    .has_module = &hasModule,
};

pub export fn fw_clock_ra8_iface() callconv(.c) *const Iface {
    return &iface;
}

pub export fn fw_clock_ra8_bind(clk: ?*Handle) callconv(.c) ErrCode {
    return fw_clock.bind(clk, &iface, null);
}

test "ClockOps exercises rateFor, setGate, and hasModule via MmioBus DI seam" {
    var bank = ra8_hal.mmio.SparseBank(16){};
    var mmio_be: MmioClockBackend = .{ .bus = bank.bus() };
    const sci0: Module = .{ .kind = 2, .index = 0 };
    var row: Row = undefined;
    try std.testing.expectEqual(Err.ok, abi.fill(sci0, &row));
    try std.testing.expect(row.has_domain);
    try std.testing.expect(row.has_gate);

    mmio_be.domain_rates[row.domain] = 120_000_000;
    const reg_addr = mmio_be.regAddr(row.gate);
    const bit: u5 = @intCast(row.gate & 0x1F);
    bank.set(reg_addr, @as(u32, 1) << bit);

    const ops: ClockOps = .{ .backend = mmio_be.backend() };

    var present = false;
    try std.testing.expectEqual(Err.ok, ops.hasModule(sci0, &present));
    try std.testing.expect(present);

    var hz: u32 = 0;
    try std.testing.expectEqual(Err.ok, ops.rateFor(sci0, &hz));
    try std.testing.expectEqual(@as(u32, 120_000_000), hz);

    try std.testing.expectEqual(Err.ok, ops.setGate(sci0, true));
    try std.testing.expectEqual(@as(u32, 0), bank.get(reg_addr) & (@as(u32, 1) << bit));

    try std.testing.expectEqual(Err.ok, ops.setGate(sci0, false));
    try std.testing.expectEqual(@as(u32, 1) << bit, bank.get(reg_addr) & (@as(u32, 1) << bit));
}
