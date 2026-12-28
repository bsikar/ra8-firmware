// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the `fw_tls` TLS-over-network glue: cipher/verify
//! introspection, MSS clamp, and end-to-end handshake + record exchange over
//! `ra8_net_pal` frames.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_tls = @import("fw_tls");
const ra8_net_pal = @import("ra8_net_pal");
const fw_err = fw_core.err;

const conn_id_a: u16 = 7;
const conn_id_b: u16 = 9;
const flags_unset: u32 = 0xDEAD;
const u16_unset: u16 = 0xFFFF;
const np_bio_reasm_cap: usize = 512;

const NpBio = struct {
    scratch: [@as(u16, 1518)]u8 = @splat(0),
    reasm: [np_bio_reasm_cap]u8 = @splat(0),
    reasm_len: u16 = 0,
    reasm_pos: u16 = 0,
    mtu: u16 = 0,
};

var np_bio: NpBio = .{};
const np_bio_mac = ra8_net_pal.Mac{ .bytes = .{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x42 } };

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn npBioSend(
    ctx: ?*anyopaque,
    buf: ?[*]const u8,
    len: usize,
    out_sent: ?*usize,
) callconv(.c) fw_err.Err {
    const b: *NpBio = @ptrCast(@alignCast(ctx));
    var off: usize = 0;
    out_sent.?.* = 0;
    while (off < len) {
        const remain = len - off;
        const chunk: u16 = if (remain > b.mtu) b.mtu else @intCast(remain);
        if (ra8_net_pal.sendFrame(buf.? + off, chunk) != errCode(fw_err.ok)) {
            break;
        }
        off += chunk;
    }
    out_sent.?.* = off;
    return errCode(fw_err.ok);
}

fn npBioRecv(
    ctx: ?*anyopaque,
    buf: ?[*]u8,
    len: usize,
    out_received: ?*usize,
) callconv(.c) fw_err.Err {
    const b: *NpBio = @ptrCast(@alignCast(ctx));
    out_received.?.* = 0;
    if (b.reasm_pos >= b.reasm_len) {
        var cap: u16 = @intCast(@as(u16, 1518));
        b.reasm_len = 0;
        b.reasm_pos = 0;
        if (ra8_net_pal.recvFrame(&b.scratch, &cap) != errCode(fw_err.ok)) {
            return errCode(fw_err.ok);
        }
        @memcpy(b.reasm[0..cap], b.scratch[0..cap]);
        b.reasm_len = cap;
    }
    const avail: usize = b.reasm_len - b.reasm_pos;
    const n: usize = @min(len, avail);
    @memcpy(buf.?[0..n], b.reasm[b.reasm_pos .. b.reasm_pos + n]);
    b.reasm_pos += @intCast(n);
    out_received.?.* = n;
    return errCode(fw_err.ok);
}

fn makeNpCfg() fw_tls.tls.cfg.Session {
    np_bio = .{ .mtu = @intCast(fw_tls.tls.vocab.Net.mtu_min) };
    var cfg: fw_tls.tls.cfg.Session = .{};
    cfg.transport.send = npBioSend;
    cfg.transport.recv = npBioRecv;
    cfg.transport.ctx = &np_bio;
    cfg.server_name = "endpoint.test";
    cfg.verify_mode = @intCast(fw_tls.tls.vocab.VerifyMode.optional);
    return cfg;
}

test "mss_clamp: 128-byte MTU yields MSS 88" {
    var mss: u16 = u16_unset;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_mss_clamp(@intCast(fw_tls.tls.vocab.Net.mtu_min), &mss));
    try std.testing.expectEqual(@as(u16, 88), mss);

    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_tls.abi.fw_tls_mss_clamp(@intCast(fw_tls.tls.vocab.Net.mtu_min), null),
    );

    mss = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_mss_clamp(1500, &mss));
    try std.testing.expectEqual(@as(u16, 1460), mss);
}

// MC/DC: `(mtu <= overhead) || ((mtu - overhead) < mss_min)` in `fw_tls_mss_clamp`.
test "mss_clamp MC/DC: (mtu<=overhead) || ((mtu-overhead)<mss_min)" {
    var mss: u16 = u16_unset;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_mss_clamp(128, &mss));
    try std.testing.expectEqual(@as(u16, 88), mss);

    mss = u16_unset;
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_mss_clamp(40, &mss));
    try std.testing.expectEqual(@as(u16, 0), mss);

    mss = u16_unset;
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_mss_clamp(100, &mss));
    try std.testing.expectEqual(@as(u16, 0), mss);
}

