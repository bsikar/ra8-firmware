// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_dlm.c`.
//! Verifies Device Lifecycle Management (DLM) status queries, debug port lockdown,
//! recoverable transitions, and null/error guards over the DI register seam.

const std = @import("std");
const c = @import("c");

const MockDlmCtx = struct {
    dlmmon: u32 = 0,
    dbgauth0: u32 = 0,
    dbgstr: u32 = 0,
    alctrl: u32 = 0,
    write_fault: bool = false,

    fn read32(ctx: ?*anyopaque, addr: usize) callconv(.c) u32 {
        const self: *const MockDlmCtx = @ptrCast(@alignCast(ctx.?));
        if (addr == c.k_ra8_dlmmon_addr) return self.dlmmon;
        if (addr == c.k_ra8_cpu_dbg_dbgauth0_addr) return self.dbgauth0;
        if (addr == c.k_ra8_cpu_dbg_dbgstr_addr) return self.dbgstr;
        if (addr == c.k_ra8_cpu_dbg_alctrl_addr) return self.alctrl;
        return 0;
    }

    fn write32(ctx: ?*anyopaque, addr: usize, val: u32) callconv(.c) void {
        const self: *MockDlmCtx = @ptrCast(@alignCast(ctx.?));
        if (addr == c.k_ra8_cpu_dbg_dbgauth0_addr) {
            if (!self.write_fault) {
                self.dbgauth0 = val;
            }
        }
    }

    fn hw(self: *MockDlmCtx) c.ra8_dlm_hw_t {
        return .{
            .read32 = read32,
            .write32 = write32,
            .ctx = self,
        };
    }
};

test "null guards reject invalid pointers" {
    var status: c.ra8_dlm_status_t = .{};
    var attached: bool = false;
    const null_fn_hw: c.ra8_dlm_hw_t = .{
        .read32 = null,
        .write32 = null,
        .ctx = null,
    };

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_get_status_hw(null, &status));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_get_status_hw(&null_fn_hw, &status));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_get_status(null));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_lockdown_debug_ports_hw(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_lockdown_debug_ports_hw(&null_fn_hw));

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_dlm_transition_recoverable_hw(null, c.k_ra8_dlm_lifecycle_oem_auth),
    );

    var ctx: MockDlmCtx = .{};
    const valid_hw = ctx.hw();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_get_status_hw(&valid_hw, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_is_debugger_attached_hw(null, &attached));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_is_debugger_attached_hw(&null_fn_hw, &attached));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_is_debugger_attached_hw(&valid_hw, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dlm_is_debugger_attached(null));
}

test "status queries decode register bitfields accurately" {
    var ctx: MockDlmCtx = .{
        .dlmmon = 0x00000002,
        .dbgauth0 = c.k_ra8_dbgauth0_dbgen0 | c.k_ra8_dbgauth0_deviceen,
        .dbgstr = c.k_ra8_dbgstr_cdbgpwrupreq,
        .alctrl = c.k_ra8_alctrl_al1 | (@as(u32, 2) << c.k_ra8_alctrl_failcnt_shift),
        .write_fault = false,
    };
    const hw = ctx.hw();

    var status: c.ra8_dlm_status_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_get_status_hw(&hw, &status));
    try std.testing.expectEqual(c.k_ra8_dlm_lifecycle_oem_auth, status.lifecycle);
    try std.testing.expectEqual(c.k_ra8_dlm_al1_auth, status.auth_level);
    try std.testing.expectEqual(@as(u8, 2), status.fail_count);
    try std.testing.expect(status.debugger_attached);
    try std.testing.expect(status.debug_ports_open);
    try std.testing.expectEqual(@as(u32, 0x00000002), status.raw_dlmmon);

    ctx.dlmmon = 0x00000001;
    ctx.alctrl = c.k_ra8_alctrl_al2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_get_status_hw(&hw, &status));
    try std.testing.expectEqual(c.k_ra8_dlm_lifecycle_oem_open, status.lifecycle);
    try std.testing.expectEqual(c.k_ra8_dlm_al2_auth, status.auth_level);

    ctx.dlmmon = 0x00000003;
    ctx.alctrl = c.k_ra8_alctrl_al0;
    ctx.dbgstr = 0;
    ctx.dbgauth0 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_get_status_hw(&hw, &status));
    try std.testing.expectEqual(c.k_ra8_dlm_lifecycle_oem_locked, status.lifecycle);
    try std.testing.expectEqual(c.k_ra8_dlm_al0_locked, status.auth_level);
    try std.testing.expect(!status.debugger_attached);
    try std.testing.expect(!status.debug_ports_open);

    ctx.dlmmon = 0x00000004;
    ctx.alctrl = 0x12;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_get_status_hw(&hw, &status));
    try std.testing.expectEqual(c.k_ra8_dlm_lifecycle_oem_default, status.lifecycle);
    try std.testing.expectEqual(c.k_ra8_dlm_al_other, status.auth_level);

    ctx.dlmmon = 0x00000009;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_get_status_hw(&hw, &status));
    try std.testing.expectEqual(c.k_ra8_dlm_lifecycle_unknown, status.lifecycle);
}

