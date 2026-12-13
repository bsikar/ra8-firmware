//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const hmsc = @import("usb_hmsc");

const FakeOps = struct {
    out_errs: [8]u16 = @splat(0),
    out_n: usize = 0,
    out_i: usize = 0,
    in_errs: [8]u16 = @splat(0),
    in_payloads: [8][64]u8 = undefined,
    in_lens: [8]u16 = @splat(0),
    in_i: usize = 0,
    bulk_out_calls: usize = 0,

    pub fn hostInit(_: *FakeOps, _: u8) u16 {
        return 0;
    }
    pub fn hostDeinit(_: *FakeOps, _: u8) u16 {
        return 0;
    }
    pub fn hostSetUact(_: *FakeOps, _: u8, _: bool) u16 {
        return 0;
    }
    pub fn bulkOut(self: *FakeOps, _: u8, _: u8, _: ?[*]const u8, _: u16) u16 {
        self.bulk_out_calls += 1;
        if (self.out_i < self.out_n) {
            const r = self.out_errs[self.out_i];
            self.out_i += 1;
            return r;
        }
        return 0;
    }
    pub fn bulkIn(self: *FakeOps, _: u8, _: u8, buf_opt: ?[*]u8, max_len: u16, out_rx_opt: ?*u16) u16 {
        const i = self.in_i;
        self.in_i += 1;
        if (self.in_errs[i] != 0) return self.in_errs[i];
        const n = @min(max_len, self.in_lens[i]);
        if (buf_opt) |b| @memcpy(b[0..n], self.in_payloads[i][0..n]);
        if (out_rx_opt) |r| r.* = n;
        return 0;
    }
    pub fn infoVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
    pub fn err(_: *FakeOps, _: [*:0]const u8) void {}
    pub fn errVal(_: *FakeOps, _: [*:0]const u8, _: u32) void {}
};

fn fillCsw(dst: *[64]u8, tag: u32, status: u8) void {
    @memset(dst, 0);
    std.mem.writeInt(u32, dst[0..4], hmsc.csw_signature, .little);
    std.mem.writeInt(u32, dst[4..8], tag, .little);
    dst[12] = status;
}

test "buildCbw and decodeCsw reject invalid inputs and handle valid wrappers" {
    var ops = FakeOps{};
    var st = hmsc.HmscState{ .next_cbw_tag = 0x10203040 };
    var cbw: [hmsc.cbw_len]u8 = @splat(0);
    const cdb = [_]u8{ 0x12, 0, 0, 0, 36, 0 };

    try std.testing.expectEqual(hmsc.err_null_ptr, hmsc.buildCbw(&ops, &st, 0, 36, true, null, 6, &cbw));
    try std.testing.expectEqual(hmsc.err_invalid_arg, hmsc.buildCbw(&ops, &st, 16, 36, true, &cdb, 6, &cbw));
    try std.testing.expectEqual(hmsc.err_invalid_arg, hmsc.buildCbw(&ops, &st, 0, 36, true, &cdb, 0, &cbw));
    try std.testing.expectEqual(hmsc.ok, hmsc.buildCbw(&ops, &st, 1, 36, true, &cdb, 6, &cbw));
    try std.testing.expectEqual(hmsc.cbw_signature, std.mem.readInt(u32, cbw[0..4], .little));
    try std.testing.expectEqual(@as(u32, 0x10203040), std.mem.readInt(u32, cbw[4..8], .little));
    try std.testing.expectEqual(@as(u32, 0x10203041), st.next_cbw_tag);

    var csw_buf: [64]u8 = @splat(0);
    fillCsw(&csw_buf, 0x10203040, hmsc.csw_status_passed);
    var status: u8 = 9;
    try std.testing.expectEqual(hmsc.ok, hmsc.decodeCsw(&ops, &csw_buf, 0x10203040, &status));
    try std.testing.expectEqual(hmsc.csw_status_passed, status);
    try std.testing.expectEqual(hmsc.err_invalid_arg, hmsc.decodeCsw(&ops, &csw_buf, 99, &status));
}

test "BOT inquiry, readCapacity, chunked write10, and short/failed CSW paths" {
    var ops = FakeOps{};
    var st = hmsc.HmscState{};
    try std.testing.expectEqual(hmsc.ok, hmsc.init(&ops, &st, 0));
    st.attached = true;
    st.device.bulk_out_max_packet = 64;

    // 1. readCapacity happy path
    @memset(&ops.in_payloads[0], 0);
    std.mem.writeInt(u32, ops.in_payloads[0][0..4], 3, .big);
    std.mem.writeInt(u32, ops.in_payloads[0][4..8], 512, .big);
    ops.in_lens[0] = 8;
    fillCsw(&ops.in_payloads[1], 1, hmsc.csw_status_passed);
    ops.in_lens[1] = 13;

    var blocks: u32 = 0;
    var blk_sz: u32 = 0;
    try std.testing.expectEqual(hmsc.ok, hmsc.readCapacity(&ops, &st, 0, &blocks, &blk_sz));
    try std.testing.expectEqual(@as(u32, 4), blocks);
    try std.testing.expectEqual(@as(u32, 512), blk_sz);

    // 2. write10 512 bytes chunks into 8x64B + CBW + CSW
    ops.in_i = 0;
    ops.bulk_out_calls = 0;
    fillCsw(&ops.in_payloads[0], 2, hmsc.csw_status_passed);
    ops.in_lens[0] = 13;
    const sec: [512]u8 = @splat(0x5A);
    try std.testing.expectEqual(hmsc.ok, hmsc.write10(&ops, &st, 0, 0, 1, &sec));
    try std.testing.expectEqual(@as(usize, 9), ops.bulk_out_calls);

    // 3. failed CSW status returns hw_error
    ops.in_i = 0;
    @memset(&ops.in_payloads[0], 0);
    ops.in_lens[0] = 36;
    fillCsw(&ops.in_payloads[1], 3, hmsc.csw_status_failed);
    ops.in_lens[1] = 13;
    var inq = hmsc.InquiryResponse{};
    try std.testing.expectEqual(hmsc.err_hw_error, hmsc.inquiry(&ops, &st, 0, &inq));
    try std.testing.expectEqual(hmsc.ok, hmsc.close(&ops, &st));
}
