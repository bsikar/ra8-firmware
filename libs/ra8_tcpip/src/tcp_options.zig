//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 9293 / RFC 7323 / RFC 2018 TCP options wire codec and PAWS checker:
//! MSS (kind=2), Window Scale (kind=3), SACK-Permitted (kind=4),
//! SACK Blocks (kind=5), and Timestamps / PAWS (kind=8).

const std = @import("std");
const types = @import("types.zig");

pub const opt_eol: u8 = 0;
pub const opt_nop: u8 = 1;
pub const opt_mss: u8 = 2;
pub const opt_wscale: u8 = 3;
pub const opt_sack_perm: u8 = 4;
pub const opt_sack: u8 = 5;
pub const opt_timestamp: u8 = 8;

/// Maximum RFC 7323 window scale shift factor (2^14 = 16384).
pub const max_wscale_shift: u8 = 14;

/// Maximum SACK blocks per TCP option header (up to 4 blocks without TS, 3 with TS).
pub const max_sack_blocks: usize = 4;

/// Maximum TCP header options length (60 - 20 = 40 bytes).
pub const max_options_len: usize = 40;

pub const SackBlock = struct {
    left_edge: u32 = 0,
    right_edge: u32 = 0,

    pub fn isValid(self: SackBlock) bool {
        const diff: i32 = @bitCast(self.right_edge -% self.left_edge);
        return diff > 0;
    }
};

pub const SackBlocks = struct {
    items: [max_sack_blocks]SackBlock = @splat(.{}),
    len: u8 = 0,

    pub fn slice(self: *const SackBlocks) []const SackBlock {
        return self.items[0..self.len];
    }

    pub fn push(self: *SackBlocks, block: SackBlock) void {
        if (!block.isValid()) return;
        if (self.len >= max_sack_blocks) return;
        self.items[self.len] = block;
        self.len += 1;
    }
};

pub const Timestamp = struct {
    ts_val: u32,
    ts_ecr: u32,
};

pub const Options = struct {
    mss: ?u16 = null,
    wscale: ?u8 = null,
    sack_permitted: bool = false,
    timestamp: ?Timestamp = null,
    sack_blocks: SackBlocks = .{},

    /// Compute 4-byte-aligned encoded option length in bytes (always <= 40).
    pub fn encodedLen(self: Options) usize {
        var raw: usize = 0;
        if (self.mss != null) raw += 4;
        if (self.wscale != null) raw += 3;
        if (self.sack_permitted) raw += 2;
        if (self.timestamp != null) raw += 10;
        if (self.sack_blocks.len > 0) {
            const avail = if (max_options_len > raw + 2) (max_options_len - raw - 2) / 8 else 0;
            const n = @min(@as(usize, self.sack_blocks.len), avail);
            if (n > 0) raw += 2 + n * 8;
        }
        return (raw + 3) & ~@as(usize, 3);
    }
};

/// Signed modular difference `a - b` in 32-bit TCP timestamp / sequence space.
pub fn tsDiff(a: u32, b: u32) i32 {
    return @bitCast(a -% b);
}

/// RFC 7323 Section 5.2 PAWS (Protection Against Wrapped Sequences) check.
/// Returns `true` if `seg_tsval` is acceptable relative to `ts_recent`
/// (i.e., `seg_tsval >= ts_recent` in modular 32-bit arithmetic).
pub fn pawsAccept(seg_tsval: u32, ts_recent: u32) bool {
    return tsDiff(seg_tsval, ts_recent) >= 0;
}

/// Parse TCP options slice (`buf[20..hdr_len]`) into `Options`.
/// Rejects truncated options and zero/one-length non-NOP/EOL options so crafted
/// packets can never cause an infinite loop.
pub fn parse(opt_buf: []const u8) types.Error!Options {
    var out: Options = .{};
    var pos: usize = 0;
    while (pos < opt_buf.len) {
        const kind = opt_buf[pos];
        if (kind == opt_eol) break;
        if (kind == opt_nop) {
            pos += 1;
            continue;
        }
        if (pos + 1 >= opt_buf.len) return error.MalformedPacket;
        const opt_len: usize = opt_buf[pos + 1];
        if (opt_len < 2 or pos + opt_len > opt_buf.len) return error.MalformedPacket;

        switch (kind) {
            opt_mss => {
                if (opt_len == 4) {
                    out.mss = std.mem.readInt(u16, opt_buf[pos + 2 ..][0..2], .big);
                }
            },
            opt_wscale => {
                if (opt_len == 3) {
                    out.wscale = @min(opt_buf[pos + 2], max_wscale_shift);
                }
            },
            opt_sack_perm => {
                if (opt_len == 2) {
                    out.sack_permitted = true;
                }
            },
            opt_timestamp => {
                if (opt_len == 10) {
                    out.timestamp = .{
                        .ts_val = std.mem.readInt(u32, opt_buf[pos + 2 ..][0..4], .big),
                        .ts_ecr = std.mem.readInt(u32, opt_buf[pos + 6 ..][0..4], .big),
                    };
                }
            },
            opt_sack => {
                if (opt_len >= 10 and ((opt_len - 2) % 8) == 0) {
                    var off: usize = pos + 2;
                    while (off + 8 <= pos + opt_len) : (off += 8) {
                        out.sack_blocks.push(.{
                            .left_edge = std.mem.readInt(u32, opt_buf[off..][0..4], .big),
                            .right_edge = std.mem.readInt(u32, opt_buf[off + 4 ..][0..4], .big),
                        });
                    }
                }
            },
            else => {},
        }
        pos += opt_len;
    }
    return out;
}

