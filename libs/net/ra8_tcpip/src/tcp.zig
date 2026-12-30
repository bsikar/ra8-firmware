//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 9293 freestanding TCP state machine and bounded static socket table:
//! 3-way handshake (active & passive), sliding window sequence/ACK tracking,
//! RFC 6298 RTO retransmission timer, 3-dup-ACK fast retransmit, single-segment
//! out-of-order reassembly, and graceful FIN / immediate RST teardown.

const std = @import("std");
const types = @import("types.zig");
const wire = @import("tcp_wire.zig");
const opts = @import("tcp_options.zig");
const tcp_cc = @import("tcp_cc.zig");
const tcb_mod = @import("tcp_tcb.zig");
const tcp_tx = @import("tcp_tx.zig");

pub const State = tcb_mod.State;
pub const SocketHandle = tcb_mod.SocketHandle;
pub const TxMeta = tcb_mod.TxMeta;

/// RFC 9293 / RFC 7323 / RFC 2018 TCP connection manager with static TCB pool.
pub const TcpManager = struct {
    pub const max_sockets: usize = 8;
    pub const tx_buf_size: usize = tcb_mod.tx_buf_size;
    pub const rx_buf_size: usize = tcb_mod.rx_buf_size;
    pub const initial_rto_ms: u64 = tcb_mod.initial_rto_ms;
    pub const min_rto_ms: u64 = tcb_mod.min_rto_ms;
    pub const max_rto_ms: u64 = tcb_mod.max_rto_ms;
    pub const max_rto_retries: u8 = 6;
    pub const time_wait_ms: u64 = 2_000;
    pub const ephemeral_start: u16 = 49152;
    pub const ephemeral_end: u16 = 65535;
    pub const max_pending_rsts: usize = 4;
    pub const local_wscale: u4 = 2;
    pub const max_half_open_syn: usize = 4;
    pub const blackhole_fallback_mss: u16 = 536;

    /// Optional CSPRNG / TRNG fill hook used to key RFC 6528 SipHash-2-4 ISNs.
    pub const EntropyFn = *const fn (ctx: ?*anyopaque, out: []u8) bool;

    const PendingRst = tcb_mod.PendingRst;
    const Tcb = tcb_mod.Tcb;

    tcbs: [max_sockets]Tcb = @splat(.{}),
    pending_rsts: [max_pending_rsts]PendingRst = @splat(.{}),
    next_iss: u32 = 0,
    isn_secret: [16]u8 = @splat(0),
    isn_secret_ready: bool = false,
    isn_counter: u32 = 0,
    entropy_fn: ?EntropyFn = null,
    entropy_ctx: ?*anyopaque = null,
    next_ephemeral: u16 = ephemeral_start,
    cc_algo: tcp_cc.Algorithm = .cubic,
    retransmit_count: u32 = 0,
    paws_drops: u32 = 0,
    syn_evictions: u32 = 0,

    fn sipHash64(key: *const [16]u8, data: []const u8) u64 {
        var h = std.crypto.auth.siphash.SipHash64(2, 4).init(key);
        h.update(data);
        return h.finalInt();
    }

    fn deriveSeedKey(seed_iss: u32) [16]u8 {
        var base_key: [16]u8 = @splat(0);
        std.mem.writeInt(u32, base_key[0..4], seed_iss, .little);
        std.mem.writeInt(u32, base_key[4..8], seed_iss ^ 0xA5A5_5A5A, .little);
        std.mem.writeInt(u32, base_key[8..12], @bitReverse(seed_iss), .little);
        std.mem.writeInt(u32, base_key[12..16], seed_iss *% 2654435761, .little);
        const k0 = sipHash64(&base_key, "ra8_tcp_isn_k0");
        const k1 = sipHash64(&base_key, "ra8_tcp_isn_k1");
        var out: [16]u8 = undefined;
        std.mem.writeInt(u64, out[0..8], k0, .little);
        std.mem.writeInt(u64, out[8..16], k1, .little);
        return out;
    }

    pub fn init(seed_iss: u32) TcpManager {
        return .{
            .next_iss = seed_iss,
            .isn_secret = deriveSeedKey(seed_iss),
            .isn_secret_ready = true,
        };
    }

    pub fn initInPlace(self: *TcpManager, seed_iss: u32) void {
        self.cc_algo = .cubic;
        for (&self.tcbs) |*t| {
            t.generation = 1;
            t.peer_mss = types.default_tcp_mss;
            t.rto_ms = initial_rto_ms;
            t.cc = tcp_cc.CongestionControl.init(self.cc_algo, types.default_tcp_mss);
        }
        self.next_iss = seed_iss;
        self.isn_secret = deriveSeedKey(seed_iss);
        self.isn_secret_ready = true;
        self.isn_counter = 0;
        self.next_ephemeral = ephemeral_start;
    }

    /// Install a CSPRNG / TRNG hook for RFC 6528 ISN keying and per-SYN entropy.
    pub fn setEntropyHook(self: *TcpManager, cb: ?EntropyFn, ctx: ?*anyopaque) void {
        self.entropy_fn = cb;
        self.entropy_ctx = ctx;
        if (cb) |f| {
            var key: [16]u8 = @splat(0);
            if (f(ctx, &key)) {
                self.isn_secret = key;
                self.isn_secret_ready = true;
            }
        }
    }

    /// Install an explicit 128-bit SipHash-2-4 secret key for RFC 6528 ISNs.
    pub fn setIsnSecret(self: *TcpManager, secret: [16]u8) void {
        self.isn_secret = secret;
        self.isn_secret_ready = true;
    }

    pub fn setCongestionAlgorithm(self: *TcpManager, algo: tcp_cc.Algorithm) void {
        self.cc_algo = algo;
    }

    pub fn congestionWindow(self: *const TcpManager, handle: SocketHandle) types.Error!u32 {
        const tcb = try self.getTcbConst(handle);
        return tcb.cc.cwnd;
    }

    pub fn setPathMtu(self: *TcpManager, handle: SocketHandle, mtu: u16) types.Error!void {
        const tcb = try self.getTcbMut(handle);
        const hdr_overhead: u16 = @intCast(types.ipv4_header_min_len + types.tcp_header_min_len);
        if (mtu <= hdr_overhead + 256) return error.InvalidAddress;
        const next_mss = @min(tcb.peer_mss, mtu - hdr_overhead);
        tcb.peer_mss = next_mss;
        tcb.cc.setMss(next_mss);
    }

    /// Open a passive listening socket on `port`.
    pub fn listen(self: *TcpManager, port: u16) types.Error!SocketHandle {
        if (port == 0) return error.InvalidAddress;
        for (&self.tcbs) |*tcb| {
            if (tcb.in_use and tcb.state == .listen and tcb.local_port == port) {
                return error.PortInUse;
            }
        }
        const idx = try self.allocSlot();
        const tcb = &self.tcbs[idx];
        tcb.resetForReuse();
        tcb.in_use = true;
        tcb.state = .listen;
        tcb.local_port = port;
        return .{ .index = idx, .generation = tcb.generation };
    }

    /// Accept a completed child connection spawned by `listen_handle`.
    pub fn accept(self: *TcpManager, listen_handle: SocketHandle) types.Error!?SocketHandle {
        const listener = try self.getTcbConst(listen_handle);
        if (listener.state != .listen) return error.InvalidState;

        for (&self.tcbs, 0..) |*tcb, i| {
            if (!tcb.in_use) continue;
            if (tcb.parent_listen_idx == listen_handle.index and !tcb.accepted) {
                if (tcb.state == .established or tcb.state == .close_wait) {
                    tcb.accepted = true;
                    return .{ .index = @intCast(i), .generation = tcb.generation };
                }
            }
        }
        return null;
    }

    /// Initiate an active TCP 3-way handshake to `dst`.
    pub fn connect(self: *TcpManager, dst: types.Endpoint, now_ms: u64) types.Error!SocketHandle {
        if (dst.ip.isUnspecified() or dst.ip.isBroadcast() or dst.port == 0) {
            return error.InvalidAddress;
        }
        const local_port = try self.allocEphemeralPort();
        const idx = try self.allocSlot();
        const tcb = &self.tcbs[idx];
        tcb.resetForReuse();
        tcb.in_use = true;
        tcb.state = .syn_sent;
        tcb.local_port = local_port;
        tcb.remote = dst;
        tcb.iss = self.computeIsn(local_port, dst, now_ms);
        tcb.snd_una = tcb.iss;
        tcb.snd_nxt = tcb.iss +% 1;
        tcb.cc = tcp_cc.CongestionControl.init(self.cc_algo, types.default_tcp_mss);
        tcb.syn_pending = true;
        tcb.armRto(now_ms);
        return .{ .index = idx, .generation = tcb.generation };
    }

    /// Queue application data for transmission on an established/close_wait socket.
    pub fn send(self: *TcpManager, handle: SocketHandle, data: []const u8) types.Error!usize {
        const tcb = try self.getTcbMut(handle);
        if (tcb.last_error) |err| return err;
        if (tcb.state != .established and tcb.state != .close_wait) return error.NotConnected;
        if (tcb.fin_queued) return error.InvalidState;
        return tcb.tx_ring.push(data);
    }

    /// Read received in-order bytes into `out`. Returns 0 if no data is ready yet,
    /// or `error.NotConnected` after EOF when the peer closed and RX buffer is drained.
    pub fn recv(self: *TcpManager, handle: SocketHandle, out: []u8) types.Error!usize {
        const tcb = try self.getTcbMut(handle);
        const before_free = tcb.rx_ring.freeSpace();
        const n = tcb.rx_ring.pop(out);
        if (n > 0) {
            // Advertise window opening if buffer was previously nearly full.
            if (before_free < types.default_tcp_mss and tcb.rx_ring.freeSpace() >= types.default_tcp_mss) {
                tcb.ack_pending = true;
            }
            return n;
        }
        if (tcb.last_error) |err| return err;
        if (tcb.state == .closed or tcb.state == .time_wait) return error.NotConnected;
        return 0;
    }

    /// Begin graceful FIN teardown (RFC 9293 CLOSE).
    pub fn close(self: *TcpManager, handle: SocketHandle) types.Error!void {
        const tcb = try self.getTcbMut(handle);
        switch (tcb.state) {
            .listen, .syn_sent => {
                self.releaseSlot(tcb);
            },
            .syn_received, .established => {
                tcb.fin_queued = true;
                tcb.state = .fin_wait_1;
            },
            .close_wait => {
                tcb.fin_queued = true;
                tcb.state = .last_ack;
            },
            .fin_wait_1, .fin_wait_2, .closing, .last_ack, .time_wait => {},
            .closed => self.releaseSlot(tcb),
        }
    }

    /// Abort a connection immediately, sending RST if synchronized.
    pub fn abort(self: *TcpManager, handle: SocketHandle) types.Error!void {
        const tcb = try self.getTcbMut(handle);
        if (tcb.state != .closed and tcb.state != .listen) {
            self.enqueueRst(tcb.remote.ip, .{
                .src_port = tcb.local_port,
                .dst_port = tcb.remote.port,
                .seq_num = tcb.snd_nxt,
                .ack_num = tcb.rcv_nxt,
                .flags = wire.flag_rst | wire.flag_ack,
                .window = 0,
            });
        }
        self.releaseSlot(tcb);
    }

    /// Release a closed TCB handle so its slot can be reused.
    pub fn release(self: *TcpManager, handle: SocketHandle) types.Error!void {
        const tcb = try self.getTcbMut(handle);
        self.releaseSlot(tcb);
    }

    pub fn socketState(self: *const TcpManager, handle: SocketHandle) types.Error!State {
        const tcb = try self.getTcbConst(handle);
        return tcb.state;
    }

    pub fn lastError(self: *const TcpManager, handle: SocketHandle) types.Error!?types.Error {
        const tcb = try self.getTcbConst(handle);
        return tcb.last_error;
    }

    pub fn remoteEndpoint(self: *const TcpManager, handle: SocketHandle) types.Error!types.Endpoint {
        const tcb = try self.getTcbConst(handle);
        return tcb.remote;
    }

    /// Handle an inbound parsed TCP segment.
    pub fn handleSegment(
        self: *TcpManager,
        src_ip: types.Ipv4Addr,
        seg: wire.Segment,
        now_ms: u64,
    ) void {
        const remote: types.Endpoint = .{ .ip = src_ip, .port = seg.header.src_port };

        // 1. Exact 4-tuple match on active (non-listen) TCB.
        for (&self.tcbs) |*tcb| {
            if (!tcb.in_use or tcb.state == .closed or tcb.state == .listen) continue;
            if (tcb.local_port == seg.header.dst_port and tcb.remote.eql(remote)) {
                self.processActiveTcb(tcb, seg, now_ms);
                return;
            }
        }

        // 2. Match a listening TCB on `dst_port`.
        for (&self.tcbs, 0..) |*listener, listen_idx| {
            if (!listener.in_use or listener.state != .listen) continue;
            if (listener.local_port == seg.header.dst_port) {
                self.processListenTcb(@intCast(listen_idx), listener.local_port, remote, seg, now_ms);
                return;
            }
        }

        // 3. Closed port: send RST per RFC 9293 Section 3.10.7.1 unless segment is RST.
        if (!seg.header.hasFlag(wire.flag_rst)) {
            self.sendStatelessRst(src_ip, seg);
        }
    }

    /// Drive RTO and TIME_WAIT timers across all TCBs.
    pub fn tick(self: *TcpManager, now_ms: u64) void {
        for (&self.tcbs) |*tcb| {
            if (!tcb.in_use) continue;

            if (tcb.state == .time_wait and now_ms >= tcb.time_wait_deadline_ms) {
                tcb.state = .closed;
                tcb.rto_active = false;
                if (!tcb.accepted and tcb.parent_listen_idx != null) {
                    self.releaseSlot(tcb);
                }
                continue;
            }

            if (tcb.rto_active and now_ms >= tcb.rto_deadline_ms) {
                if (tcb.rto_retries >= max_rto_retries) {
                    const release_unaccepted = (!tcb.accepted and tcb.parent_listen_idx != null);
                    tcb.last_error = error.Timeout;
                    tcb.state = .closed;
                    tcb.rto_active = false;
                    tcb.retransmit_pending = false;
                    tcb.syn_pending = false;
                    if (release_unaccepted) self.releaseSlot(tcb);
                    continue;
                }
                tcb.rto_retries += 1;
                tcb.rto_ms = @min(tcb.rto_ms * 2, max_rto_ms);
                tcb.rtt_timing = false; // Karn's algorithm: ignore RTT on retransmitted segments
                tcb.cc.onRtoTimeout(@intCast(tcb.tx_in_flight));
                // RFC 4821 PLPMTUD blackhole recovery: step MSS down after repeated RTOs.
                if (tcb.rto_retries >= 2 and tcb.tx_in_flight > blackhole_fallback_mss and
                    tcb.peer_mss > blackhole_fallback_mss)
                {
                    tcb.peer_mss = blackhole_fallback_mss;
                    tcb.cc.setMss(blackhole_fallback_mss);
                }
                tcb.armRto(now_ms);
                self.retransmit_count +|= 1;

                if (tcb.state == .syn_sent or tcb.state == .syn_received) {
                    tcb.syn_pending = true;
                } else if (tcb.tx_in_flight > 0 or (tcb.fin_sent and !tcb.fin_acked)) {
                    tcb.retransmit_seq = tcb.snd_una;
                    tcb.retransmit_pending = true;
                } else {
                    tcb.rto_active = false;
                }
            }
        }
    }

    /// Emit at most one pending outbound TCP segment into `out_tcp_buf`.
    /// Call repeatedly until `null` to drain all pending outbound segments.
    pub fn pollTx(
        self: *TcpManager,
        local_ip: types.Ipv4Addr,
        out_tcp_buf: []u8,
        now_ms: u64,
    ) types.Error!?TxMeta {
        return tcp_tx.pollTx(&self.pending_rsts, &self.tcbs, local_wscale, local_ip, out_tcp_buf, now_ms);
    }

    fn processListenTcb(
        self: *TcpManager,
        listen_idx: u8,
        local_port: u16,
        remote: types.Endpoint,
        seg: wire.Segment,
        now_ms: u64,
    ) void {
        if (seg.header.hasFlag(wire.flag_rst)) return;
        if (seg.header.hasFlag(wire.flag_ack)) {
            self.sendStatelessRst(remote.ip, seg);
            return;
        }
        if (!seg.header.hasFlag(wire.flag_syn)) return;

        // SYN-flood defense: bound concurrent half-open SYN_RECEIVED slots
        // and evict oldest stale SYN_RECEIVED slot rather than starving listeners.
        const child_idx = self.allocSynChildSlot(listen_idx) orelse return;
        const child = &self.tcbs[child_idx];
        child.resetForReuse();
        child.in_use = true;
        child.state = .syn_received;
        child.local_port = local_port;
        child.remote = remote;
        child.parent_listen_idx = listen_idx;
        child.accepted = false;
        child.iss = self.computeIsn(local_port, remote, now_ms);
        child.snd_una = child.iss;
        child.snd_nxt = child.iss +% 1;
        child.snd_wnd = seg.header.window;
        child.rcv_nxt = seg.header.seq_num +% 1;
        if (seg.header.mss) |m| child.peer_mss = m;
        if (seg.header.wscale) |ws| {
            child.wscale_enabled = true;
            child.snd_wscale = @intCast(@min(ws, opts.max_wscale_shift));
            child.rcv_wscale = local_wscale;
        }
        child.sack_enabled = seg.header.sack_permitted;
        if (seg.header.timestamp) |ts| {
            child.ts_enabled = true;
            child.ts_recent = ts.ts_val;
        }
        child.cc = tcp_cc.CongestionControl.init(self.cc_algo, @intCast(child.effectiveMss()));
        child.syn_created_ms = now_ms;
        child.syn_pending = true;
        child.armRto(now_ms);
    }

    fn allocSynChildSlot(self: *TcpManager, listen_idx: u8) ?u8 {
        var half_open: usize = 0;
        var oldest_idx: ?u8 = null;
        var oldest_ms: u64 = std.math.maxInt(u64);
        for (&self.tcbs, 0..) |*tcb, i| {
            if (tcb.in_use and tcb.state == .syn_received and tcb.parent_listen_idx == listen_idx) {
                half_open += 1;
                if (tcb.syn_created_ms <= oldest_ms) {
                    oldest_ms = tcb.syn_created_ms;
                    oldest_idx = @intCast(i);
                }
            }
        }
        if (half_open < max_half_open_syn) {
            if (self.allocSlot()) |idx| return idx else |_| {}
        }
        if (oldest_idx) |evict| {
            self.releaseSlot(&self.tcbs[evict]);
            self.syn_evictions +|= 1;
            return evict;
        }
        return null;
    }

    fn processActiveTcb(self: *TcpManager, tcb: *Tcb, seg: wire.Segment, now_ms: u64) void {
        const hdr = seg.header;

        // SYN-SENT state (RFC 9293 Section 3.10.7.3).
        if (tcb.state == .syn_sent) {
            if (hdr.hasFlag(wire.flag_ack)) {
                if (wire.seqLe(hdr.ack_num, tcb.iss) or wire.seqGt(hdr.ack_num, tcb.snd_nxt)) {
                    if (!hdr.hasFlag(wire.flag_rst)) {
                        self.enqueueRst(tcb.remote.ip, .{
                            .src_port = tcb.local_port,
                            .dst_port = tcb.remote.port,
                            .seq_num = hdr.ack_num,
                            .ack_num = 0,
                            .flags = wire.flag_rst,
                            .window = 0,
                        });
                    }
                    return;
                }
            }
            if (hdr.hasFlag(wire.flag_rst)) {
                if (hdr.hasFlag(wire.flag_ack)) {
                    tcb.last_error = error.ConnectionRefused;
                    tcb.state = .closed;
                    tcb.rto_active = false;
                    tcb.syn_pending = false;
                }
                return;
            }
            if (hdr.hasFlag(wire.flag_syn) and hdr.hasFlag(wire.flag_ack)) {
                tcb.snd_una = hdr.ack_num;
                tcb.rcv_nxt = hdr.seq_num +% 1;
                tcb.snd_wnd = hdr.window;
                if (hdr.mss) |m| tcb.peer_mss = m;
                if (hdr.wscale) |ws| {
                    tcb.wscale_enabled = true;
                    tcb.snd_wscale = @intCast(@min(ws, opts.max_wscale_shift));
                    tcb.rcv_wscale = local_wscale;
                }
                tcb.sack_enabled = hdr.sack_permitted;
                if (hdr.timestamp) |ts| {
                    tcb.ts_enabled = true;
                    tcb.ts_recent = ts.ts_val;
                    if (ts.ts_ecr != 0) {
                        const now32: u32 = @truncate(now_ms);
                        const diff = opts.tsDiff(now32, ts.ts_ecr);
                        if (diff >= 0) tcb.updateRtt(@intCast(diff));
                    }
                }
                tcb.cc.setMss(@intCast(tcb.effectiveMss()));
                tcb.state = .established;
                tcb.syn_pending = false;
                tcb.rto_active = false;
                tcb.rto_retries = 0;
                tcb.ack_pending = true;
            }
            return;
        }

        // RFC 7323 PAWS check on synchronized non-RST segments.
        if (tcb.ts_enabled and !hdr.hasFlag(wire.flag_rst)) {
            if (hdr.timestamp) |ts| {
                if (!opts.pawsAccept(ts.ts_val, tcb.ts_recent)) {
                    self.paws_drops +|= 1;
                    tcb.ack_pending = true;
                    return;
                }
            }
        }

        // Sequence acceptability check for synchronized states (RFC 9293 Section 3.10.7.4).
        const rcv_wnd: u32 = tcb.rcvWnd();
        const seg_len = seg.segLen();
        const acceptable = blk: {
            if (seg_len == 0 and rcv_wnd == 0) break :blk hdr.seq_num == tcb.rcv_nxt;
            if (seg_len == 0 and rcv_wnd > 0) {
                break :blk wire.seqGe(hdr.seq_num, tcb.rcv_nxt) and
                    wire.seqLt(hdr.seq_num, tcb.rcv_nxt +% rcv_wnd);
            }
            if (seg_len > 0 and rcv_wnd == 0) break :blk false;
            const seg_end = hdr.seq_num +% seg_len -% 1;
            const start_ok = wire.seqGe(hdr.seq_num, tcb.rcv_nxt) and
                wire.seqLt(hdr.seq_num, tcb.rcv_nxt +% rcv_wnd);
            const end_ok = wire.seqGe(seg_end, tcb.rcv_nxt) and
                wire.seqLt(seg_end, tcb.rcv_nxt +% rcv_wnd);
            break :blk start_ok or end_ok;
        };

        if (!acceptable) {
            if (!hdr.hasFlag(wire.flag_rst)) {
                tcb.ack_pending = true;
            }
            return;
        }

        if (tcb.ts_enabled and !hdr.hasFlag(wire.flag_rst)) {
            if (hdr.timestamp) |ts| {
                if (wire.seqLe(hdr.seq_num, tcb.rcv_nxt)) {
                    tcb.ts_recent = ts.ts_val;
                }
            }
        }

        // RST handling (RFC 5961 Section 3.2): exact `seq_num == rcv_nxt` resets;
        // any other in-window RST triggers a challenge ACK instead of blind reset.
        if (hdr.hasFlag(wire.flag_rst)) {
            if (hdr.seq_num != tcb.rcv_nxt) {
                tcb.ack_pending = true;
                return;
            }
            tcb.last_error = error.ConnectionReset;
            tcb.state = .closed;
            tcb.rto_active = false;
            tcb.retransmit_pending = false;
            tcb.ack_pending = false;
            if (!tcb.accepted and tcb.parent_listen_idx != null) {
                self.releaseSlot(tcb);
            }
            return;
        }

        // SYN handling (RFC 5961 Section 4.2): in synchronized states send a
        // challenge ACK rather than blind-resetting; in SYN_RECEIVED reset and
        // immediately release an unaccepted child slot.
        if (hdr.hasFlag(wire.flag_syn)) {
            if (tcb.state != .syn_received) {
                tcb.ack_pending = true;
                return;
            }
            tcb.last_error = error.ConnectionReset;
            tcb.state = .closed;
            tcb.rto_active = false;
            self.enqueueRst(tcb.remote.ip, .{
                .src_port = tcb.local_port,
                .dst_port = tcb.remote.port,
                .seq_num = hdr.ack_num,
                .ack_num = 0,
                .flags = wire.flag_rst,
                .window = 0,
            });
            if (!tcb.accepted and tcb.parent_listen_idx != null) {
                self.releaseSlot(tcb);
            }
            return;
        }

        if (!hdr.hasFlag(wire.flag_ack)) return;

        // ACK processing.
        if (tcb.state == .syn_received) {
            if (wire.seqGt(hdr.ack_num, tcb.snd_una) and wire.seqLe(hdr.ack_num, tcb.snd_nxt)) {
                if (hdr.ack_num == tcb.snd_nxt) {
                    tcb.snd_una = hdr.ack_num;
                    tcb.snd_wnd = @as(u32, hdr.window) << tcb.snd_wscale;
                    tcb.state = .established;
                    tcb.syn_pending = false;
                    tcb.rto_active = false;
                    tcb.rto_retries = 0;
                }
            } else {
                self.sendStatelessRst(tcb.remote.ip, seg);
                return;
            }
        } else {
            self.handleAck(tcb, hdr, seg.payload.len, now_ms);
            if (tcb.state == .closed) return;
        }

        // Payload and FIN processing.
        if (tcb.state == .established or tcb.state == .fin_wait_1 or tcb.state == .fin_wait_2) {
            self.handleDataAndFin(tcb, seg, now_ms);
        } else if (tcb.state == .time_wait and hdr.hasFlag(wire.flag_fin)) {
            // Re-ACK retransmitted FIN and refresh 2*MSL timer.
            tcb.ack_pending = true;
            tcb.time_wait_deadline_ms = now_ms +| time_wait_ms;
        }
    }

    fn handleAck(self: *TcpManager, tcb: *Tcb, hdr: wire.Header, payload_len: usize, now_ms: u64) void {
        tcb.snd_wnd = @as(u32, hdr.window) << tcb.snd_wscale;

        if (wire.seqGt(hdr.ack_num, tcb.snd_nxt)) {
            // ACK for unsent data: reply with current ACK.
            tcb.ack_pending = true;
            return;
        }

        if (tcb.sack_enabled and hdr.sack_blocks.len > 0) {
            tcb.sack_scoreboard.update(tcb.snd_una, tcb.snd_nxt, hdr.sack_blocks);
        }

        if (wire.seqGt(hdr.ack_num, tcb.snd_una)) {
            const acked_total: usize = @intCast(hdr.ack_num -% tcb.snd_una);
            const data_acked = @min(acked_total, tcb.tx_in_flight);
            if (data_acked > 0) {
                tcb.tx_ring.dropFront(data_acked);
                tcb.tx_in_flight -= data_acked;
            }
            if (tcb.fin_sent and !tcb.fin_acked and acked_total > data_acked) {
                tcb.fin_acked = true;
            }
            tcb.snd_una = hdr.ack_num;
            tcb.sack_scoreboard.pruneBelow(tcb.snd_una);
            tcb.dup_ack_count = 0;
            tcb.rto_retries = 0;

            if (tcb.ts_enabled) {
                if (hdr.timestamp) |ts| {
                    if (ts.ts_ecr != 0) {
                        const now32: u32 = @truncate(now_ms);
                        const diff = opts.tsDiff(now32, ts.ts_ecr);
                        if (diff >= 0) tcb.updateRtt(@intCast(diff));
                    }
                }
            } else if (tcb.rtt_timing and wire.seqGe(hdr.ack_num, tcb.rtt_seq)) {
                tcb.rtt_timing = false;
                if (now_ms >= tcb.rtt_start_ms) {
                    tcb.updateRtt(now_ms - tcb.rtt_start_ms);
                }
            }

            const action = tcb.cc.onNewAck(hdr.ack_num, @intCast(data_acked), tcb.srtt_ms, now_ms);
            if (action == .partial_ack_retransmit and tcb.tx_in_flight > 0) {
                tcb.retransmit_seq = if (tcb.sack_scoreboard.firstHole(tcb.snd_una)) |h| h.left_edge else tcb.snd_una;
                tcb.retransmit_pending = true;
                self.retransmit_count +|= 1;
            }

            if (tcb.tx_in_flight > 0 or (tcb.fin_sent and !tcb.fin_acked)) {
                tcb.armRto(now_ms);
            } else {
                tcb.rto_active = false;
            }

            // State transitions driven by FIN acknowledgement.
            if (tcb.fin_acked) {
                switch (tcb.state) {
                    .fin_wait_1 => tcb.state = .fin_wait_2,
                    .closing => {
                        tcb.state = .time_wait;
                        tcb.time_wait_deadline_ms = now_ms +| time_wait_ms;
                        tcb.rto_active = false;
                    },
                    .last_ack => {
                        tcb.state = .closed;
                        tcb.rto_active = false;
                    },
                    else => {},
                }
            }
        } else if (hdr.ack_num == tcb.snd_una and payload_len == 0 and tcb.tx_in_flight > 0) {
            // Duplicate ACK / SACK detection (RFC 5681 / RFC 6582 / RFC 6675).
            tcb.dup_ack_count +|= 1;
            const action = tcb.cc.onDupAck(tcb.snd_nxt, @intCast(tcb.tx_in_flight), now_ms);
            if (action == .fast_retransmit) {
                tcb.retransmit_seq = if (tcb.sack_scoreboard.firstHole(tcb.snd_una)) |h| h.left_edge else tcb.snd_una;
                tcb.retransmit_pending = true;
                tcb.rtt_timing = false;
                self.retransmit_count +|= 1;
            }
        }
    }

    fn handleDataAndFin(self: *TcpManager, tcb: *Tcb, seg: wire.Segment, now_ms: u64) void {
        _ = self;
        const hdr = seg.header;
        const payload = seg.payload;
        const has_fin = hdr.hasFlag(wire.flag_fin);

        if (payload.len > 0 or has_fin) {
            if (wire.seqLe(hdr.seq_num, tcb.rcv_nxt)) {
                // In-order or overlapping prefix.
                const overlap: usize = @intCast(tcb.rcv_nxt -% hdr.seq_num);
                if (overlap <= payload.len) {
                    const fresh = payload[overlap..];
                    const written = tcb.rx_ring.push(fresh);
                    tcb.rcv_nxt = tcb.rcv_nxt +% @as(u32, @intCast(written));
                    tcb.ack_pending = true;

                    // Apply FIN if all payload bytes preceding FIN were consumed; discard any post-FIN OOO.
                    if (has_fin and written == fresh.len) {
                        tcb.ooo_valid = false;
                        applyFin(tcb, now_ms);
                    } else if (tcb.ooo_valid and wire.seqLe(tcb.ooo_seq, tcb.rcv_nxt)) {
                        const ooo_overlap: usize = @intCast(tcb.rcv_nxt -% tcb.ooo_seq);
                        if (ooo_overlap <= tcb.ooo_len) {
                            const ooo_fresh = tcb.ooo_data[ooo_overlap..tcb.ooo_len];
                            const ooo_written = tcb.rx_ring.push(ooo_fresh);
                            tcb.rcv_nxt = tcb.rcv_nxt +% @as(u32, @intCast(ooo_written));
                            if (ooo_written == ooo_fresh.len) {
                                const ooo_fin = tcb.ooo_fin;
                                tcb.ooo_valid = false;
                                if (ooo_fin) {
                                    applyFin(tcb, now_ms);
                                }
                            }
                        } else {
                            tcb.ooo_valid = false;
                        }
                    }
                } else {
                    // Pure duplicate segment: re-ACK.
                    tcb.ack_pending = true;
                }
            } else {
                // Future out-of-order segment: stash in single OOO slot and send dup ACK.
                if (!tcb.ooo_valid and payload.len <= tcb.ooo_data.len) {
                    tcb.ooo_valid = true;
                    tcb.ooo_seq = hdr.seq_num;
                    tcb.ooo_len = @intCast(payload.len);
                    tcb.ooo_fin = has_fin;
                    @memcpy(tcb.ooo_data[0..payload.len], payload);
                }
                tcb.ack_pending = true;
            }
        }
    }

    fn applyFin(tcb: *Tcb, now_ms: u64) void {
        tcb.ack_pending = true;
        switch (tcb.state) {
            .established => {
                tcb.rcv_nxt = tcb.rcv_nxt +% 1;
                tcb.state = .close_wait;
            },
            .fin_wait_1 => {
                tcb.rcv_nxt = tcb.rcv_nxt +% 1;
                if (tcb.fin_acked) {
                    tcb.state = .time_wait;
                    tcb.time_wait_deadline_ms = now_ms +| time_wait_ms;
                    tcb.rto_active = false;
                } else {
                    tcb.state = .closing;
                }
            },
            .fin_wait_2 => {
                tcb.rcv_nxt = tcb.rcv_nxt +% 1;
                tcb.state = .time_wait;
                tcb.time_wait_deadline_ms = now_ms +| time_wait_ms;
                tcb.rto_active = false;
            },
            else => {},
        }
    }

    fn sendStatelessRst(self: *TcpManager, dst_ip: types.Ipv4Addr, seg: wire.Segment) void {
        if (seg.header.hasFlag(wire.flag_ack)) {
            self.enqueueRst(dst_ip, .{
                .src_port = seg.header.dst_port,
                .dst_port = seg.header.src_port,
                .seq_num = seg.header.ack_num,
                .ack_num = 0,
                .flags = wire.flag_rst,
                .window = 0,
            });
        } else {
            self.enqueueRst(dst_ip, .{
                .src_port = seg.header.dst_port,
                .dst_port = seg.header.src_port,
                .seq_num = 0,
                .ack_num = seg.header.seq_num +% seg.segLen(),
                .flags = wire.flag_rst | wire.flag_ack,
                .window = 0,
            });
        }
    }

    fn enqueueRst(self: *TcpManager, dst_ip: types.Ipv4Addr, header: wire.Header) void {
        for (&self.pending_rsts) |*slot| {
            if (!slot.active) {
                slot.* = .{
                    .active = true,
                    .dst_ip = dst_ip,
                    .header = header,
                };
                return;
            }
        }
    }

    fn allocSlot(self: *TcpManager) types.Error!u8 {
        for (&self.tcbs, 0..) |*tcb, i| {
            if (!tcb.in_use) return @intCast(i);
        }
        return error.SocketLimitReached;
    }

    fn releaseSlot(self: *TcpManager, tcb: *Tcb) void {
        _ = self;
        const next_gen = tcb.generation +% 1;
        tcb.resetForReuse();
        tcb.in_use = false;
        tcb.generation = if (next_gen == 0) 1 else next_gen;
    }

    fn allocEphemeralPort(self: *TcpManager) types.Error!u16 {
        const span: usize = @as(usize, ephemeral_end - ephemeral_start) + 1;
        for (0..span) |_| {
            const candidate = self.next_ephemeral;
            self.next_ephemeral = if (candidate == ephemeral_end) ephemeral_start else candidate + 1;
            var used = false;
            for (&self.tcbs) |*tcb| {
                if (tcb.in_use and tcb.local_port == candidate) {
                    used = true;
                    break;
                }
            }
            if (!used) return candidate;
        }
        return error.PortInUse;
    }

    fn computeIsn(self: *TcpManager, local_port: u16, remote: types.Endpoint, now_ms: u64) u32 {
        var fresh: [4]u8 = @splat(0);
        if (self.entropy_fn) |f| {
            if (!self.isn_secret_ready) {
                var key: [16]u8 = @splat(0);
                if (f(self.entropy_ctx, &key)) {
                    self.isn_secret = key;
                    self.isn_secret_ready = true;
                }
            }
            _ = f(self.entropy_ctx, &fresh);
        } else if (!self.isn_secret_ready) {
            self.isn_secret = deriveSeedKey(self.next_iss);
            self.isn_secret_ready = true;
        }

        var msg: [20]u8 = undefined;
        std.mem.writeInt(u16, msg[0..2], local_port, .little);
        @memcpy(msg[2..6], &remote.ip.octets);
        std.mem.writeInt(u16, msg[6..8], remote.port, .little);
        std.mem.writeInt(u32, msg[8..12], self.isn_counter, .little);
        @memcpy(msg[12..16], &fresh);
        std.mem.writeInt(u32, msg[16..20], self.next_iss, .little);

        const mac = sipHash64(&self.isn_secret, &msg);
        const hash32: u32 = @truncate(mac ^ (mac >> 32));
        // RFC 6528 Section 3: 4 us clock tick equivalent (250 ticks per ms).
        const timer32: u32 = @truncate(now_ms *% 250);
        self.isn_counter +%= 1;
        const isn = timer32 +% hash32;
        self.next_iss = isn;
        return isn;
    }

    fn getTcbConst(self: *const TcpManager, handle: SocketHandle) types.Error!*const Tcb {
        if (handle.index >= max_sockets) return error.InvalidHandle;
        const tcb = &self.tcbs[handle.index];
        if (!tcb.in_use or tcb.generation != handle.generation) return error.InvalidHandle;
        return tcb;
    }

    fn getTcbMut(self: *TcpManager, handle: SocketHandle) types.Error!*Tcb {
        if (handle.index >= max_sockets) return error.InvalidHandle;
        const tcb = &self.tcbs[handle.index];
        if (!tcb.in_use or tcb.generation != handle.generation) return error.InvalidHandle;
        return tcb;
    }
};

