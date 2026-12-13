//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for RFC 9293 TCP wire codec, sequence wraparound math,
//! 3-way handshake, multi-MSS sliding window streaming, RTO retransmission,
//! 3-dup-ACK fast retransmit, FIN/TIME_WAIT teardown, and RST handling.

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_zig_tcpip");

const client_ip = net.Ipv4Addr.init(10, 10, 0, 2);
const server_ip = net.Ipv4Addr.init(10, 10, 0, 1);

fn pumpPair(
    a: *net.tcp.TcpManager,
    a_ip: net.Ipv4Addr,
    b: *net.tcp.TcpManager,
    b_ip: net.Ipv4Addr,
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
        const seg = try net.tcp_wire.parse(a_ip, tx.dst_ip, buf[0..tx.len]);
        b.handleSegment(a_ip, seg, now_ms);
        moved += 1;
    }
    while (try b.pollTx(b_ip, &buf, now_ms)) |tx| {
        const seg = try net.tcp_wire.parse(b_ip, tx.dst_ip, buf[0..tx.len]);
        a.handleSegment(b_ip, seg, now_ms);
        moved += 1;
    }
    return moved;
}

test "TCP wrapping sequence arithmetic across 0xFFFFFFFF boundary" {
    const hi: u32 = 0xffff_fffe;
    const lo: u32 = 0x0000_0005;
    try testing.expect(net.tcp_wire.seqLt(hi, lo));
    try testing.expect(net.tcp_wire.seqGt(lo, hi));
    try testing.expectEqual(@as(i32, 7), net.tcp_wire.seqDiff(lo, hi));
    try testing.expect(net.tcp_wire.seqInHalfOpen(0, hi, lo));
    try testing.expect(!net.tcp_wire.seqInHalfOpen(lo, hi, lo));
}

test "TCP wire encode/parse with MSS option and bad checksum rejection" {
    var buf: [64]u8 = undefined;
    const len = try net.tcp_wire.encode(&buf, client_ip, server_ip, .{
        .src_port = 50000,
        .dst_port = 443,
        .seq_num = 0x1234_5678,
        .ack_num = 0,
        .flags = net.tcp_wire.flag_syn,
        .window = 4096,
        .mss = 1460,
    }, &.{});
    try testing.expectEqual(@as(usize, 24), len);

    const seg = try net.tcp_wire.parse(client_ip, server_ip, buf[0..len]);
    try testing.expectEqual(@as(u16, 50000), seg.header.src_port);
    try testing.expectEqual(@as(u16, 443), seg.header.dst_port);
    try testing.expectEqual(@as(?u16, 1460), seg.header.mss);
    try testing.expect(seg.header.hasFlag(net.tcp_wire.flag_syn));

    buf[23] ^= 0x01;
    try testing.expectError(error.BadChecksum, net.tcp_wire.parse(client_ip, server_ip, buf[0..len]));
}

test "TCP 3-way handshake, multi-MSS transfer (12 KiB), and graceful FIN + TIME_WAIT" {
    var client = net.tcp.TcpManager.init(0xffff_fc00); // Forces sequence wraparound mid-stream!
    var server = net.tcp.TcpManager.init(0x2000_0000);

    const listen_h = try server.listen(7000);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 7000 }, 100);
    try testing.expectEqual(net.tcp.State.syn_sent, try client.socketState(cli_h));

    var no_drop = false;
    var now: u64 = 100;
    var srv_h: ?net.tcp.SocketHandle = null;
    for (0..8) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 10;
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }

    try testing.expect(srv_h != null);
    try testing.expectEqual(net.tcp.State.established, try client.socketState(cli_h));
    try testing.expectEqual(net.tcp.State.established, try server.socketState(srv_h.?));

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
    try testing.expectEqual(net.tcp.State.close_wait, try server.socketState(srv_h.?));
    try testing.expectEqual(net.tcp.State.fin_wait_2, try client.socketState(cli_h));

    try server.close(srv_h.?);
    for (0..6) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &no_drop);
        now += 10;
    }
    try testing.expectEqual(net.tcp.State.closed, try server.socketState(srv_h.?));
    try testing.expectEqual(net.tcp.State.time_wait, try client.socketState(cli_h));

    // Advance past TIME_WAIT (2000ms) -> closed.
    now += net.tcp.TcpManager.time_wait_ms + 50;
    client.tick(now);
    try testing.expectEqual(net.tcp.State.closed, try client.socketState(cli_h));
}

test "TCP RTO timer retransmits dropped data segment and completes delivery" {
    var client = net.tcp.TcpManager.init(0x3000_0000);
    var server = net.tcp.TcpManager.init(0x4000_0000);

    const listen_h = try server.listen(8080);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 8080 }, 0);

    var drop_once = false;
    var now: u64 = 0;
    var srv_h: ?net.tcp.SocketHandle = null;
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
    now += net.tcp.TcpManager.initial_rto_ms + 50;
    for (0..4) |_| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, now, &drop_once);
        now += 10;
    }

    try testing.expect(client.retransmit_count >= 1);
    const got = try server.recv(srv_h.?, &rx);
    try testing.expectEqualStrings(msg, rx[0..got]);
}

