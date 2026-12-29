//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Outbound TCP segment emission helper (`pollTx`) extracted from `tcp.zig`.

const types = @import("types.zig");
const wire = @import("tcp_wire.zig");
const tcb_mod = @import("tcp_tcb.zig");

const PendingRst = tcb_mod.PendingRst;
const Tcb = tcb_mod.Tcb;
const TxMeta = tcb_mod.TxMeta;

/// Emit at most one pending outbound TCP segment into `out_tcp_buf`.
/// Scans stateless RST queue first, then active TCBs for SYN, retransmit,
/// new data/FIN, or pure ACK.
pub fn pollTx(
    pending_rsts: []PendingRst,
    tcbs: []Tcb,
    local_wscale: u4,
    local_ip: types.Ipv4Addr,
    out_tcp_buf: []u8,
    now_ms: u64,
) types.Error!?TxMeta {
    // 1. Stateless RST queue first.
    for (pending_rsts) |*rst| {
        if (!rst.active) continue;
        rst.active = false;
        const len = try wire.encode(out_tcp_buf, local_ip, rst.dst_ip, rst.header, &.{});
        return .{ .dst_ip = rst.dst_ip, .len = len, .is_retransmit = false };
    }

    // 2. Scan active TCBs for SYN, retransmit, new data, FIN, or pure ACK.
    for (tcbs) |*tcb| {
        if (!tcb.in_use or tcb.state == .closed or tcb.state == .listen) continue;

        if (try pollSyn(tcb, local_wscale, local_ip, out_tcp_buf, now_ms)) |meta| return meta;
        if (try pollRetransmit(tcb, local_ip, out_tcp_buf, now_ms)) |meta| return meta;
        if (try pollDataOrFin(tcb, local_ip, out_tcp_buf, now_ms)) |meta| return meta;
        if (try pollPureAck(tcb, local_ip, out_tcp_buf, now_ms)) |meta| return meta;
    }

    return null;
}

fn pollSyn(
    tcb: *Tcb,
    local_wscale: u4,
    local_ip: types.Ipv4Addr,
    out_tcp_buf: []u8,
    now_ms: u64,
) types.Error!?TxMeta {
    if (!tcb.syn_pending) return null;
    tcb.syn_pending = false;
    const is_syn_ack = tcb.state == .syn_received;
    const flags: u8 = if (is_syn_ack) (wire.flag_syn | wire.flag_ack) else wire.flag_syn;
    const hdr: wire.Header = .{
        .src_port = tcb.local_port,
        .dst_port = tcb.remote.port,
        .seq_num = tcb.iss,
        .ack_num = if (is_syn_ack) tcb.rcv_nxt else 0,
        .flags = flags,
        .window = tcb.rcvWndWire(false),
        .mss = types.default_tcp_mss,
        .wscale = if (!is_syn_ack or tcb.wscale_enabled) @as(u8, local_wscale) else null,
        .sack_permitted = !is_syn_ack or tcb.sack_enabled,
        .timestamp = if (!is_syn_ack or tcb.ts_enabled)
            .{ .ts_val = @truncate(now_ms), .ts_ecr = if (is_syn_ack) tcb.ts_recent else 0 }
        else
            null,
    };
    const len = try wire.encode(out_tcp_buf, local_ip, tcb.remote.ip, hdr, &.{});
    return .{
        .dst_ip = tcb.remote.ip,
        .len = len,
        .is_retransmit = tcb.rto_retries > 0,
    };
}

fn pollRetransmit(
    tcb: *Tcb,
    local_ip: types.Ipv4Addr,
    out_tcp_buf: []u8,
    now_ms: u64,
) types.Error!?TxMeta {
    if (!tcb.retransmit_pending) return null;
    const max_tcp_len = types.ethernet_mtu - types.ipv4_header_min_len;
    const mss = tcb.effectiveMss();
    const rtx_seq = tcb.retransmit_seq orelse tcb.snd_una;
    const rel_off: usize = if (wire.seqGe(rtx_seq, tcb.snd_una))
        @min(@as(usize, @intCast(rtx_seq -% tcb.snd_una)), tcb.tx_in_flight)
    else
        0;
    const rem = tcb.tx_in_flight - rel_off;
    const send_len = @min(rem, mss);
    var hdr: wire.Header = .{
        .src_port = tcb.local_port,
        .dst_port = tcb.remote.port,
        .seq_num = tcb.snd_una +% @as(u32, @intCast(rel_off)),
        .ack_num = tcb.rcv_nxt,
        .flags = wire.flag_ack,
        .window = tcb.rcvWndWire(true),
        .timestamp = tcb.txTimestamp(now_ms),
    };
    const hdr_len = hdr.headerLenBytes();
    if (hdr_len + send_len > max_tcp_len) return error.MessageTooLarge;
    if (out_tcp_buf.len < hdr_len + send_len) return error.BufferTooSmall;
    tcb.retransmit_pending = false;
    tcb.retransmit_seq = null;
    tcb.ack_pending = false;
    const actual = tcb.tx_ring.peekAt(rel_off, out_tcp_buf[hdr_len..][0..send_len]);
    if (actual > 0) hdr.flags |= wire.flag_psh;
    if (tcb.fin_sent and !tcb.fin_acked and rel_off + actual == tcb.tx_in_flight) {
        hdr.flags |= wire.flag_fin;
    }
    const len = try wire.encodeInPlace(out_tcp_buf, local_ip, tcb.remote.ip, hdr, actual);
    return .{ .dst_ip = tcb.remote.ip, .len = len, .is_retransmit = true };
}

