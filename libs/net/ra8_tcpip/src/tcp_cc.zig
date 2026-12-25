//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-integer freestanding TCP congestion control (RFC 5681/6582 NewReno
//! and RFC 8312/9438 CUBIC) plus RFC 2018/6675 SACK scoreboard tracking.
//! Zero heap allocation and zero floating-point instructions (Cortex-M85 safe).

const std = @import("std");
const opts = @import("tcp_options.zig");

pub const Algorithm = enum(u8) {
    new_reno = 0,
    cubic = 1,
};

pub const RecoveryAction = enum {
    none,
    fast_retransmit,
    partial_ack_retransmit,
};

/// RFC 6675 SACK scoreboard storing up to 4 non-overlapping SACKed ranges
/// above `snd_una` for hole detection and accurate pipe estimation.
pub const SackScoreboard = struct {
    pub const max_blocks: usize = opts.max_sack_blocks;

    blocks: [max_blocks]opts.SackBlock = @splat(.{}),
    count: u8 = 0,

    pub fn clear(self: *SackScoreboard) void {
        self.count = 0;
    }

    /// Incorporate incoming SACK blocks relative to `[snd_una, snd_nxt)`.
    pub fn update(
        self: *SackScoreboard,
        snd_una: u32,
        snd_nxt: u32,
        incoming: opts.SackBlocks,
    ) void {
        self.pruneBelow(snd_una);
        for (incoming.slice()) |blk| {
            if (!blk.isValid()) continue;
            if (seqLe(blk.right_edge, snd_una)) continue;
            if (seqGt(blk.left_edge, snd_nxt)) continue;
            const clamped: opts.SackBlock = .{
                .left_edge = if (seqLt(blk.left_edge, snd_una)) snd_una else blk.left_edge,
                .right_edge = if (seqGt(blk.right_edge, snd_nxt)) snd_nxt else blk.right_edge,
            };
            if (!clamped.isValid()) continue;
            self.insertMerged(clamped);
        }
    }

    /// Prune any SACKed bytes now covered by cumulative `snd_una`.
    pub fn pruneBelow(self: *SackScoreboard, snd_una: u32) void {
        var write_idx: usize = 0;
        for (0..self.count) |i| {
            var b = self.blocks[i];
            if (seqLe(b.right_edge, snd_una)) continue;
            if (seqLt(b.left_edge, snd_una)) b.left_edge = snd_una;
            if (b.isValid()) {
                self.blocks[write_idx] = b;
                write_idx += 1;
            }
        }
        self.count = @intCast(write_idx);
    }

    /// Total bytes selectively acknowledged above `snd_una`.
    pub fn sackedBytes(self: *const SackScoreboard) u32 {
        var total: u32 = 0;
        for (self.blocks[0..self.count]) |b| {
            total +|= b.right_edge -% b.left_edge;
        }
        return total;
    }

    /// Highest sequence number selectively acknowledged, if any.
    pub fn highSack(self: *const SackScoreboard) ?u32 {
        if (self.count == 0) return null;
        return self.blocks[self.count - 1].right_edge;
    }

    /// Returns the first un-SACKed hole `[hole_start, hole_end)` starting at or
    /// after `snd_una` below `high_sack`, suitable for RFC 6675 fast recovery.
    pub fn firstHole(self: *const SackScoreboard, snd_una: u32) ?opts.SackBlock {
        if (self.count == 0) return null;
        const first = self.blocks[0];
        if (seqGt(first.left_edge, snd_una)) {
            return .{ .left_edge = snd_una, .right_edge = first.left_edge };
        }
        var i: usize = 0;
        while (i + 1 < self.count) : (i += 1) {
            if (seqGt(self.blocks[i + 1].left_edge, self.blocks[i].right_edge)) {
                return .{
                    .left_edge = self.blocks[i].right_edge,
                    .right_edge = self.blocks[i + 1].left_edge,
                };
            }
        }
        return null;
    }

    fn insertMerged(self: *SackScoreboard, block: opts.SackBlock) void {
        var merged = block;
        var out: [max_blocks]opts.SackBlock = @splat(.{});
        var out_len: usize = 0;
        var inserted = false;

        for (self.blocks[0..self.count]) |cur| {
            if (seqLt(cur.right_edge, merged.left_edge)) {
                if (out_len < max_blocks) {
                    out[out_len] = cur;
                    out_len += 1;
                }
            } else if (seqLt(merged.right_edge, cur.left_edge)) {
                if (!inserted and out_len < max_blocks) {
                    out[out_len] = merged;
                    out_len += 1;
                    inserted = true;
                }
                if (out_len < max_blocks) {
                    out[out_len] = cur;
                    out_len += 1;
                }
            } else {
                if (seqLt(cur.left_edge, merged.left_edge)) merged.left_edge = cur.left_edge;
                if (seqGt(cur.right_edge, merged.right_edge)) merged.right_edge = cur.right_edge;
            }
        }
        if (!inserted and out_len < max_blocks) {
            out[out_len] = merged;
            out_len += 1;
        }
        self.blocks = out;
        self.count = @intCast(out_len);
    }
};

