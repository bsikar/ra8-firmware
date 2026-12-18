//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! I3C legacy-I2C controller bus probe (RA8FW-693): START, one address
//! byte with R/W = write, then wait for TENDF (ACK) or NACKDF. Generic
//! over the bus helpers so host tests can record the sequence.

/// HUM 40.2 BST.NACKDF, p 2482.
pub const bst_nackdf: u32 = 1 << 4;
/// HUM 40.2 BST.TENDF, p 2482.
const bst_tendf: u32 = 1 << 8;
/// Status-flag spin budget (`k_ra8_i3c_i2c_ctrl_poll_limit`).
pub const poll_limit: u32 = 200000;

const ok: u16 = 0;
const hw_timeout: u16 = 0x203;

/// On-the-wire byte for a 7-bit target with R/W = write.
pub fn addressByte(target_7b: u8) u8 {
    return @truncate(@as(u32, target_7b) << 1);
}

/// `bus` provides clearBst, start, stop and sendAddress(u8) u16, the
/// promoted `priv_i3c_i2c_*` helpers. Stop is best-effort on every exit.
pub fn run(bus: anytype, bst: *const volatile u32, target_7b: u8, out_acked: *bool) u16 {
    out_acked.* = false;
    bus.clearBst();
    bus.start();
    const sent = bus.sendAddress(addressByte(target_7b));
    if (sent != ok) {
        bus.stop();
        return sent;
    }
    var err: u16 = hw_timeout;
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        const v = bst.*;
        if ((v & (bst_tendf | bst_nackdf)) != 0) {
            out_acked.* = (v & bst_nackdf) == 0;
            err = ok;
            break;
        }
    }
    bus.stop();
    bus.clearBst();
    return err;
}

// --- tests ---

const std = @import("std");
const s = @This();

const Op = enum { clear, start, send, stop };

const Fake = struct {
    ops: [8]Op = undefined,
    n: usize = 0,
    sent: u8 = 0,
    send_rc: u16 = 0,

    pub fn push(self: *Fake, op: Op) void {
        self.ops[self.n] = op;
        self.n += 1;
    }
    pub fn clearBst(self: *Fake) void {
        self.push(.clear);
    }
    pub fn start(self: *Fake) void {
        self.push(.start);
    }
    pub fn stop(self: *Fake) void {
        self.push(.stop);
    }
    pub fn sendAddress(self: *Fake, byte: u8) u16 {
        self.push(.send);
        self.sent = byte;
        return self.send_rc;
    }
};

fn expectOps(f: *const Fake, want: []const Op) !void {
    try std.testing.expectEqualSlices(Op, want, f.ops[0..f.n]);
}

test "TENDF reports acked" {
    var f = Fake{};
    var bst: u32 = s.bst_tendf;
    var acked = false;
    try std.testing.expectEqual(@as(u16, 0), s.run(&f, &bst, 0x50, &acked));
    try std.testing.expect(acked);
    try std.testing.expectEqual(@as(u8, 0xA0), f.sent);
    try expectOps(&f, &.{ .clear, .start, .send, .stop, .clear });
}

test "NACKDF reports not acked" {
    var f = Fake{};
    var bst: u32 = s.bst_tendf | s.bst_nackdf;
    var acked = true;
    try std.testing.expectEqual(@as(u16, 0), s.run(&f, &bst, 0x10, &acked));
    try std.testing.expect(!acked);
}

test "no flag times out with acked false" {
    var f = Fake{};
    var bst: u32 = 0;
    var acked = true;
    try std.testing.expectEqual(@as(u16, 0x203), s.run(&f, &bst, 0x10, &acked));
    try std.testing.expect(!acked);
    try expectOps(&f, &.{ .clear, .start, .send, .stop, .clear });
}

test "address failure stops without clearing" {
    var f = Fake{ .send_rc = 0x203 };
    var bst: u32 = s.bst_tendf;
    var acked = true;
    try std.testing.expectEqual(@as(u16, 0x203), s.run(&f, &bst, 0x10, &acked));
    try std.testing.expect(!acked);
    try expectOps(&f, &.{ .clear, .start, .send, .stop });
}

test "address byte keeps the C truncation" {
    try std.testing.expectEqual(@as(u8, 0xFE), s.addressByte(0x7F));
    try std.testing.expectEqual(@as(u8, 0x00), s.addressByte(0x80));
}
