//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static Transmission Control Block (TCB) and bounded byte-stream ring buffer
//! for `ra8_tcpip` RFC 9293 / RFC 7323 / RFC 2018 TCP connections.

const std = @import("std");
const types = @import("types.zig");
const wire = @import("tcp_wire.zig");
const opts = @import("tcp_options.zig");
const tcp_cc = @import("tcp_cc.zig");

pub const tx_buf_size: usize = 4096;
pub const rx_buf_size: usize = 4096;
pub const initial_rto_ms: u64 = 300;
pub const min_rto_ms: u64 = 200;
pub const max_rto_ms: u64 = 12_000;

pub const State = enum {
    closed,
    listen,
    syn_sent,
    syn_received,
    established,
    fin_wait_1,
    fin_wait_2,
    close_wait,
    closing,
    last_ack,
    time_wait,
};

pub const SocketHandle = struct {
    index: u8,
    generation: u16,

    pub fn eql(self: SocketHandle, other: SocketHandle) bool {
        return self.index == other.index and self.generation == other.generation;
    }
};

pub const TxMeta = struct {
    dst_ip: types.Ipv4Addr,
    len: usize,
    is_retransmit: bool,
};

pub const PendingRst = struct {
    active: bool = false,
    dst_ip: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    header: wire.Header = .{
        .src_port = 0,
        .dst_port = 0,
        .seq_num = 0,
        .ack_num = 0,
        .flags = wire.flag_rst,
        .window = 0,
    },
};

/// Static bounded ring buffer for TCP send/receive byte streams.
pub fn ByteRing(comptime cap: usize) type {
    return struct {
        const Self = @This();
        buf: [cap]u8 = @splat(0),
        head: usize = 0,
        len: usize = 0,

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.len = 0;
        }

        pub fn freeSpace(self: *const Self) usize {
            return cap - self.len;
        }

        pub fn push(self: *Self, data: []const u8) usize {
            const n = @min(data.len, self.freeSpace());
            if (n == 0) return 0;
            const tail = (self.head + self.len) % cap;
            const first = @min(n, cap - tail);
            @memcpy(self.buf[tail .. tail + first], data[0..first]);
            if (n > first) {
                @memcpy(self.buf[0 .. n - first], data[first..n]);
            }
            self.len += n;
            return n;
        }

        pub fn peekAt(self: *const Self, offset: usize, out: []u8) usize {
            if (offset >= self.len) return 0;
            const avail = self.len - offset;
            const n = @min(out.len, avail);
            if (n == 0) return 0;
            const start = (self.head + offset) % cap;
            const first = @min(n, cap - start);
            @memcpy(out[0..first], self.buf[start .. start + first]);
            if (n > first) {
                @memcpy(out[first..n], self.buf[0 .. n - first]);
            }
            return n;
        }

        pub fn dropFront(self: *Self, count: usize) void {
            const n = @min(count, self.len);
            self.head = (self.head + n) % cap;
            self.len -= n;
        }

        pub fn pop(self: *Self, out: []u8) usize {
            const n = self.peekAt(0, out);
            self.dropFront(n);
            return n;
        }
    };
}