/// Congestion controller supporting NewReno (RFC 5681/6582) and CUBIC (RFC 8312).
pub const CongestionControl = struct {
    pub const default_initial_cwnd_segs: u32 = 4; // RFC 6928 / conservative embedded IW
    pub const max_cwnd_bytes: u32 = 1 << 20; // 1 MiB ceiling for embedded RAM safety
    pub const max_mss_bytes: u32 = 65535;
    /// RFC 8312 constants in 10-bit fixed point (scale = 1024):
    /// beta = 0.7 -> 717 / 1024; C = 0.4 -> 410 / 1024.
    const cubic_scale: u64 = 1024;
    const cubic_beta_fp: u64 = 717;
    const cubic_c_fp: u64 = 410;

    algo: Algorithm = .cubic,
    mss: u32 = 1460,
    cwnd: u32 = 1460 * default_initial_cwnd_segs,
    ssthresh: u32 = 65535,
    bytes_acked_accum: u32 = 0,

    // Fast recovery state (RFC 6582 NewReno `recover`).
    in_recovery: bool = false,
    recover_seq: u32 = 0,
    dup_ack_count: u8 = 0,

    // CUBIC state (RFC 8312).
    w_max_segs: u32 = 0,
    epoch_start_ms: u64 = 0,
    cubic_k_ms: u64 = 0,
    origin_point_segs: u32 = 0,
    w_tcp_bytes: u32 = 0,

    fn safeMss(self: *const CongestionControl) u32 {
        return std.math.clamp(self.mss, 256, max_mss_bytes);
    }

    pub fn init(algo: Algorithm, mss: u32) CongestionControl {
        const eff_mss = std.math.clamp(mss, 256, max_mss_bytes);
        return .{
            .algo = algo,
            .mss = eff_mss,
            .cwnd = @min(eff_mss *| default_initial_cwnd_segs, max_cwnd_bytes),
            .ssthresh = 65535,
        };
    }

    pub fn setMss(self: *CongestionControl, mss: u32) void {
        const eff_mss = std.math.clamp(mss, 256, max_mss_bytes);
        self.mss = eff_mss;
        if (self.cwnd < eff_mss) self.cwnd = @min(eff_mss *| default_initial_cwnd_segs, max_cwnd_bytes);
    }

    /// Effective send window in bytes given peer advertised window and current `cwnd`.
    pub fn effectiveWindow(self: *const CongestionControl, peer_wnd: u32) u32 {
        return @min(self.cwnd, peer_wnd);
    }

    /// Process a fresh (cumulative-advancing) ACK of `acked_bytes` up to `ack_num`.
    /// Implements Slow Start, NewReno / CUBIC Congestion Avoidance, and RFC 6582
    /// Partial ACK handling while in Fast Recovery.
    pub fn onNewAck(
        self: *CongestionControl,
        ack_num: u32,
        acked_bytes: u32,
        srtt_ms: u64,
        now_ms: u64,
    ) RecoveryAction {
        const mss = self.safeMss();
        self.dup_ack_count = 0;

        if (self.in_recovery) {
            if (seqGe(ack_num, self.recover_seq)) {
                // Full ACK exits Fast Recovery: deflate cwnd to ssthresh.
                self.in_recovery = false;
                self.cwnd = @max(self.ssthresh, mss);
                self.bytes_acked_accum = 0;
                return .none;
            }
            // RFC 6582 NewReno Partial ACK: deflate by acked bytes + 1 MSS and
            // stay in recovery to retransmit the next lost segment immediately.
            if (self.cwnd > acked_bytes) {
                self.cwnd -= acked_bytes;
            } else {
                self.cwnd = mss;
            }
            if (acked_bytes >= mss) {
                self.cwnd = @min(self.cwnd +| mss, max_cwnd_bytes);
            }
            return .partial_ack_retransmit;
        }

        if (self.cwnd < self.ssthresh) {
            // Slow Start (RFC 5681 Section 3.1): grow by min(acked_bytes, 2*MSS).
            const inc = @min(acked_bytes, mss *| 2);
            self.cwnd = @min(self.cwnd +| inc, max_cwnd_bytes);
            return .none;
        }

        // Congestion Avoidance.
        switch (self.algo) {
            .new_reno => self.newRenoCongAvoid(acked_bytes),
            .cubic => self.cubicCongAvoid(acked_bytes, srtt_ms, now_ms),
        }
        return .none;
    }

    /// Process a duplicate ACK (or SACK-bearing dup ACK). Returns `.fast_retransmit`
    /// on the 3rd duplicate ACK (entering Fast Recovery).
    pub fn onDupAck(
        self: *CongestionControl,
        snd_nxt: u32,
        in_flight: u32,
        now_ms: u64,
    ) RecoveryAction {
        self.dup_ack_count +|= 1;
        if (!self.in_recovery) {
            if (self.dup_ack_count >= 3) {
                self.enterLossRecovery(snd_nxt, in_flight, now_ms);
                return .fast_retransmit;
            }
            return .none;
        }
        // RFC 5681: inflate cwnd by 1 MSS for each additional dup ACK in recovery.
        self.cwnd = @min(self.cwnd +| self.safeMss(), max_cwnd_bytes);
        return .none;
    }

    /// Process an RTO timeout: multiplicative decrease of `ssthresh` and collapse
    /// `cwnd` to 1 MSS (RFC 5681 Section 3.1).
    pub fn onRtoTimeout(self: *CongestionControl, in_flight: u32) void {
        const mss = self.safeMss();
        self.in_recovery = false;
        self.dup_ack_count = 0;
        self.epoch_start_ms = 0;
        self.bytes_acked_accum = 0;
        const flight = @max(in_flight, self.cwnd);
        self.ssthresh = @max(flight / 2, mss *| 2);
        self.w_max_segs = @max(self.cwnd / mss, 2);
        self.cwnd = mss;
    }

    fn enterLossRecovery(self: *CongestionControl, snd_nxt: u32, in_flight: u32, now_ms: u64) void {
        const mss = self.safeMss();
        self.in_recovery = true;
        self.recover_seq = snd_nxt;
        self.bytes_acked_accum = 0;

        const cwnd_segs = @max(self.cwnd / mss, 2);
        switch (self.algo) {
            .new_reno => {
                const flight = @max(in_flight, self.cwnd);
                self.ssthresh = @max(flight / 2, mss *| 2);
                self.cwnd = @min(self.ssthresh +| (3 *| mss), max_cwnd_bytes);
            },
            .cubic => {
                // RFC 8312 fast convergence: if W_max dropped below previous W_max,
                // reduce W_max further by (1 + beta) / 2 = 0.85.
                if (cwnd_segs < self.w_max_segs) {
                    self.w_max_segs = @intCast(@max((@as(u64, cwnd_segs) * 870) / cubic_scale, 2));
                } else {
                    self.w_max_segs = cwnd_segs;
                }
                const target_segs: u32 = @intCast(@max((@as(u64, cwnd_segs) * cubic_beta_fp) / cubic_scale, 2));
                self.ssthresh = @min(target_segs *| mss, max_cwnd_bytes);
                self.cwnd = @min(self.ssthresh +| (3 *| mss), max_cwnd_bytes);
                self.epoch_start_ms = 0;
                self.origin_point_segs = self.w_max_segs;
                self.w_tcp_bytes = self.ssthresh;
                _ = now_ms;
            },
        }
    }

    fn newRenoCongAvoid(self: *CongestionControl, acked_bytes: u32) void {
        const mss = self.safeMss();
        self.bytes_acked_accum +|= acked_bytes;
        if (self.bytes_acked_accum >= self.cwnd) {
            self.bytes_acked_accum -= self.cwnd;
            self.cwnd = @min(self.cwnd +| mss, max_cwnd_bytes);
        }
    }

    fn cubicCongAvoid(self: *CongestionControl, acked_bytes: u32, srtt_ms: u64, now_ms: u64) void {
        const mss = self.safeMss();
        const rtt = @max(srtt_ms, 10);
        const cwnd_segs: u32 = @max(self.cwnd / mss, 1);

        if (self.epoch_start_ms == 0) {
            self.epoch_start_ms = now_ms;
            if (cwnd_segs < self.w_max_segs) {
                self.origin_point_segs = self.w_max_segs;
                // K = cbrt((W_max - cwnd) / C) in seconds -> ms:
                // K_ms = cbrt(((W_max - cwnd) * 1024 / 410) * 1_000_000_000)
                const diff_segs: u64 = self.w_max_segs - cwnd_segs;
                const scaled: u64 = (diff_segs *| (cubic_scale * 1_000_000_000)) / cubic_c_fp;
                self.cubic_k_ms = icbrt(scaled);
            } else {
                self.origin_point_segs = cwnd_segs;
                self.cubic_k_ms = 0;
            }
            self.w_tcp_bytes = self.cwnd;
        }

        // Elapsed time t = (now_ms - epoch_start_ms) + rtt.
        const elapsed_ms: u64 = if (now_ms >= self.epoch_start_ms) now_ms - self.epoch_start_ms else 0;
        const t_ms: u64 = elapsed_ms +| rtt;

        // Compute delta_segs = C * (t - K)^3 where t, K are in ms.
        const dt_ms: u64 = if (t_ms >= self.cubic_k_ms) t_ms - self.cubic_k_ms else self.cubic_k_ms - t_ms;
        // Clamp dt_ms to avoid u64 overflow in dt^3 (max ~1_000_000 ms = 1000s).
        const dt_clamped: u64 = @min(dt_ms, 200_000);
        // dt_s^3 = dt_clamped^3 / 10^9; multiply by C_fp / 1024.
        const dt_cubed_div: u64 = (dt_clamped * dt_clamped / 1_000_000) * dt_clamped / 1_000;
        const delta_segs: u64 = (cubic_c_fp * dt_cubed_div) / cubic_scale;

        const w_cubic_segs: u64 = if (t_ms >= self.cubic_k_ms)
            @as(u64, self.origin_point_segs) +| delta_segs
        else if (self.origin_point_segs > delta_segs)
            @as(u64, self.origin_point_segs) - delta_segs
        else
            1;

        // RFC 8312 TCP-friendly window estimate W_est:
        // grows at ~0.529 * MSS per RTT (or standard Reno 1 MSS / RTT floor).
        self.bytes_acked_accum +|= acked_bytes;
        if (self.bytes_acked_accum >= self.cwnd) {
            self.bytes_acked_accum -= self.cwnd;
            self.w_tcp_bytes = @min(self.w_tcp_bytes +| mss, max_cwnd_bytes);
        }

        const w_cubic_bytes: u32 = @intCast(@min(w_cubic_segs *| @as(u64, mss), max_cwnd_bytes));
        const target_bytes: u32 = @max(w_cubic_bytes, self.w_tcp_bytes);
        if (target_bytes > self.cwnd) {
            // Smoothly step toward target_bytes bounded by 1 MSS per ACK.
            const step = @min(target_bytes - self.cwnd, mss);
            self.cwnd = @min(self.cwnd +| step, max_cwnd_bytes);
        }
    }
};