test "TCP wrapping sequence arithmetic across 0xFFFFFFFF boundary" {
    const hi: u32 = 0xffff_fffe;
    const lo: u32 = 0x0000_0005;
    try testing.expect(tcp_wire.seqLt(hi, lo));
    try testing.expect(tcp_wire.seqGt(lo, hi));
    try testing.expectEqual(@as(i32, 7), tcp_wire.seqDiff(lo, hi));
    try testing.expect(tcp_wire.seqInHalfOpen(0, hi, lo));
    try testing.expect(!tcp_wire.seqInHalfOpen(lo, hi, lo));
}

const tcp_wire = @import("tcp_wire.zig");
const testing = std.testing;

const client_ip = types.Ipv4Addr.init(10, 10, 0, 2);
const server_ip = types.Ipv4Addr.init(10, 10, 0, 1);

fn pumpPair(
    a: *TcpManager,
    a_ip: types.Ipv4Addr,
    b: *TcpManager,
    b_ip: types.Ipv4Addr,
    now_ms: u64,
    drop_a_to_b_once: *bool,
) !usize {
    var moved: usize = 0;
    var buf: [1500]u8 = undefined;

    a.tick(now_ms);
    b.tick(now_ms);

    while (try a.pollTx(a_ip, &buf, now_ms)) |tx| {
        if (drop_a_to_b_once.*) {
            drop_a_to_b_once.* = false;
            continue;
        }
        const seg = try tcp_wire.parse(a_ip, tx.dst_ip, buf[0..tx.len]);
        b.handleSegment(a_ip, seg, now_ms);
        moved += 1;
    }
    while (try b.pollTx(b_ip, &buf, now_ms)) |tx| {
        const seg = try tcp_wire.parse(b_ip, tx.dst_ip, buf[0..tx.len]);
        a.handleSegment(b_ip, seg, now_ms);
        moved += 1;
    }
    return moved;
}