fn pollDataOrFin(
    tcb: *Tcb,
    local_ip: types.Ipv4Addr,
    out_tcp_buf: []u8,
    now_ms: u64,
) types.Error!?TxMeta {
    if (tcb.state != .established and tcb.state != .fin_wait_1 and
        tcb.state != .close_wait and tcb.state != .last_ack)
    {
        return null;
    }
    const unsent = tcb.tx_ring.len - tcb.tx_in_flight;
    const eff_wnd: usize = tcb.cc.effectiveWindow(tcb.snd_wnd);
    const sacked: usize = if (tcb.sack_enabled) tcb.sack_scoreboard.sackedBytes() else 0;
    const pipe = if (tcb.tx_in_flight > sacked) tcb.tx_in_flight - sacked else 0;
    const usable_wnd = if (eff_wnd > pipe) eff_wnd - pipe else 0;
    const data_to_send = @min(@min(unsent, usable_wnd), tcb.effectiveMss());
    const can_send_fin = tcb.fin_queued and !tcb.fin_sent and (tcb.tx_in_flight + data_to_send == tcb.tx_ring.len);

    if (data_to_send == 0 and !can_send_fin) return null;

    const max_tcp_len = types.ethernet_mtu - types.ipv4_header_min_len;
    const seq = tcb.snd_una +% @as(u32, @intCast(tcb.tx_in_flight));
    var hdr: wire.Header = .{
        .src_port = tcb.local_port,
        .dst_port = tcb.remote.port,
        .seq_num = seq,
        .ack_num = tcb.rcv_nxt,
        .flags = wire.flag_ack,
        .window = tcb.rcvWndWire(true),
        .timestamp = tcb.txTimestamp(now_ms),
    };
    const hdr_len = hdr.headerLenBytes();
    if (hdr_len + data_to_send > max_tcp_len) return error.MessageTooLarge;
    if (out_tcp_buf.len < hdr_len + data_to_send) return error.BufferTooSmall;
    const actual = tcb.tx_ring.peekAt(tcb.tx_in_flight, out_tcp_buf[hdr_len..][0..data_to_send]);
    if (actual > 0) hdr.flags |= wire.flag_psh;
    if (can_send_fin) hdr.flags |= wire.flag_fin;

    tcb.tx_in_flight += actual;
    tcb.snd_nxt = tcb.snd_nxt +% @as(u32, @intCast(actual));
    if (can_send_fin) {
        tcb.fin_sent = true;
        tcb.snd_nxt = tcb.snd_nxt +% 1;
    }
    tcb.ack_pending = false;

    if (!tcb.rto_active) {
        tcb.rto_retries = 0;
        tcb.armRto(now_ms);
    }
    if (!tcb.rtt_timing) {
        tcb.rtt_timing = true;
        tcb.rtt_seq = tcb.snd_nxt;
        tcb.rtt_start_ms = now_ms;
    }

    const len = try wire.encodeInPlace(out_tcp_buf, local_ip, tcb.remote.ip, hdr, actual);
    return .{ .dst_ip = tcb.remote.ip, .len = len, .is_retransmit = false };
}

fn pollPureAck(
    tcb: *Tcb,
    local_ip: types.Ipv4Addr,
    out_tcp_buf: []u8,
    now_ms: u64,
) types.Error!?TxMeta {
    if (!tcb.ack_pending) return null;
    tcb.ack_pending = false;
    const hdr: wire.Header = .{
        .src_port = tcb.local_port,
        .dst_port = tcb.remote.port,
        .seq_num = tcb.snd_nxt,
        .ack_num = tcb.rcv_nxt,
        .flags = wire.flag_ack,
        .window = tcb.rcvWndWire(true),
        .timestamp = tcb.txTimestamp(now_ms),
        .sack_blocks = tcb.buildSackBlocks(),
    };
    const len = try wire.encode(out_tcp_buf, local_ip, tcb.remote.ip, hdr, &.{});
    return .{ .dst_ip = tcb.remote.ip, .len = len, .is_retransmit = false };
}