/// Exact integer cube root `floor(cbrt(n))` via binary search (zero float).
pub fn icbrt(n: u64) u64 {
    if (n == 0) return 0;
    var lo: u64 = 1;
    var hi: u64 = 2_642_245; // floor(cbrt(2^64 - 1))
    while (lo <= hi) {
        const mid = lo + (hi - lo) / 2;
        const cube = mid * mid * mid;
        if (cube == n) return mid;
        if (cube < n) {
            lo = mid + 1;
        } else {
            hi = mid - 1;
        }
    }
    return hi;
}

fn seqDiff(a: u32, b: u32) i32 {
    return @bitCast(a -% b);
}

fn seqLt(a: u32, b: u32) bool {
    return seqDiff(a, b) < 0;
}

fn seqLe(a: u32, b: u32) bool {
    return seqDiff(a, b) <= 0;
}

fn seqGt(a: u32, b: u32) bool {
    return seqDiff(a, b) > 0;
}

fn seqGe(a: u32, b: u32) bool {
    return seqDiff(a, b) >= 0;
}

const testing = std.testing;

test "icbrt exact integer cube roots" {
    try testing.expectEqual(@as(u64, 0), icbrt(0));
    try testing.expectEqual(@as(u64, 1), icbrt(1));
    try testing.expectEqual(@as(u64, 10), icbrt(1000));
    try testing.expectEqual(@as(u64, 1000), icbrt(1_000_000_000));
    try testing.expectEqual(@as(u64, 2154), icbrt(10_000_000_000));
}