test "TCP wire encode/parse with MSS option and bad checksum rejection" {
    var buf: [64]u8 = undefined;
    const len = try tcp_wire.encode(&buf, client_ip, server_ip, .{
        .src_port = 50000,
        .dst_port = 443,
        .seq_num = 0x1234_5678,
        .ack_num = 0,
        .flags = tcp_wire.flag_syn,
        .window = 4096,
        .mss = 1460,
    }, &.{});
    try testing.expectEqual(@as(usize, 24), len);

    const seg = try tcp_wire.parse(client_ip, server_ip, buf[0..len]);
    try testing.expectEqual(@as(u16, 50000), seg.header.src_port);
    try testing.expectEqual(@as(u16, 443), seg.header.dst_port);
    try testing.expectEqual(@as(?u16, 1460), seg.header.mss);
    try testing.expect(seg.header.hasFlag(tcp_wire.flag_syn));

    buf[23] ^= 0x01;
    try testing.expectError(error.BadChecksum, tcp_wire.parse(client_ip, server_ip, buf[0..len]));
}

test "TCP 3-way handshake, multi-MSS transfer (12 KiB), and graceful FIN + TIME_WAIT" {
    var client = TcpManager.init(0xffff_fc00); // Forces sequence wraparound mid-stream!
    var server = TcpManager.init(0x2000_0000);

    const listen_h = try server.listen(7000);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 7000 }, 100);
    try testing.expectEqual(State.syn_sent, try client.socketState(cli_h));

    var no_drop = false;
    var now: u64 = 100;
    var srv_h: ?SocketHandle = null;
    for (0..8) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 10;
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }

    try testing.expect(srv_h != null);
    try testing.expectEqual(State.established, try client.socketState(cli_h));
    try testing.expectEqual(State.established, try server.socketState(srv_h.?));

    // Stream 12 KiB across multiple MSS segments & sliding window updates.
    const total_bytes: usize = 12 * 1024;
    var tx_pattern: [total_bytes]u8 = undefined;
    for (&tx_pattern, 0..) |*b, i| b.* = @truncate((i * 31 + 7) & 0xff);

    var rx_accum: [total_bytes]u8 = undefined;
    var sent: usize = 0;
    var received: usize = 0;

    var rounds: usize = 0;
    while (received < total_bytes and rounds < 200) : (rounds += 1) {
        if (sent < total_bytes) {
            const chunk = @min(total_bytes - sent, 1024);
            sent += try client.send(cli_h, tx_pattern[sent .. sent + chunk]);
        }
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 5;
        while (received < total_bytes) {
            const n = try server.recv(srv_h.?, rx_accum[received..]);
            if (n == 0) break;
            received += n;
        }
    }

    try testing.expectEqual(total_bytes, sent);
    try testing.expectEqual(total_bytes, received);
    try testing.expectEqualSlices(u8, &tx_pattern, &rx_accum);

    // Active close by client -> server sees CLOSE_WAIT -> server closes -> client enters TIME_WAIT.
    try client.close(cli_h);
    for (0..6) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 10;
    }
    try testing.expectEqual(State.close_wait, try server.socketState(srv_h.?));
    try testing.expectEqual(State.fin_wait_2, try client.socketState(cli_h));

    try server.close(srv_h.?);
    for (0..6) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 10;
    }
    try testing.expectEqual(State.closed, try server.socketState(srv_h.?));
    try testing.expectEqual(State.time_wait, try client.socketState(cli_h));

    // Advance past TIME_WAIT (2000ms) -> closed.
    now += TcpManager.time_wait_ms + 50;
    client.tick(now);
    try testing.expectEqual(State.closed, try client.socketState(cli_h));
}

