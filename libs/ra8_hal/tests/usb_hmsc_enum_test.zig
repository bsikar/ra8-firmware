//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const henum = @import("usb_hmsc_enum");

const FakeOps = struct {
    t: u32 = 0,
    line: u16 = 1,
    dev_err: u16 = 0,
    dev_rx: u16 = 18,
    cfg_hdr_err: u16 = 0,
    cfg_full_err: u16 = 0,
    set_cfg_err: u16 = 0,
    pipe_fail_at: u8 = 0xFF,
    pipe_calls: u8 = 0,
    dev_desc: [18]u8 = .{ 18, 1, 0, 2, 0, 0, 0, 64, 0x34, 0x12, 0x78, 0x56, 0, 1, 0, 0, 0, 1 },
    cfg_blob: [32]u8 = .{
        9,    2,    32,   0,    1,    1,    0,    0x80, 50,
        9,    4,    0,    0,    2,    0x08, 0x06, 0x50, 0,
        7,    5,    0x81, 0x02, 0x00, 0x02, 0,    7,    5,
        0x02, 0x02, 0x00, 0x02, 0,
    },
    cfg_len: u16 = 32,

    pub fn delayMs(self: *FakeOps, ms: u32) void {
        self.t +%= ms;
    }
    pub fn timeMs(self: *FakeOps) u32 {
        self.t +%= 500;
        return self.t;
    }
    pub fn lineState(self: *FakeOps, _: u8) u16 {
        return self.line;
    }
    pub fn hostBusReset(_: *FakeOps, _: u8, _: bool) u16 {
        return 0;
    }
    pub fn hostSetUact(_: *FakeOps, _: u8, _: bool) u16 {
        return 0;
    }
    pub fn hostSetTarget(_: *FakeOps, _: u8, _: u8) u16 {
        return 0;
    }
    pub fn hostControlXfer(self: *FakeOps, _: u8, setup: anytype, data_opt: ?[*]u8, len: u16, out_rx: ?*u16) u16 {
        if (setup.b_request == 0x06) {
            const dtype: u8 = @truncate(setup.w_value >> 8);
            if (dtype == 0x01) {
                if (self.dev_err != 0) return self.dev_err;
                const cp = @min(len, self.dev_rx);
                if (data_opt) |d| @memcpy(d[0..cp], self.dev_desc[0..cp]);
                if (out_rx) |r| r.* = self.dev_rx;
                return 0;
            }
            if (dtype == 0x02) {
                if (len == 9) {
                    if (self.cfg_hdr_err != 0) return self.cfg_hdr_err;
                    if (data_opt) |d| @memcpy(d[0..9], self.cfg_blob[0..9]);
                    if (out_rx) |r| r.* = 9;
                    return 0;
                }
                if (self.cfg_full_err != 0) return self.cfg_full_err;
                const cp = @min(len, self.cfg_len);
                if (data_opt) |d| @memcpy(d[0..cp], self.cfg_blob[0..cp]);
                if (out_rx) |r| r.* = cp;
                return 0;
            }
        }
        if (setup.b_request == 0x09) return self.set_cfg_err;
        if (setup.b_request == 0xFE) {
            if (data_opt) |d| d[0] = 2;
            if (out_rx) |r| r.* = 1;
            return 0;
        }
        return 0;
    }
    pub fn hostPipeSetup(self: *FakeOps, _: u8, _: u8, _: u8, _: u8, _: bool, _: u16) u16 {
        self.pipe_calls += 1;
        return if (self.pipe_calls == self.pipe_fail_at) 0x204 else 0;
    }
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

test "enumerate handles uninitialized guard, config/pipe failures, and full success" {
    var ops = FakeOps{};
    var st = henum.HmscState{};
    var dev = henum.HmscDevice{};

    try std.testing.expectEqual(henum.err_invalid_state, henum.enumerate(&ops, &st, &dev));
    st.initialized = true;

    try std.testing.expectEqual(henum.ok, henum.enumerate(&ops, &st, &dev));
    try std.testing.expect(st.attached);
    try std.testing.expectEqual(@as(u16, 0x1234), dev.vendor_id);
    try std.testing.expectEqual(@as(u16, 0x5678), dev.product_id);
    try std.testing.expectEqual(@as(u8, 1), dev.bulk_in_ep);
    try std.testing.expectEqual(@as(u8, 2), dev.bulk_out_ep);
    try std.testing.expectEqual(@as(u8, 2), dev.max_lun);

    // Pipe fail at 1 propagates
    ops.pipe_calls = 0;
    ops.pipe_fail_at = 1;
    try std.testing.expectEqual(@as(u16, 0x204), henum.enumerate(&ops, &st, &dev));

    // Zero line state timeout + hunt fail
    ops.pipe_fail_at = 0xFF;
    ops.line = 0;
    ops.dev_err = henum.err_hw_timeout;
    try std.testing.expectEqual(henum.err_hw_timeout, henum.enumerate(&ops, &st, &dev));
}