test "NewReno slow start, fast recovery, partial ACK, and RTO collapse" {
    var cc = CongestionControl.init(.new_reno, 1460);
    const iw = cc.cwnd;
    try testing.expectEqual(@as(u32, 1460 * 4), iw);

    // Slow start grows cwnd by acked bytes.
    _ = cc.onNewAck(2460, 1460, 20, 100);
    try testing.expectEqual(iw + 1460, cc.cwnd);

    // 3 dup ACKs trigger fast retransmit and halve ssthresh.
    try testing.expectEqual(RecoveryAction.none, cc.onDupAck(20_000, 1460 * 6, 120));
    try testing.expectEqual(RecoveryAction.none, cc.onDupAck(20_000, 1460 * 6, 125));
    try testing.expectEqual(RecoveryAction.fast_retransmit, cc.onDupAck(20_000, 1460 * 6, 130));
    try testing.expect(cc.in_recovery);
    const sst = cc.ssthresh;
    try testing.expect(sst >= 1460 * 2);

    // Partial ACK (< recover_seq 20_000) keeps recovery active and signals immediate retransmit.
    try testing.expectEqual(RecoveryAction.partial_ack_retransmit, cc.onNewAck(15_000, 1460, 20, 140));
    try testing.expect(cc.in_recovery);

    // Full ACK (>= recover_seq 20_000) exits fast recovery cleanly.
    try testing.expectEqual(RecoveryAction.none, cc.onNewAck(20_000, 5000, 20, 150));
    try testing.expect(!cc.in_recovery);
    try testing.expectEqual(sst, cc.cwnd);

    // RTO collapses cwnd to 1 MSS.
    cc.onRtoTimeout(cc.cwnd);
    try testing.expectEqual(@as(u32, 1460), cc.cwnd);
}