test "TCP RTO timer retransmits dropped data segment and completes delivery" {
    var client = TcpManager.init(0x3000_0000);
    var server = TcpManager.init(0x4000_0000);

    const listen_h = try server.listen(8080);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 8080 }, 0);

    var drop_once = false;
    var now: u64 = 0;
    var srv_h: ?SocketHandle = null;
    for (0..6) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &drop_once);
        now += 10;
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);

    // Send data and drop the first transmission on the wire.
    const msg = "retransmit-me-reliably";
    try testing.expectEqual(msg.len, try client.send(cli_h, msg));
    drop_once = true;
    _ = try pumpPair(&client, client_ip, &server, server_ip, now, &drop_once);

    var rx: [64]u8 = undefined;
    try testing.expectEqual(@as(usize, 0), try server.recv(srv_h.?, &rx));

    // Advance clock past initial RTO (300ms) -> client must retransmit and server receives.
    now += TcpManager.initial_rto_ms + 50;
    for (0..4) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &drop_once);
        now += 10;
    }

    try testing.expect(client.retransmit_count >= 1);
    const got = try server.recv(srv_h.?, &rx);
    try testing.expectEqualStrings(msg, rx[0..got]);
}

test "TCP RST on closed port refuses connection and abort resets peer" {
    var client = TcpManager.init(0x5000_0000);
    var server = TcpManager.init(0x6000_0000);

    // Connect to closed port -> server replies RST|ACK -> client sees ConnectionRefused.
    const refused_h = try client.connect(.{ .ip = server_ip, .port = 9999 }, 0);
    var no_drop = false;
    for (0..4) |step| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, step * 10, &no_drop);
    }
    try testing.expectEqual(State.closed, try client.socketState(refused_h));
    try testing.expectEqual(@as(?types.Error, error.ConnectionRefused), try client.lastError(refused_h));
    try client.release(refused_h);

    // Establish connection, then client aborts -> server receives RST -> ConnectionReset.
    const listen_h = try server.listen(9000);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 9000 }, 100);
    var srv_h: ?SocketHandle = null;
    for (0..6) |step| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, 100 + step * 10, &no_drop);
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);
    try client.abort(cli_h);
    _ = try pumpPair(&client, client_ip, &server, server_ip, 200, &no_drop);
    try testing.expectEqual(State.closed, try server.socketState(srv_h.?));
    try testing.expectEqual(@as(?types.Error, error.ConnectionReset), try server.lastError(srv_h.?));
}

