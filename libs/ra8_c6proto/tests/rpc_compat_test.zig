// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const c = @import("rpc_compat");
const ct = c.ct;

var s_test_buf: [4096]u8 align(16) = @splat(0);
var s_used: bool = false;

fn testAlloc(_: ?*anyopaque, sz: usize) callconv(.c) ?*anyopaque {
    if (s_used or sz > s_test_buf.len) return null;
    s_used = true;
    return &s_test_buf;
}

fn testFree(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    s_used = false;
}

test "rpc_compat pack/unpack round-trip with custom and null allocator" {
    var fw_req: ct.RpcReqGetCoprocessorFwVersion = undefined;
    c.rpc__req__get_coprocessor_fw_version__init(&fw_req);

    var req: ct.Rpc = undefined;
    c.rpc__init(&req);
    req.msg_type = 1;
    req.msg_id = 350;
    req.uid = 42;
    req.payload_case = 350;
    req.u.req_get_coprocessor_fwversion = &fw_req;

    const sz = c.rpc__get_packed_size(&req);
    try std.testing.expect(sz > 0);
    var wire: [128]u8 = undefined;
    try std.testing.expectEqual(sz, c.rpc__pack(&req, &wire));

    var alloc = ct.Allocator{ .alloc = testAlloc, .free = testFree, .allocator_data = null };
    const decoded = c.rpc__unpack(&alloc, sz, &wire) orelse return error.DecodeFailed;
    try std.testing.expect(s_used);
    try std.testing.expectEqual(@as(c_int, 1), decoded.msg_type);
    try std.testing.expectEqual(@as(c_int, 350), decoded.msg_id);
    try std.testing.expectEqual(@as(u32, 42), decoded.uid);
    c.rpc__free_unpacked(decoded, &alloc);
    try std.testing.expect(!s_used);

    const decoded_null = c.rpc__unpack(null, sz, &wire) orelse return error.DecodeFailed;
    try std.testing.expectEqual(@as(u32, 42), decoded_null.uid);
    c.rpc__free_unpacked(decoded_null, null);
}

test "rpc_compat UB regression vectors" {
    const k_tag5_cont = [_]u8{ 0x88, 0x80, 0x80, 0x80, 0xC0 };
    try std.testing.expect(c.rpc__unpack(null, k_tag5_cont.len, &k_tag5_cont) == null);

    const k_tag5_fin = [_]u8{ 0x88, 0x80, 0x80, 0x80, 0x40, 0x00 };
    const big = c.rpc__unpack(null, k_tag5_fin.len, &k_tag5_fin) orelse return error.DecodeFailed;
    c.rpc__free_unpacked(big, null);

    const k_packed_zero = [_]u8{ 0x22, 0x00 };
    const ev = c.rpc__event__sta_itwt_suspend__unpack(null, k_packed_zero.len, &k_packed_zero) orelse return error.DecodeFailed;
    try std.testing.expectEqual(@as(usize, 0), ev.n_actual_suspend_time_ms);
    try std.testing.expect(ev.actual_suspend_time_ms == null);
    c.rpc__event__sta_itwt_suspend__free_unpacked(ev, null);

    const gm = c.rpc__req__get_mode__unpack(null, 0, &k_packed_zero) orelse return error.DecodeFailed;
    c.rpc__req__get_mode__free_unpacked(gm, null);
}