test "TCP RST on closed port refuses connection and abort resets peer" {
    var client = net.tcp.TcpManager.init(0x5000_0000);
    var server = net.tcp.TcpManager.init(0x6000_0000);

    // Connect to closed port -> server replies RST|ACK -> client sees ConnectionRefused.
    const refused_h = try client.connect(.{ .ip = server_ip, .port = 9999 }, 0);
    var no_drop = false;
    for (0..4) |step| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, step * 10, &no_drop);
    }
    try testing.expectEqual(net.tcp.State.closed, try client.socketState(refused_h));
    try testing.expectEqual(@as(?net.Error, error.ConnectionRefused), try client.lastError(refused_h));
    try client.release(refused_h);

    // Establish connection, then client aborts -> server receives RST -> ConnectionReset.
    const listen_h = try server.listen(9000);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 9000 }, 100);
    var srv_h: ?net.tcp.SocketHandle = null;
    for (0..6) |step| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, 100 + step * 10, &no_drop);
        if (srv_h == null) srv_h = try server.accept(listen_h);
    }
    try testing.expect(srv_h != null);
    try client.abort(cli_h);
    _ = try pumpPair(&client, client_ip, &server, server_ip, 200, &no_drop);
    try testing.expectEqual(net.tcp.State.closed, try server.socketState(srv_h.?));
    try testing.expectEqual(@as(?net.Error, error.ConnectionReset), try server.lastError(srv_h.?));
}

test "TCP 3-duplicate-ACK fast retransmit fires before RTO deadline" {
    var client = net.tcp.TcpManager.init(0x7100_0000);
    var server = net.tcp.TcpManager.init(0x7200_0000);

    const listen_h = try server.listen(7100);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 7100 }, 0);
    var no_drop = false;
    var srv_h: ?net.tcp.SocketHandle = null;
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
        const seg = try net.tcp_wire.parse(client_ip, tx.dst_ip, buf[0..tx.len]);
        server.handleSegment(client_ip, seg, now);
        // Deliver duplicate ACK immediately back to client (well before 300ms RTO!).
        while (try server.pollTx(server_ip, &buf, now)) |ack_tx| {
            const ack_seg = try net.tcp_wire.parse(server_ip, ack_tx.dst_ip, buf[0..ack_tx.len]);
            client.handleSegment(server_ip, ack_seg, now);
        }
        now += 5;
    }

    // Fast retransmit must have fired before RTO (elapsed only 20ms < 300ms).
    try testing.expect(client.retransmit_count >= 1);
    const fast_rtx = (try client.pollTx(client_ip, &buf, now)).?;
    try testing.expect(fast_rtx.is_retransmit);
    const rtx_seg = try net.tcp_wire.parse(client_ip, fast_rtx.dst_ip, buf[0..fast_rtx.len]);
    server.handleSegment(client_ip, rtx_seg, now);

    // Server should immediately have at least "AAAA" + OOO-buffered "BBBB" in order.
    var rx: [32]u8 = undefined;
    const n = try server.recv(srv_h.?, &rx);
    try testing.expect(n >= 8);
    try testing.expectEqualStrings("AAAABBBB", rx[0..8]);
}

test "TCP simultaneous close transitions through CLOSING -> TIME_WAIT -> CLOSED" {
    var client = net.tcp.TcpManager.init(0x8100_0000);
    var server = net.tcp.TcpManager.init(0x8200_0000);

    const listen_h = try server.listen(8100);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 8100 }, 0);
    var no_drop = false;
    var srv_h: ?net.tcp.SocketHandle = null;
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

    server.handleSegment(client_ip, try net.tcp_wire.parse(client_ip, server_ip, c_fin[0..c_tx.len]), 105);
    client.handleSegment(server_ip, try net.tcp_wire.parse(server_ip, client_ip, s_fin[0..s_tx.len]), 105);

    try testing.expectEqual(net.tcp.State.closing, try client.socketState(cli_h));
    try testing.expectEqual(net.tcp.State.closing, try server.socketState(srv_h.?));

    for (0..4) |i| {
        _ = try pumpPair(&client, client_ip, &server, server_ip, 110 + i * 10, &no_drop);
    }
    try testing.expectEqual(net.tcp.State.time_wait, try client.socketState(cli_h));
    try testing.expectEqual(net.tcp.State.time_wait, try server.socketState(srv_h.?));

    client.tick(110 + net.tcp.TcpManager.time_wait_ms + 100);
    server.tick(110 + net.tcp.TcpManager.time_wait_ms + 100);
    try testing.expectEqual(net.tcp.State.closed, try client.socketState(cli_h));
    try testing.expectEqual(net.tcp.State.closed, try server.socketState(srv_h.?));
}

test "TCP zero-window backpressure pauses sender and resumes after recv()" {
    var client = net.tcp.TcpManager.init(0x9100_0000);
    var server = net.tcp.TcpManager.init(0x9200_0000);

    const listen_h = try server.listen(8200);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 8200 }, 0);
    var no_drop = false;
    var srv_h: ?net.tcp.SocketHandle = null;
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
    var client = net.tcp.TcpManager.init(0xa100_0000);
    const cli_h = try client.connect(.{ .ip = server_ip, .port = 12345 }, 0);

    var buf: [128]u8 = undefined;
    var now: u64 = 0;
    while (now < 100_000) : (now += 100) {
        client.tick(now);
        while (try client.pollTx(client_ip, &buf, now) != null) {}
        if ((try client.socketState(cli_h)) == .closed) break;
    }

    try testing.expectEqual(net.tcp.State.closed, try client.socketState(cli_h));
    try testing.expectEqual(@as(?net.Error, error.Timeout), try client.lastError(cli_h));
    try testing.expectEqual(@as(u32, net.tcp.TcpManager.max_rto_retries), client.retransmit_count);
}