test "TCP 3-duplicate-ACK fast retransmit fires before RTO deadline" {
    var client = TcpManager.init(0x7100_0000);
    var server = TcpManager.init(0x7200_0000);

    const listen_h = try server.listen(7100);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 7100 }, 0);
    var no_drop = false;
    var srv_h: ?SocketHandle = null;
    for (0..6) |i| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, i * 10, &no_drop);
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);

    // Queue 4 small chunks as 4 separate segments (using small sends interleaved with pollTx).
    var buf: [1500]u8 = undefined;
    var now: u64 = 100;
    const chunks = [_][]const u8{ "AAAA", "BBBB", "CCCC", "DDDD" };
    for (chunks, 0..) |chunk, idx| {
        _ = try client.send(cli_h, chunk);
        const tx = (try client.pollTx(client_ip, &buf, now)).?;
        if (idx == 0) continue; // Drop first segment!
        const seg = try tcp_wire.parse(client_ip, tx.dst_ip, buf[0..tx.len]);
        server.handleSegment(client_ip, seg, now);
        // Deliver duplicate ACK immediately back to client (well before 300ms RTO!).
        while (try server.pollTx(server_ip, &buf, now)) |ack_tx| {
            const ack_seg = try tcp_wire.parse(server_ip, ack_tx.dst_ip, buf[0..ack_tx.len]);
            client.handleSegment(server_ip, ack_seg, now);
        }
        now += 5;
    }

    // Fast retransmit must have fired before RTO (elapsed only 20ms < 300ms).
    try testing.expect(client.retransmit_count >= 1);
    const fast_rtx = (try client.pollTx(client_ip, &buf, now)).?;
    try testing.expect(fast_rtx.is_retransmit);
    const rtx_seg = try tcp_wire.parse(client_ip, fast_rtx.dst_ip, buf[0..fast_rtx.len]);
    server.handleSegment(client_ip, rtx_seg, now);

    // Server should immediately have at least "AAAA" + OOO-buffered "BBBB" in order.
    var rx: [32]u8 = undefined;
    const n = try server.recv(srv_h.?, &rx);
    try testing.expect(n >= 8);
    try testing.expectEqualStrings("AAAABBBB", rx[0..8]);
}

test "TCP simultaneous close transitions through CLOSING -> TIME_WAIT -> CLOSED" {
    var client = TcpManager.init(0x8100_0000);
    var server = TcpManager.init(0x8200_0000);

    const listen_h = try server.listen(8100);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 8100 }, 0);
    var no_drop = false;
    var srv_h: ?SocketHandle = null;
    for (0..6) |i| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, i * 10, &no_drop);
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);

    // Both sides initiate close before either FIN is delivered.
    try client.close(cli_h);
    try server.close(srv_h.?);

    var c_fin: [128]u8 = undefined;
    var s_fin: [128]u8 = undefined;
    const c_tx = (try client.pollTx(client_ip, &c_fin, 100)).?;
    const s_tx = (try server.pollTx(server_ip, &s_fin, 100)).?;

    server.handleSegment(client_ip, try tcp_wire.parse(client_ip, server_ip, c_fin[0..c_tx.len]), 105);
    client.handleSegment(server_ip, try tcp_wire.parse(server_ip, client_ip, s_fin[0..s_tx.len]), 105);

    try testing.expectEqual(State.closing, try client.socketState(cli_h));
    try testing.expectEqual(State.closing, try server.socketState(srv_h.?));

    for (0..4) |i| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, 110 + i * 10, &no_drop);
    }
    try testing.expectEqual(State.time_wait, try client.socketState(cli_h));
    try testing.expectEqual(State.time_wait, try server.socketState(srv_h.?));

    client.tick(110 + TcpManager.time_wait_ms + 100);
    server.tick(110 + TcpManager.time_wait_ms + 100);
    try testing.expectEqual(State.closed, try client.socketState(cli_h));
    try testing.expectEqual(State.closed, try server.socketState(srv_h.?));
}

