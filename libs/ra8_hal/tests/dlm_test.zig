//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const d = @import("dlm");

const MockCtx = struct {
    dlmmon: u32 = 0,
    dbgauth0: u32 = 0,
    dbgstr: u32 = 0,
    alctrl: u32 = 0,
    write_fault: bool = false,
};

fn mockRead32(ctx: ?*anyopaque, addr: usize) callconv(.c) u32 {
    const m: *const MockCtx = @ptrCast(@alignCast(ctx.?));
    if (addr == d.dlmmon_addr) return m.dlmmon;
    if (addr == d.dbgauth0_addr) return m.dbgauth0;
    if (addr == d.dbgstr_addr) return m.dbgstr;
    if (addr == d.alctrl_addr) return m.alctrl;
    return 0;
}

fn mockWrite32(ctx: ?*anyopaque, addr: usize, val: u32) callconv(.c) void {
    const m: *MockCtx = @ptrCast(@alignCast(ctx.?));
    if (addr == d.dbgauth0_addr and !m.write_fault) m.dbgauth0 = val;
}

test "dlm status decoding and null guards" {
    var ctx = MockCtx{
        .dlmmon = 0x2,
        .dbgauth0 = d.dbgauth0_all_enables,
        .dbgstr = d.dbgstr_cdbgpwrupreq,
        .alctrl = d.alctrl_al1 | (2 << d.alctrl_failcnt_shift),
    };
    const hw = d.DlmHw{ .read32 = mockRead32, .write32 = mockWrite32, .ctx = &ctx };
    var st = d.DlmStatus{};
    try std.testing.expectEqual(d.null_ptr, d.getStatusHw(null, &st));
    try std.testing.expectEqual(d.null_ptr, d.getStatusHw(&hw, null));
    try std.testing.expectEqual(d.ok, d.getStatusHw(&hw, &st));
    try std.testing.expectEqual(d.lifecycle_oem_auth, st.lifecycle);
    try std.testing.expectEqual(d.al1_auth, st.auth_level);
    try std.testing.expectEqual(@as(u8, 2), st.fail_count);
    try std.testing.expect(st.debugger_attached);
    try std.testing.expect(st.debug_ports_open);

    var attached = false;
    try std.testing.expectEqual(d.ok, d.isDebuggerAttachedHw(&hw, &attached));
    try std.testing.expect(attached);
}

test "dlm lockdown and transition opt-in vs fail-closed" {
    var ctx = MockCtx{ .dbgauth0 = d.dbgauth0_all_enables };
    const hw = d.DlmHw{ .read32 = mockRead32, .write32 = mockWrite32, .ctx = &ctx };
    try std.testing.expectEqual(d.not_supported, d.lockdownDebugPortsHw(&hw, false));
    try std.testing.expectEqual(d.not_supported, d.transitionRecoverableHw(&hw, d.lifecycle_oem_auth, false));
    try std.testing.expectEqual(d.ok, d.lockdownDebugPortsHw(&hw, true));
    try std.testing.expectEqual(@as(u32, 0), ctx.dbgauth0);

    ctx.dbgauth0 = 1;
    ctx.write_fault = true;
    try std.testing.expectEqual(d.fail, d.lockdownDebugPortsHw(&hw, true));
    try std.testing.expectEqual(d.invalid_arg, d.transitionRecoverableHw(&hw, d.lifecycle_oem_default, true));
    try std.testing.expectEqual(d.ok, d.transitionRecoverableHw(&hw, d.lifecycle_oem_locked, true));
}