/// Static Transmission Control Block holding connection state, RFC 7323/2018
/// options state, congestion control, SACK scoreboard, and byte rings.
pub const Tcb = struct {
    in_use: bool = false,
    generation: u16 = 1,
    state: State = .closed,
    local_port: u16 = 0,
    remote: types.Endpoint = .{ .ip = types.Ipv4Addr.unspecified, .port = 0 },
    parent_listen_idx: ?u8 = null,
    accepted: bool = false,
    last_error: ?types.Error = null,

    // Sequence & window variables (RFC 9293 / RFC 7323).
    iss: u32 = 0,
    snd_una: u32 = 0,
    snd_nxt: u32 = 0,
    snd_wnd: u32 = 0,
    rcv_nxt: u32 = 0,
    peer_mss: u16 = types.default_tcp_mss,
    wscale_enabled: bool = false,
    snd_wscale: u4 = 0,
    rcv_wscale: u4 = 0,
    sack_enabled: bool = false,
    ts_enabled: bool = false,
    ts_recent: u32 = 0,
    cc: tcp_cc.CongestionControl = .{},
    sack_scoreboard: tcp_cc.SackScoreboard = .{},
    retransmit_seq: ?u32 = null,
    syn_created_ms: u64 = 0,

    // Byte streams & FIN tracking.
    tx_ring: ByteRing(tx_buf_size) = .{},
    rx_ring: ByteRing(rx_buf_size) = .{},
    tx_in_flight: usize = 0,
    fin_queued: bool = false,
    fin_sent: bool = false,
    fin_acked: bool = false,

    // Out-of-order reassembly buffer.
    ooo_valid: bool = false,
    ooo_seq: u32 = 0,
    ooo_len: u16 = 0,
    ooo_fin: bool = false,
    ooo_data: [types.default_tcp_mss]u8 = @splat(0),

    // Timers & control flags.
    ack_pending: bool = false,
    syn_pending: bool = false,
    retransmit_pending: bool = false,
    rst_pending: bool = false,
    rto_active: bool = false,
    rto_deadline_ms: u64 = 0,
    rto_ms: u64 = initial_rto_ms,
    rto_retries: u8 = 0,
    srtt_ms: u64 = 0,
    rttvar_ms: u64 = 0,
    rtt_timing: bool = false,
    rtt_seq: u32 = 0,
    rtt_start_ms: u64 = 0,
    dup_ack_count: u8 = 0,
    time_wait_deadline_ms: u64 = 0,

    pub fn rcvWnd(self: *const Tcb) u32 {
        return @intCast(self.rx_ring.freeSpace());
    }

    pub fn rcvWndWire(self: *const Tcb, scaled: bool) u16 {
        const avail = self.rx_ring.freeSpace();
        const val = if (scaled and self.wscale_enabled) (avail >> self.rcv_wscale) else avail;
        return @intCast(@min(val, 65535));
    }

    pub fn effectiveMss(self: *const Tcb) usize {
        const opt_overhead: usize = if (self.ts_enabled) 12 else 0;
        const max_seg: u16 = @intCast(types.default_tcp_mss - opt_overhead);
        return @max(@as(u16, 256), @min(self.peer_mss, max_seg));
    }

    pub fn buildSackBlocks(self: *const Tcb) opts.SackBlocks {
        var out: opts.SackBlocks = .{};
        if (self.sack_enabled and self.ooo_valid and self.ooo_len > 0) {
            out.push(.{
                .left_edge = self.ooo_seq,
                .right_edge = self.ooo_seq +% @as(u32, self.ooo_len),
            });
        }
        return out;
    }

    pub fn txTimestamp(self: *const Tcb, now_ms: u64) ?opts.Timestamp {
        if (!self.ts_enabled) return null;
        return .{ .ts_val = @truncate(now_ms), .ts_ecr = self.ts_recent };
    }

    pub fn armRto(self: *Tcb, now_ms: u64) void {
        self.rto_active = true;
        self.rto_deadline_ms = now_ms +| self.rto_ms;
    }

    pub fn updateRtt(self: *Tcb, measured_ms: u64) void {
        const sample = @max(measured_ms, 1);
        if (self.srtt_ms == 0) {
            self.srtt_ms = sample;
            self.rttvar_ms = @max(sample / 2, 10);
        } else {
            const diff = if (sample > self.srtt_ms) sample - self.srtt_ms else self.srtt_ms - sample;
            self.rttvar_ms = (3 * self.rttvar_ms + diff) / 4;
            self.srtt_ms = (7 * self.srtt_ms + sample) / 8;
        }
        const computed = self.srtt_ms + @max(4 * self.rttvar_ms, 50);
        self.rto_ms = std.math.clamp(computed, min_rto_ms, max_rto_ms);
    }

    pub fn resetForReuse(self: *Tcb) void {
        const gen = self.generation;
        self.* = .{};
        self.generation = gen;
    }
};