test "TCP zero-window backpressure pauses sender and resumes after recv()" {
    var client = TcpManager.init(0x9100_0000);
    var server = TcpManager.init(0x9200_0000);

    const listen_h = try server.listen(8200);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 8200 }, 0);
    var no_drop = false;
    var srv_h: ?SocketHandle = null;
    for (0..6) |i| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, i * 10, &no_drop);
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);

    // Fill server's 4096-byte RX buffer without calling recv(), plus queue extra data at client.
    var payload: [6000]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @truncate(i);
    var sent: usize = 0;
    var now: u64 = 100;
    for (0..12) |_| {
        if (sent < payload.len) {
            sent += try client.send(cli_h, payload[sent..]);
        }
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 10;
    }

    // Now drain server RX buffer; window update ACK opens peer window and remaining bytes arrive.
    var received: [6000]u8 = undefined;
    var got_total: usize = 0;
    for (0..40) |_| {
        while (got_total < payload.len) {
            const n = try server.recv(srv_h.?, received[got_total..]);
            if (n == 0) break;
            got_total += n;
        }
        if (sent < payload.len) {
            sent += try client.send(cli_h, payload[sent..]);
        }
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 10;
        if (got_total == payload.len) break;
    }

    try testing.expectEqual(payload.len, sent);
    try testing.expectEqual(payload.len, got_total);
    try testing.expectEqualSlices(u8, &payload, &received);
}

test "TCP blackholed SYN exhausts RTO retries and fails with Timeout" {
    var client = TcpManager.init(0xa100_0000);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 12345 }, 0);

    var buf: [128]u8 = undefined;
    var now: u64 = 0;
    while (now < 100_000) : (now += 100) {
        client.tick(now);
        while (try client.pollTx(client_ip, &buf, now) != null) {}
        if ((try client.socketState(cli_h)) == .closed) break;
    }

    try testing.expectEqual(State.closed, try client.socketState(cli_h));
    try testing.expectEqual(@as(?types.Error, error.Timeout), try client.lastError(cli_h));
    try testing.expectEqual(@as(u32, TcpManager.max_rto_retries), client.retransmit_count);
}

test "TCP negotiates Window Scale, SACK-Permitted, and PAWS rejects stale timestamps" {
    var client = TcpManager.init(0xb100_0000);
    var server = TcpManager.init(0xb200_0000);
    client.setCongestionAlgorithm(.new_reno);
    server.setCongestionAlgorithm(.cubic);

    const listen_h = try server.listen(8300);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 8300 }, 1000);
    var no_drop = false;
    var srv_h: ?SocketHandle = null;
    for (0..6) |i| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, 1000 + i * 10, &no_drop);
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);

    // Verify RFC 7323 & RFC 2018 features negotiated on both TCBs.
    const c_tcb = &client.tcbs[cli_h.index];
    const s_tcb = &server.tcbs[srv_h.?.index];
    try testing.expect(c_tcb.wscale_enabled and s_tcb.wscale_enabled);
    try testing.expect(c_tcb.sack_enabled and s_tcb.sack_enabled);
    try testing.expect(c_tcb.ts_enabled and s_tcb.ts_enabled);

    // Inject a stale-timestamp segment (ts_val < ts_recent): PAWS must reject it.
    const stale_seg: tcp_wire.Segment = .{
        .header = .{
            .src_port = c_tcb.local_port,
            .dst_port = 8300,
            .seq_num = s_tcb.rcv_nxt,
            .ack_num = s_tcb.snd_nxt,
            .flags = tcp_wire.flag_ack | tcp_wire.flag_psh,
            .window = 1024,
            .timestamp = .{ .ts_val = s_tcb.ts_recent -% 50, .ts_ecr = 1000 },
        },
        .payload = "stale-payload",
    };
    server.handleSegment(client_ip, stale_seg, 1200);
    try testing.expectEqual(@as(u32, 1), server.paws_drops);
    var rx: [32]u8 = undefined;
    try testing.expectEqual(@as(usize, 0), try server.recv(srv_h.?, &rx));
}

test "passive SYN -> SYN-ACK options/checksum and pollTx in-place new/retransmit/short-buf" {
    const hil_server_ip = types.Ipv4Addr.init(192, 168, 1, 42);
    const hil_client_ip = types.Ipv4Addr.init(192, 168, 1, 10);
    var server = TcpManager.init(0x2468_ace0);
    const lh = try server.listen(7);

    var wire_buf: [1500]u8 = @splat(0);
    const syn_len = try wire.encode(&wire_buf, hil_client_ip, hil_server_ip, .{
        .src_port = 54321,
        .dst_port = 7,
        .seq_num = 0x1234_5678,
        .ack_num = 0,
        .flags = wire.flag_syn,
        .window = 64240,
        .mss = 1460,
        .wscale = 7,
        .sack_permitted = true,
        .timestamp = .{ .ts_val = 0x0001_0002, .ts_ecr = 0 },
    }, &.{});
    const syn_seg = try wire.parse(hil_client_ip, hil_server_ip, wire_buf[0..syn_len]);
    server.handleSegment(hil_client_ip, syn_seg, 1000);

    const sa_meta = (try server.pollTx(hil_server_ip, &wire_buf, 1010)) orelse return error.TestExpectedSynAck;
    const sa_seg = try wire.parse(hil_server_ip, hil_client_ip, wire_buf[0..sa_meta.len]);
    try testing.expectEqual(@as(u16, 7), sa_seg.header.src_port);
    try testing.expectEqual(@as(u16, 54321), sa_seg.header.dst_port);
    try testing.expectEqual(@as(u8, wire.flag_syn | wire.flag_ack), sa_seg.header.flags);
    try testing.expectEqual(@as(u32, 0x1234_5679), sa_seg.header.ack_num);
    try testing.expectEqual(@as(?u16, 1460), sa_seg.header.mss);
    try testing.expectEqual(@as(u32, 0x0001_0002), sa_seg.header.timestamp.?.ts_ecr);

    const ack_len = try wire.encode(&wire_buf, hil_client_ip, hil_server_ip, .{
        .src_port = 54321,
        .dst_port = 7,
        .seq_num = 0x1234_5679,
        .ack_num = sa_seg.header.seq_num +% 1,
        .flags = wire.flag_ack,
        .window = 502,
        .timestamp = .{ .ts_val = 0x0001_0005, .ts_ecr = sa_seg.header.timestamp.?.ts_val },
    }, &.{});
    server.handleSegment(hil_client_ip, try wire.parse(hil_client_ip, hil_server_ip, wire_buf[0..ack_len]), 1020);
    const ch = (try server.accept(lh)) orelse return error.TestExpectedAcceptedConn;

    var payload: [256]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @truncate(i);
    try testing.expectEqual(@as(usize, 256), try server.send(ch, &payload));

    // Too-small buffer must fail cleanly without advancing tx_in_flight/snd_nxt.
    var tiny: [40]u8 = @splat(0);
    const saved_nxt = server.tcbs[ch.index].snd_nxt;
    try testing.expectError(error.BufferTooSmall, server.pollTx(hil_server_ip, &tiny, 1030));
    try testing.expectEqual(@as(usize, 0), server.tcbs[ch.index].tx_in_flight);
    try testing.expectEqual(saved_nxt, server.tcbs[ch.index].snd_nxt);

    // New data encoded in-place matches payload byte-exact with valid TCP checksum.
    const tx_meta = (try server.pollTx(hil_server_ip, &wire_buf, 1030)) orelse return error.TestExpectedData;
    try testing.expect(!tx_meta.is_retransmit);
    const data_seg = try wire.parse(hil_server_ip, hil_client_ip, wire_buf[0..tx_meta.len]);
    try testing.expectEqualSlices(u8, &payload, data_seg.payload);

    // Retransmit encoded in-place also matches payload byte-exact.
    server.tick(1030 + TcpManager.initial_rto_ms);
    const rtx_meta = (try server.pollTx(hil_server_ip, &wire_buf, 1030 + TcpManager.initial_rto_ms)) orelse return error.TestExpectedRtx;
    try testing.expect(rtx_meta.is_retransmit);
    const rtx_seg = try wire.parse(hil_server_ip, hil_client_ip, wire_buf[0..rtx_meta.len]);
    try testing.expectEqualSlices(u8, &payload, rtx_seg.payload);
    try testing.expectEqual(data_seg.header.seq_num, rtx_seg.header.seq_num);
}

test {
    std.testing.refAllDecls(tcp_torture_tests);
}