/// Encode `opts` into `out` padded with NOPs to a 4-byte boundary.
pub fn encode(out: []u8, opts: Options) types.Error!usize {
    const aligned = opts.encodedLen();
    if (aligned > max_options_len) return error.MessageTooLarge;
    if (out.len < aligned) return error.BufferTooSmall;
    var pos: usize = 0;

    if (opts.mss) |mss_val| {
        out[pos] = opt_mss;
        out[pos + 1] = 4;
        std.mem.writeInt(u16, out[pos + 2 ..][0..2], mss_val, .big);
        pos += 4;
    }
    if (opts.wscale) |shift| {
        out[pos] = opt_wscale;
        out[pos + 1] = 3;
        out[pos + 2] = @min(shift, max_wscale_shift);
        pos += 3;
    }
    if (opts.sack_permitted) {
        out[pos] = opt_sack_perm;
        out[pos + 1] = 2;
        pos += 2;
    }
    if (opts.timestamp) |ts| {
        out[pos] = opt_timestamp;
        out[pos + 1] = 10;
        std.mem.writeInt(u32, out[pos + 2 ..][0..4], ts.ts_val, .big);
        std.mem.writeInt(u32, out[pos + 6 ..][0..4], ts.ts_ecr, .big);
        pos += 10;
    }
    if (opts.sack_blocks.len > 0) {
        const avail = if (max_options_len > pos + 2) (max_options_len - pos - 2) / 8 else 0;
        const n = @min(@as(usize, opts.sack_blocks.len), avail);
        if (n > 0) {
            out[pos] = opt_sack;
            out[pos + 1] = @intCast(2 + n * 8);
            pos += 2;
            for (opts.sack_blocks.items[0..n]) |blk| {
                std.mem.writeInt(u32, out[pos..][0..4], blk.left_edge, .big);
                std.mem.writeInt(u32, out[pos + 4 ..][0..4], blk.right_edge, .big);
                pos += 8;
            }
        }
    }
    while (pos < aligned) : (pos += 1) {
        out[pos] = opt_nop;
    }
    return aligned;
}

// --- tests ---

const testing = std.testing;

test "tcp_options round-trip SYN options (MSS + WScale + SACK-Perm + TS)" {
    var buf: [40]u8 = @splat(0);
    const input: Options = .{
        .mss = 1460,
        .wscale = 7,
        .sack_permitted = true,
        .timestamp = .{ .ts_val = 0x1122_3344, .ts_ecr = 0x5566_7788 },
    };
    const len = try encode(&buf, input);
    try testing.expectEqual(@as(usize, 20), len);
    const parsed = try parse(buf[0..len]);
    try testing.expectEqual(@as(?u16, 1460), parsed.mss);
    try testing.expectEqual(@as(?u8, 7), parsed.wscale);
    try testing.expect(parsed.sack_permitted);
    try testing.expectEqual(@as(u32, 0x1122_3344), parsed.timestamp.?.ts_val);
    try testing.expectEqual(@as(u32, 0x5566_7788), parsed.timestamp.?.ts_ecr);
}

test "tcp_options clamps wscale > 14 and encodes/parses SACK blocks" {
    var sblocks: SackBlocks = .{};
    sblocks.push(.{ .left_edge = 2000, .right_edge = 3000 });
    sblocks.push(.{ .left_edge = 4000, .right_edge = 5460 });
    var buf: [40]u8 = @splat(0);
    const len = try encode(&buf, .{
        .wscale = 20,
        .timestamp = .{ .ts_val = 100, .ts_ecr = 50 },
        .sack_blocks = sblocks,
    });
    try testing.expect(len <= 40);
    const parsed = try parse(buf[0..len]);
    try testing.expectEqual(@as(?u8, 14), parsed.wscale);
    try testing.expectEqual(@as(u8, 2), parsed.sack_blocks.len);
    try testing.expectEqual(@as(u32, 2000), parsed.sack_blocks.items[0].left_edge);
    try testing.expectEqual(@as(u32, 5460), parsed.sack_blocks.items[1].right_edge);
}

test "tcp_options rejects malformed zero-length and truncated options" {
    const zero_len = [_]u8{ opt_mss, 0, 0x05, 0xb4 };
    try testing.expectError(error.MalformedPacket, parse(&zero_len));
    const trunc_len = [_]u8{ opt_timestamp, 10, 1, 2, 3 };
    try testing.expectError(error.MalformedPacket, parse(&trunc_len));
    const single_kind = [_]u8{opt_wscale};
    try testing.expectError(error.MalformedPacket, parse(&single_kind));
}

test "PAWS wraparound acceptance and stale timestamp rejection" {
    try testing.expect(pawsAccept(100, 100));
    try testing.expect(pawsAccept(105, 100));
    try testing.expect(!pawsAccept(99, 100));
    // 32-bit wraparound across 0xffff_ffff -> 0x0000_0005
    try testing.expect(pawsAccept(5, 0xffff_fffe));
    try testing.expect(!pawsAccept(0xffff_fffe, 5));
}