test "CUBIC concave to convex growth past W_max" {
    var cc = CongestionControl.init(.cubic, 1000);
    // Simulate prior steady state at 20 MSS.
    cc.cwnd = 20_000;
    cc.ssthresh = 20_000;
    // Trigger 3 dup ACKs -> reduces cwnd to ~0.7 * 20 = 14 MSS.
    _ = cc.onDupAck(50_000, 20_000, 1000);
    _ = cc.onDupAck(50_000, 20_000, 1005);
    try testing.expectEqual(RecoveryAction.fast_retransmit, cc.onDupAck(50_000, 20_000, 1010));
    try testing.expectEqual(@as(u32, 14_000), cc.ssthresh);
    // Exit recovery.
    _ = cc.onNewAck(50_000, 5000, 50, 1050);
    try testing.expect(!cc.in_recovery);
    try testing.expectEqual(@as(u32, 14_000), cc.cwnd);

    // Advance time across K (~2.47s) and feed ACKs: cwnd must grow past W_max (20_000).
    var now: u64 = 1100;
    var ack: u32 = 51_000;
    while (now <= 6000) : (now += 100) {
        _ = cc.onNewAck(ack, 1000, 50, now);
        ack +%= 1000;
    }
    try testing.expect(cc.cwnd > 20_000);
}