const tcp_torture_tests = struct {
    const net = @import("stack_root.zig");

    const t_testing = std.testing;

    const client_mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x17, 0x29, 0x01 });
    const server_mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x17, 0x29, 0x02 });
    const t_client_ip = net.types.Ipv4Addr.init(10, 42, 0, 10);
    const t_server_ip = net.types.Ipv4Addr.init(10, 42, 0, 20);
    const mask24 = net.types.Ipv4Addr.init(255, 255, 255, 0);

    const Pair = struct {
        sw: net.virtual_net.VirtualSwitch,
        client: net.stack.Stack,
        server: net.stack.Stack,

        fn init(faults: net.virtual_net.FaultProfile, cc_algo: net.tcp_cc.Algorithm) Pair {
            var p: Pair = .{
                .sw = net.virtual_net.VirtualSwitch.init(faults),
                .client = net.stack.Stack.init(.{
                    .mac = client_mac,
                    .ip = t_client_ip,
                    .subnet_mask = mask24,
                }),
                .server = net.stack.Stack.init(.{
                    .mac = server_mac,
                    .ip = t_server_ip,
                    .subnet_mask = mask24,
                }),
            };
            p.client.tcp_mgr.setCongestionAlgorithm(cc_algo);
            p.server.tcp_mgr.setCongestionAlgorithm(cc_algo);
            return p;
        }

        fn runStreamTransfer(
            self: *Pair,
            comptime total_bytes: usize,
            port: u16,
            step_ms: u64,
            max_rounds: usize,
        ) !void {
            var port_c = self.sw.attachPort(0, client_mac);
            var port_s = self.sw.attachPort(1, server_mac);
            const link_c = port_c.linkDevice();
            const link_s = port_s.linkDevice();

            const listen_h = try self.server.tcpListen(port);
            const cli_h = try self.client.tcpConnect(.{ .ip = t_server_ip, .port = port }, 0);

            var pattern: [total_bytes]u8 = undefined;
            for (&pattern, 0..) |*b, i| b.* = @truncate((i * 73 + 19) & 0xff);
            var rx_buf: [total_bytes]u8 = @splat(0);

            var srv_h: ?net.tcp.SocketHandle = null;
            var sent: usize = 0;
            var got: usize = 0;
            var now: u64 = 0;

            for (0..max_rounds) |_| {
                self.sw.setNow(now);
                self.client.poll(link_c, now);
                self.server.poll(link_s, now);

                if (srv_h == null) srv_h = try self.server.tcpAccept(listen_h);
                if (srv_h != null and sent < total_bytes) {
                    const state = try self.client.tcpState(cli_h);
                    if (state == .established) {
                        const chunk = @min(total_bytes - sent, 1024);
                        sent += try self.client.tcpSend(cli_h, pattern[sent .. sent + chunk]);
                    }
                }
                if (srv_h) |sh| {
                    while (got < total_bytes) {
                        const n = try self.server.tcpRecv(sh, rx_buf[got..]);
                        if (n == 0) break;
                        got += n;
                    }
                }
                if (got == total_bytes) break;
                now += step_ms;
            }

            try t_testing.expectEqual(total_bytes, sent);
            try t_testing.expectEqual(total_bytes, got);
            try t_testing.expectEqualSlices(u8, &pattern, &rx_buf);

            // Graceful teardown.
            try self.client.tcpClose(cli_h);
            try self.server.tcpClose(srv_h.?);
            for (0..40) |_| {
                now += step_ms;
                self.sw.setNow(now);
                self.client.poll(link_c, now);
                self.server.poll(link_s, now);
            }
        }
    };

    test "TCP torture: 10% stochastic packet loss under CUBIC delivers 16 KiB intact" {
        var pair = Pair.init(.{ .loss_ppm = 100_000, .latency_ms = 10, .prng_seed = 0x1729_0001 }, .cubic);
        try pair.runStreamTransfer(16 * 1024, 9001, 25, 2500);
        try t_testing.expect(pair.sw.dropped_frames > 0);
        try t_testing.expect(pair.client.tcp_mgr.retransmit_count > 0);
    }

    test "TCP torture: 8% loss + NewReno congestion control delivers 12 KiB intact" {
        var pair = Pair.init(.{ .loss_ppm = 80_000, .latency_ms = 15, .prng_seed = 0x1729_0002 }, .new_reno);
        try pair.runStreamTransfer(12 * 1024, 9002, 25, 2500);
        try t_testing.expect(pair.sw.dropped_frames > 0);
        try t_testing.expect(pair.client.tcp_mgr.retransmit_count > 0);
    }

    test "TCP torture: pair reordering + jitter delivers 12 KiB intact" {
        var pair = Pair.init(.{
            .reorder_pairs = true,
            .latency_ms = 10,
            .jitter_ms = 20,
            .prng_seed = 0x1729_0003,
        }, .cubic);
        try pair.runStreamTransfer(12 * 1024, 9003, 15, 2000);
        try t_testing.expect(pair.sw.reordered_frames > 0);
    }

    test "TCP torture: heavy duplication (every 2nd frame) delivers 8 KiB intact" {
        var pair = Pair.init(.{ .dup_every_n = 2, .latency_ms = 5 }, .cubic);
        try pair.runStreamTransfer(8 * 1024, 9004, 10, 1500);
        try t_testing.expect(pair.sw.duplicated_frames > 0);
    }

    test "TCP torture: MTU blackhole (700B drop ceiling) triggers PLPMTUD MSS fallback and completes" {
        var pair = Pair.init(.{ .mtu_blackhole_bytes = 700, .latency_ms = 5 }, .cubic);
        try pair.runStreamTransfer(8 * 1024, 9005, 50, 2000);
        try t_testing.expect(pair.sw.mtu_blackhole_drops > 0);
        try t_testing.expect(pair.client.tcp_mgr.retransmit_count >= 2);
    }

    test "TCP torture: mid-stream RST injection resets peer cleanly and allows slot reuse" {
        var pair = Pair.init(.{ .latency_ms = 5 }, .cubic);
        var port_c = pair.sw.attachPort(0, client_mac);
        var port_s = pair.sw.attachPort(1, server_mac);
        const link_c = port_c.linkDevice();
        const link_s = port_s.linkDevice();

        const listen_h = try pair.server.tcpListen(9006);
        var now: u64 = 0;

        for (0..4) |_| {
            const cli_h = try pair.client.tcpConnect(.{ .ip = t_server_ip, .port = 9006 }, now);
            var srv_h: ?net.tcp.SocketHandle = null;
            for (0..20) |_| {
                now += 10;
                pair.sw.setNow(now);
                pair.client.poll(link_c, now);
                pair.server.poll(link_s, now);
                if (srv_h == null) srv_h = try pair.server.tcpAccept(listen_h);
                if (srv_h != null) break;
            }
            try t_testing.expect(srv_h != null);
            _ = try pair.client.tcpSend(cli_h, "before-reset");
            now += 10;
            pair.sw.setNow(now);
            pair.client.poll(link_c, now);
            pair.server.poll(link_s, now);

            // Client aborts with RST mid-stream.
            try pair.client.tcpAbort(cli_h);
            for (0..8) |_| {
                now += 10;
                pair.sw.setNow(now);
                pair.client.poll(link_c, now);
                pair.server.poll(link_s, now);
            }
            try t_testing.expectEqual(net.tcp.State.closed, try pair.server.tcpState(srv_h.?));
            try t_testing.expectEqual(@as(?net.types.Error, error.ConnectionReset), try pair.server.tcp_mgr.lastError(srv_h.?));
            try pair.server.tcp_mgr.release(srv_h.?);
        }
    }

    test "IPv6 NDP + ICMPv6 Echo + Dual-stack UDPv6 end-to-end over VirtualSwitch" {
        var pair = Pair.init(.{ .latency_ms = 2 }, .cubic);
        pair.client.enableIpv6();
        pair.server.enableIpv6();
        var port_c = pair.sw.attachPort(0, client_mac);
        var port_s = pair.sw.attachPort(1, server_mac);
        const link_c = port_c.linkDevice();
        const link_s = port_s.linkDevice();

        const srv_sock = try pair.server.dualUdpBind(7777, false);
        var now: u64 = 0;
        // Complete DAD and exchange link-local Neighbor Cache entries via ICMPv6 Echo.
        for (0..30) |_| {
            pair.sw.setNow(now);
            pair.client.poll(link_c, now);
            pair.server.poll(link_s, now);
            now += 50;
        }

        // Seed neighbor MACs via link-local NS/NA exchange.
        pair.client.slaac.neighbors.insertOrUpdate(pair.server.slaac.link_local, server_mac, false, now);
        pair.server.slaac.neighbors.insertOrUpdate(pair.client.slaac.link_local, client_mac, false, now);

        // Send IPv6 Echo Request from client to server and verify server receives ICMPv6.
        var echo_buf: [64]u8 = undefined;
        const elen = try net.icmpv6_ndp.encodeEcho(
            &echo_buf,
            pair.client.slaac.link_local,
            pair.server.slaac.link_local,
            net.icmpv6_ndp.type_echo_request,
            0x1730,
            1,
            "ping6",
        );
        try pair.client.sendIpv6(
            pair.client.slaac.link_local,
            pair.server.slaac.link_local,
            net.ipv6.next_icmpv6,
            echo_buf[0..elen],
            now,
        );

        // Send dual-stack UDPv6 datagram from client to server port 7777.
        try pair.client.dualUdpSendTo(5555, .{
            .ip = .{ .v6 = pair.server.slaac.link_local },
            .port = 7777,
        }, "dual-stack-v6-ok", now);

        for (0..10) |_| {
            now += 10;
            pair.sw.setNow(now);
            pair.client.poll(link_c, now);
            pair.server.poll(link_s, now);
        }

        try t_testing.expect(pair.server.stats.ipv6_rx >= 2);
        try t_testing.expect(pair.server.stats.icmpv6_rx >= 1);
        var rx: [64]u8 = undefined;
        const dgram = (try pair.server.dualUdpRecvFrom(srv_sock, &rx)).?;
        try t_testing.expect(dgram.src.ip.isV6());
        try t_testing.expectEqualStrings("dual-stack-v6-ok", rx[0..dgram.len]);
    }

    test "adversarial TCP: out-of-window PAWS ts_recent poisoning blocked and duplicate FIN does not double-advance rcv_nxt" {
        const local_ip = net.types.Ipv4Addr.init(192, 0, 2, 10);
        const peer_ip = net.types.Ipv4Addr.init(192, 0, 2, 20);
        var mgr = net.tcp.TcpManager.init(0x2000_0001);
        const h = try mgr.connect(.{ .ip = peer_ip, .port = 8080 }, 0);
        var seg_buf: [128]u8 = undefined;
        const syn_tx = (try mgr.pollTx(local_ip, &seg_buf, 0)).?;
        const syn_seg = try net.tcp_wire.parse(local_ip, peer_ip, seg_buf[0..syn_tx.len]);
        const local_port = syn_seg.header.src_port;

        // Complete handshake with RFC 7323 Timestamps enabled (ts_val=1000).
        mgr.handleSegment(peer_ip, .{
            .header = .{
                .src_port = 8080,
                .dst_port = local_port,
                .seq_num = 5000,
                .ack_num = syn_seg.header.seq_num +% 1,
                .flags = net.tcp_wire.flag_syn | net.tcp_wire.flag_ack,
                .window = 4096,
                .mss = 1460,
                .timestamp = .{ .ts_val = 1000, .ts_ecr = syn_seg.header.timestamp.?.ts_val },
            },
            .payload = &.{},
        }, 10);
        _ = try mgr.pollTx(local_ip, &seg_buf, 10);

        // Inject out-of-window segment (seq < rcv_nxt) carrying huge ts_val=0x7000_0000.
        mgr.handleSegment(peer_ip, .{
            .header = .{
                .src_port = 8080,
                .dst_port = local_port,
                .seq_num = 4000,
                .ack_num = syn_seg.header.seq_num +% 1,
                .flags = net.tcp_wire.flag_ack,
                .window = 4096,
                .timestamp = .{ .ts_val = 0x7000_0000, .ts_ecr = 0 },
            },
            .payload = &.{},
        }, 20);

        // Legitimate in-window data segment with ts_val=1010 MUST NOT be dropped by PAWS!
        mgr.handleSegment(peer_ip, .{
            .header = .{
                .src_port = 8080,
                .dst_port = local_port,
                .seq_num = 5001,
                .ack_num = syn_seg.header.seq_num +% 1,
                .flags = net.tcp_wire.flag_ack | net.tcp_wire.flag_psh,
                .window = 4096,
                .timestamp = .{ .ts_val = 1010, .ts_ecr = 0 },
            },
            .payload = "ok!",
        }, 30);
        try t_testing.expectEqual(@as(u32, 0), mgr.paws_drops);
        var rx: [8]u8 = undefined;
        const n = try mgr.recv(h, &rx);
        try t_testing.expectEqualSlices(u8, "ok!", rx[0..n]);

        // Stash an out-of-order FIN at seq=5008, then deliver in-order data+FIN at seq=5004..5008.
        mgr.handleSegment(peer_ip, .{
            .header = .{
                .src_port = 8080,
                .dst_port = local_port,
                .seq_num = 5008,
                .ack_num = syn_seg.header.seq_num +% 1,
                .flags = net.tcp_wire.flag_ack | net.tcp_wire.flag_fin,
                .window = 4096,
                .timestamp = .{ .ts_val = 1020, .ts_ecr = 0 },
            },
            .payload = &.{},
        }, 40);

        mgr.handleSegment(peer_ip, .{
            .header = .{
                .src_port = 8080,
                .dst_port = local_port,
                .seq_num = 5004,
                .ack_num = syn_seg.header.seq_num +% 1,
                .flags = net.tcp_wire.flag_ack | net.tcp_wire.flag_fin,
                .window = 4096,
                .timestamp = .{ .ts_val = 1025, .ts_ecr = 0 },
            },
            .payload = "1234",
        }, 50);

        // rcv_nxt must be 5004 + 4 + 1 = 5009 (NOT 5010 from double-applied FIN).
        try t_testing.expectEqual(@as(u32, 5009), mgr.tcbs[h.index].rcv_nxt);
        try t_testing.expectEqual(net.tcp_tcb.State.close_wait, mgr.tcbs[h.index].state);
    }

    test "TCP ISN uses RFC 6528 SipHash-2-4 and CSPRNG hook instead of static +64001 steps" {
        const MockEntropy = struct {
            state: u64 = 0xD1B5_4A32_D192_ED03,
            calls: u32 = 0,
            fn fill(ctx_opt: ?*anyopaque, out: []u8) bool {
                const self: *@This() = @ptrCast(@alignCast(ctx_opt.?));
                self.calls += 1;
                for (out) |*b| {
                    self.state = self.state *% 6364136223846793005 +% 1442695040888963407;
                    b.* = @truncate(self.state >> 32);
                }
                return true;
            }
        };

        var mgr = net.tcp.TcpManager.init(0);
        const dst = net.types.Endpoint{ .ip = net.types.Ipv4Addr.init(192, 0, 2, 10), .port = 443 };
        const h1 = try mgr.connect(dst, 100);
        const h2 = try mgr.connect(dst, 100);
        const h3 = try mgr.connect(dst, 100);
        const isn1 = mgr.tcbs[h1.index].iss;
        const isn2 = mgr.tcbs[h2.index].iss;
        const isn3 = mgr.tcbs[h3.index].iss;
        try t_testing.expect(isn1 != 0x1000_0001);
        try t_testing.expect((isn2 -% isn1) != 64_001);
        try t_testing.expect((isn3 -% isn2) != (isn2 -% isn1));
        try mgr.abort(h1);
        try mgr.abort(h2);
        try mgr.abort(h3);

        var ent = MockEntropy{};
        var mgr_a = net.tcp.TcpManager.init(0);
        mgr_a.setEntropyHook(MockEntropy.fill, &ent);
        const ha = try mgr_a.connect(dst, 100);
        try t_testing.expect(ent.calls >= 2);
        try t_testing.expect(mgr_a.tcbs[ha.index].iss != isn1);
        try mgr_a.abort(ha);
    }
};