test "get_cipher_suite/get_verify_result report the fake sentinels" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.init(&np_bio_mac));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_handshake(s));

    var id: u16 = u16_unset;
    var name: [fw_tls.tls.vocab.Limits.cipher_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_get_cipher_suite(s, &id, &name, name.len));
    try std.testing.expectEqual(@as(u16, 0), id);
    try std.testing.expectEqualStrings("off-target-loopback", std.mem.sliceTo(&name, 0));

    var flags: u32 = flags_unset;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_get_verify_result(s, &flags));
    try std.testing.expectEqual(@as(u32, 0), flags);

    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_get_verify_result(s, null));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.deinit());
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

// MC/DC: `(out_id == NULL) || (out_name == NULL) || (name_cap == 0)` in `fw_tls_get_cipher_suite`.
test "get_cipher_suite MC/DC: (out_id||out_name||cap) NULL/zero guard" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.init(&np_bio_mac));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));

    var id: u16 = conn_id_a;
    var name: [fw_tls.tls.vocab.Limits.cipher_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_get_cipher_suite(s, &id, &name, name.len));
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_tls.abi.fw_tls_get_cipher_suite(s, null, &name, name.len),
    );
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_tls.abi.fw_tls_get_cipher_suite(s, &id, null, name.len),
    );
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_get_cipher_suite(s, &id, &name, 0));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.deinit());
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

// MC/DC: `(i < last) && (src[i] != '\0')` bounded name copy truncate vs terminate.
test "get_cipher_suite MC/DC: bounded name copy truncate vs terminate" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.init(&np_bio_mac));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_handshake(s));

    var id: u16 = 0;
    var short: [4]u8 = @splat(0x7F);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_get_cipher_suite(s, &id, &short, short.len));
    try std.testing.expectEqualStrings("off", std.mem.sliceTo(&short, 0));

    var full: [fw_tls.tls.vocab.Limits.cipher_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_get_cipher_suite(s, &id, &full, full.len));
    try std.testing.expectEqualStrings("off-target-loopback", std.mem.sliceTo(&full, 0));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.deinit());
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

test "cipher/verify accessors reject uninit + bogus handle" {
    var id: u16 = conn_id_b;
    var name: [fw_tls.tls.vocab.Limits.cipher_name_cap]u8 = @splat(0);
    var flags: u32 = conn_id_b;

    try std.testing.expectEqual(
        errCode(fw_err.not_initialized),
        fw_tls.abi.fw_tls_get_cipher_suite(null, &id, &name, name.len),
    );
    try std.testing.expectEqual(errCode(fw_err.not_initialized), fw_tls.abi.fw_tls_get_verify_result(null, &flags));

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    var bogus_storage: [16]u8 align(@alignOf(fw_tls.abi.Session)) = @splat(0);
    const bogus: ?*fw_tls.abi.Session = @ptrCast(@alignCast(&bogus_storage));
    try std.testing.expectEqual(
        errCode(fw_err.invalid_arg),
        fw_tls.abi.fw_tls_get_cipher_suite(bogus, &id, &name, name.len),
    );
    try std.testing.expectEqual(errCode(fw_err.invalid_arg), fw_tls.abi.fw_tls_get_verify_result(bogus, &flags));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}

test "tls handshake + one record over the ra8_net_pal frame ring" {
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_init());
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.init(&np_bio_mac));

    var link: u8 = @intCast(ra8_net_pal.link_up);
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.abi.ra8_net_pal_link_status(&link));
    try std.testing.expectEqual(@as(u8, @intCast(ra8_net_pal.link_down)), link);

    var s: ?*fw_tls.abi.Session = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_open(&s, &cfg));
    try std.testing.expect(s != null);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_handshake(s));

    const record = [5]u8{ 'G', 'E', 'T', ' ', '/' };
    var sent: usize = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_send(s, &record, record.len, &sent));
    try std.testing.expectEqual(record.len, sent);

    var got: [16]u8 = @splat(0);
    var received: usize = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_recv(s, &got, got.len, &received));
    try std.testing.expectEqual(record.len, received);
    try std.testing.expectEqualSlices(u8, &record, got[0..record.len]);

    var id: u16 = u16_unset;
    var name: [fw_tls.tls.vocab.Limits.cipher_name_cap]u8 = @splat(0);
    var flags: u32 = u16_unset;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_get_cipher_suite(s, &id, &name, name.len));
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_get_verify_result(s, &flags));
    try std.testing.expectEqualStrings("off-target-loopback", std.mem.sliceTo(&name, 0));
    try std.testing.expectEqual(@as(u32, 0), flags);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_session_close(s));
    try std.testing.expectEqual(errCode(fw_err.ok), ra8_net_pal.deinit());
    try std.testing.expectEqual(errCode(fw_err.ok), fw_tls.abi.fw_tls_global_deinit());
}