test "SackScoreboard merges ranges, detects holes, and prunes on cumulative ACK" {
    var sb: SackScoreboard = .{};
    var incoming: opts.SackBlocks = .{};
    incoming.push(.{ .left_edge = 3000, .right_edge = 4000 });
    incoming.push(.{ .left_edge = 5000, .right_edge = 6000 });
    sb.update(1000, 7000, incoming);

    try testing.expectEqual(@as(u8, 2), sb.count);
    try testing.expectEqual(@as(u32, 2000), sb.sackedBytes());
    try testing.expectEqual(@as(?u32, 6000), sb.highSack());

    // First hole is [1000, 3000).
    const h1 = sb.firstHole(1000).?;
    try testing.expectEqual(@as(u32, 1000), h1.left_edge);
    try testing.expectEqual(@as(u32, 3000), h1.right_edge);

    // Cumulative ACK advances to 4000 -> first block pruned, new first hole is [4000, 5000).
    sb.pruneBelow(4000);
    try testing.expectEqual(@as(u8, 1), sb.count);
    const h2 = sb.firstHole(4000).?;
    try testing.expectEqual(@as(u32, 4000), h2.left_edge);
    try testing.expectEqual(@as(u32, 5000), h2.right_edge);

    // Overlapping SACK merges cleanly.
    var merge_in: opts.SackBlocks = .{};
    merge_in.push(.{ .left_edge = 4500, .right_edge = 5500 });
    sb.update(4000, 7000, merge_in);
    try testing.expectEqual(@as(u8, 1), sb.count);
    try testing.expectEqual(@as(u32, 4500), sb.blocks[0].left_edge);
    try testing.expectEqual(@as(u32, 6000), sb.blocks[0].right_edge);
}

test "CongestionControl guards extreme MSS, zero MSS, and CUBIC time/diff overflow" {
    const huge = CongestionControl.init(.cubic, std.math.maxInt(u32));
    try testing.expectEqual(CongestionControl.max_mss_bytes, huge.mss);
    try testing.expect(huge.cwnd <= CongestionControl.max_cwnd_bytes);

    var zero = CongestionControl{ .algo = .cubic, .mss = 0, .cwnd = 1024, .ssthresh = 512, .w_max_segs = std.math.maxInt(u32) };
    _ = zero.onNewAck(4096, 512, std.math.maxInt(u64), std.math.maxInt(u64));
    zero.onRtoTimeout(std.math.maxInt(u32));
    try testing.expect(zero.cwnd >= 256 and zero.cwnd <= CongestionControl.max_cwnd_bytes);
}