test "TCP unaccepted child SYN+RST releases TCB slot and RFC 5961 blocks blind in-window RST/SYN" {
    const srv_ip = types.Ipv4Addr.init(10, 0, 0, 1);
    const cli_ip = types.Ipv4Addr.init(10, 0, 0, 2);
    var server = TcpManager.init(0x5500_0000);
    _ = try server.listen(80);
    var wire_buf: [256]u8 = undefined;

    // 1. Repeated SYN + exact RST (> max_sockets times) must never leak TCB slots.
    for (0..20) |i| {
        const sport: u16 = @intCast(40000 + i);
        const seq0: u32 = @intCast(1000 + i * 10);
        const syn_len = try wire.encode(&wire_buf, cli_ip, srv_ip, .{
            .src_port = sport,
            .dst_port = 80,
            .seq_num = seq0,
            .ack_num = 0,
            .flags = wire.flag_syn,
            .window = 4096,
        }, &.{});
        const syn_seg = try wire.parse(cli_ip, srv_ip, wire_buf[0..syn_len]);
        server.handleSegment(cli_ip, syn_seg, 100 + i * 10);

        const rst_len = try wire.encode(&wire_buf, cli_ip, srv_ip, .{
            .src_port = sport,
            .dst_port = 80,
            .seq_num = seq0 +% 1, // exact rcv_nxt
            .ack_num = 0,
            .flags = wire.flag_rst,
            .window = 0,
        }, &.{});
        const rst_seg = try wire.parse(cli_ip, srv_ip, wire_buf[0..rst_len]);
        server.handleSegment(cli_ip, rst_seg, 105 + i * 10);
    }

    // All non-listener slots must still be free.
    const h = try server.connect(.{ .ip = cli_ip, .port = 9999 }, 500);
    try server.release(h);

    // 2. Establish a connection and test RFC 5961 Â§3.2 (in-window non-exact RST) & Â§4.2 (in-window SYN).
    var client = TcpManager.init(0x6600_0000);
    const listen_h = try server.listen(8080);
    const cli_h = try client.connect(.{ .ip = srv_ip, .port = 8080 }, 1000);
    var srv_h: ?SocketHandle = null;
    for (0..6) |step| {
        var tmp: [512]u8 = undefined;
        while (try client.pollTx(cli_ip, &tmp, 1000 + step * 10)) |m| {
            const s = try wire.parse(cli_ip, srv_ip, tmp[0..m.len]);
            server.handleSegment(cli_ip, s, 1000 + step * 10);
        }
        while (try server.pollTx(srv_ip, &tmp, 1000 + step * 10)) |m| {
            const s = try wire.parse(srv_ip, cli_ip, tmp[0..m.len]);
            client.handleSegment(srv_ip, s, 1000 + step * 10);
        }
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);
    try testing.expectEqual(State.established, try server.socketState(srv_h.?));

    const srv_tcb = &server.tcbs[srv_h.?.index];
    const expected_rcv_nxt = srv_tcb.rcv_nxt;
    const peer_port = srv_tcb.remote.port;

    // In-window non-exact RST (seq = rcv_nxt + 10) -> must NOT close, must trigger challenge ACK.
    const bad_rst_len = try wire.encode(&wire_buf, cli_ip, srv_ip, .{
        .src_port = peer_port,
        .dst_port = 8080,
        .seq_num = expected_rcv_nxt +% 10,
        .ack_num = 0,
        .flags = wire.flag_rst,
        .window = 0,
    }, &.{});
    server.handleSegment(cli_ip, try wire.parse(cli_ip, srv_ip, wire_buf[0..bad_rst_len]), 1200);
    try testing.expectEqual(State.established, try server.socketState(srv_h.?));
    const chal_rst = (try server.pollTx(srv_ip, &wire_buf, 1200)).?;
    const chal_rst_seg = try wire.parse(srv_ip, cli_ip, wire_buf[0..chal_rst.len]);
    try testing.expect(chal_rst_seg.header.hasFlag(wire.flag_ack));
    try testing.expect(!chal_rst_seg.header.hasFlag(wire.flag_rst));

    // In-window SYN on established connection -> must NOT close, must trigger challenge ACK.
    const bad_syn_len = try wire.encode(&wire_buf, cli_ip, srv_ip, .{
        .src_port = peer_port,
        .dst_port = 8080,
        .seq_num = expected_rcv_nxt +% 5,
        .ack_num = 0,
        .flags = wire.flag_syn,
        .window = 4096,
    }, &.{});
    server.handleSegment(cli_ip, try wire.parse(cli_ip, srv_ip, wire_buf[0..bad_syn_len]), 1210);
    try testing.expectEqual(State.established, try server.socketState(srv_h.?));
    const chal_syn = (try server.pollTx(srv_ip, &wire_buf, 1210)).?;
    const chal_syn_seg = try wire.parse(srv_ip, cli_ip, wire_buf[0..chal_syn.len]);
    try testing.expect(chal_syn_seg.header.hasFlag(wire.flag_ack));
    try testing.expect(!chal_syn_seg.header.hasFlag(wire.flag_rst));

    // Exact RST (seq == rcv_nxt) -> MUST close with ConnectionReset.
    const exact_rst_len = try wire.encode(&wire_buf, cli_ip, srv_ip, .{
        .src_port = peer_port,
        .dst_port = 8080,
        .seq_num = expected_rcv_nxt,
        .ack_num = 0,
        .flags = wire.flag_rst,
        .window = 0,
    }, &.{});
    server.handleSegment(cli_ip, try wire.parse(cli_ip, srv_ip, wire_buf[0..exact_rst_len]), 1220);
    try testing.expectEqual(State.closed, try server.socketState(srv_h.?));
    try testing.expectEqual(@as(?types.Error, error.ConnectionReset), try server.lastError(srv_h.?));
    _ = cli_h;
}