test "debugger attachment detection" {
    var ctx: MockDlmCtx = .{
        .dbgstr = c.k_ra8_dbgstr_cdbgpwrupreq,
    };
    const hw = ctx.hw();

    var attached: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_is_debugger_attached_hw(&hw, &attached));
    try std.testing.expect(attached);

    ctx.dbgstr = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_is_debugger_attached_hw(&hw, &attached));
    try std.testing.expect(!attached);
}

test "debug ports lockdown operation" {
    var ctx: MockDlmCtx = .{
        .dbgauth0 = c.k_ra8_dbgauth0_all_enables,
        .write_fault = false,
    };
    const hw = ctx.hw();

    if (!c.ra8_dlm_is_opt_in_enabled()) {
        try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_dlm_lockdown_debug_ports_hw(&hw));
        try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_dlm_lockdown_debug_ports());
        try std.testing.expectEqual(c.k_ra8_dbgauth0_all_enables, ctx.dbgauth0);
    } else {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dlm_lockdown_debug_ports_hw(&hw));
        try std.testing.expectEqual(@as(u32, 0), ctx.dbgauth0);

        ctx.dbgauth0 = c.k_ra8_dbgauth0_dbgen0;
        ctx.write_fault = true;
        try std.testing.expectEqual(c.k_ra8_fail, c.ra8_dlm_lockdown_debug_ports_hw(&hw));
    }
}

test "recoverable transition validation and safety checks" {
    var ctx: MockDlmCtx = .{};
    const hw = ctx.hw();

    if (!c.ra8_dlm_is_opt_in_enabled()) {
        try std.testing.expectEqual(
            c.k_ra8_err_not_supported,
            c.ra8_dlm_transition_recoverable_hw(&hw, c.k_ra8_dlm_lifecycle_oem_auth),
        );
        try std.testing.expectEqual(
            c.k_ra8_err_not_supported,
            c.ra8_dlm_transition_recoverable(c.k_ra8_dlm_lifecycle_oem_auth),
        );
    } else {
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_dlm_transition_recoverable_hw(&hw, c.k_ra8_dlm_lifecycle_oem_auth),
        );
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_dlm_transition_recoverable_hw(&hw, c.k_ra8_dlm_lifecycle_oem_locked),
        );
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_dlm_transition_recoverable_hw(&hw, c.k_ra8_dlm_lifecycle_oem_open),
        );

        try std.testing.expectEqual(
            c.k_ra8_err_invalid_arg,
            c.ra8_dlm_transition_recoverable_hw(&hw, c.k_ra8_dlm_lifecycle_unknown),
        );
        try std.testing.expectEqual(
            c.k_ra8_err_invalid_arg,
            c.ra8_dlm_transition_recoverable_hw(&hw, c.k_ra8_dlm_lifecycle_oem_default),
        );
        try std.testing.expectEqual(
            c.k_ra8_err_invalid_arg,
            c.ra8_dlm_transition_recoverable_hw(&hw, 0x05),
        );
        try std.testing.expectEqual(
            c.k_ra8_err_invalid_arg,
            c.ra8_dlm_transition_recoverable_hw(&hw, 0xFF),
        );
    }
}

test "default hardware accessor validation" {
    const hw = c.ra8_dlm_default_hw();
    try std.testing.expect(hw != null);
    try std.testing.expect(hw.*.read32 != null);
    try std.testing.expect(hw.*.write32 != null);
}
