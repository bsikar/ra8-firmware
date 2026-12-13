// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the `ra8_tls` TLS-over-network glue: cipher/verify
//! introspection, MSS clamp, and end-to-end handshake + record exchange over
//! `ra8_net_pal` frames.

const std = @import("std");
const c = @import("c");

const k_conn_id_a: u16 = 7;
const k_conn_id_b: u16 = 9;
const k_flags_unset: u32 = 0xDEAD;
const k_u16_unset: u16 = 0xFFFF;
const k_np_bio_reasm_cap: usize = 512;

const NpBio = struct {
    scratch: [c.k_ra8_net_pal_frame_max]u8 = @splat(0),
    reasm: [k_np_bio_reasm_cap]u8 = @splat(0),
    reasm_len: u16 = 0,
    reasm_pos: u16 = 0,
    mtu: u16 = 0,
};

var s_np_bio: NpBio = .{};
const s_np_bio_mac = c.ra8_net_pal_mac_t{ .bytes = .{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x42 } };

fn errCode(val: anytype) c.ra8_err_t {
    return @intCast(val);
}

fn npBioSend(
    ctx: ?*anyopaque,
    buf: [*c]const u8,
    len: usize,
    out_sent: [*c]usize,
) callconv(.c) c.ra8_err_t {
    const b: *NpBio = @ptrCast(@alignCast(ctx));
    var off: usize = 0;
    out_sent.* = 0;
    while (off < len) {
        const remain = len - off;
        const chunk: u16 = if (remain > b.mtu) b.mtu else @intCast(remain);
        if (c.ra8_net_pal_send_frame(buf + off, chunk) != errCode(c.k_ra8_ok)) {
            break;
        }
        off += chunk;
    }
    out_sent.* = off;
    return errCode(c.k_ra8_ok);
}

fn npBioRecv(
    ctx: ?*anyopaque,
    buf: [*c]u8,
    len: usize,
    out_received: [*c]usize,
) callconv(.c) c.ra8_err_t {
    const b: *NpBio = @ptrCast(@alignCast(ctx));
    out_received.* = 0;
    if (b.reasm_pos >= b.reasm_len) {
        var cap: u16 = @intCast(c.k_ra8_net_pal_frame_max);
        b.reasm_len = 0;
        b.reasm_pos = 0;
        if (c.ra8_net_pal_recv_frame(&b.scratch, &cap) != errCode(c.k_ra8_ok)) {
            return errCode(c.k_ra8_ok);
        }
        @memcpy(b.reasm[0..cap], b.scratch[0..cap]);
        b.reasm_len = cap;
    }
    const avail: usize = b.reasm_len - b.reasm_pos;
    const n: usize = @min(len, avail);
    @memcpy(buf[0..n], b.reasm[b.reasm_pos .. b.reasm_pos + n]);
    b.reasm_pos += @intCast(n);
    out_received.* = n;
    return errCode(c.k_ra8_ok);
}

fn makeNpCfg() c.ra8_tls_session_cfg_t {
    s_np_bio = .{ .mtu = @intCast(c.k_ra8_tls_mtu_min) };
    var cfg = std.mem.zeroes(c.ra8_tls_session_cfg_t);
    cfg.transport.send = npBioSend;
    cfg.transport.recv = npBioRecv;
    cfg.transport.ctx = &s_np_bio;
    cfg.server_name = "endpoint.test";
    cfg.verify_mode = @intCast(c.k_ra8_tls_verify_optional);
    return cfg;
}

test "mss_clamp: 128-byte MTU yields MSS 88" {
    var mss: u16 = k_u16_unset;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_mss_clamp(@intCast(c.k_ra8_tls_mtu_min), &mss));
    try std.testing.expectEqual(@as(u16, 88), mss);

    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_tls_mss_clamp(@intCast(c.k_ra8_tls_mtu_min), null),
    );

    mss = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_mss_clamp(1500, &mss));
    try std.testing.expectEqual(@as(u16, 1460), mss);
}

// MC/DC: `(mtu <= overhead) || ((mtu - overhead) < mss_min)` in `ra8_tls_mss_clamp`.
test "mss_clamp MC/DC: (mtu<=overhead) || ((mtu-overhead)<mss_min)" {
    var mss: u16 = k_u16_unset;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_mss_clamp(128, &mss));
    try std.testing.expectEqual(@as(u16, 88), mss);

    mss = k_u16_unset;
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_arg), c.ra8_tls_mss_clamp(40, &mss));
    try std.testing.expectEqual(@as(u16, 0), mss);

    mss = k_u16_unset;
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_arg), c.ra8_tls_mss_clamp(100, &mss));
    try std.testing.expectEqual(@as(u16, 0), mss);
}

test "get_cipher_suite/get_verify_result report the fake sentinels" {
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_init());
    var s: c.ra8_tls_session_t = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_init(&s_np_bio_mac));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_open(&s, &cfg));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_handshake(s));

    var id: u16 = k_u16_unset;
    var name: [c.k_ra8_tls_cipher_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_get_cipher_suite(s, &id, &name, name.len));
    try std.testing.expectEqual(@as(u16, 0), id);
    try std.testing.expectEqualStrings("off-target-loopback", std.mem.sliceTo(&name, 0));

    var flags: u32 = k_flags_unset;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_get_verify_result(s, &flags));
    try std.testing.expectEqual(@as(u32, 0), flags);

    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_arg), c.ra8_tls_get_verify_result(s, null));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_close(s));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_deinit());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_deinit());
}

// MC/DC: `(out_id == NULL) || (out_name == NULL) || (name_cap == 0)` in `ra8_tls_get_cipher_suite`.
test "get_cipher_suite MC/DC: (out_id||out_name||cap) NULL/zero guard" {
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_init());
    var s: c.ra8_tls_session_t = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_init(&s_np_bio_mac));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_open(&s, &cfg));

    var id: u16 = k_conn_id_a;
    var name: [c.k_ra8_tls_cipher_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_get_cipher_suite(s, &id, &name, name.len));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_tls_get_cipher_suite(s, null, &name, name.len),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_tls_get_cipher_suite(s, &id, null, name.len),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_arg), c.ra8_tls_get_cipher_suite(s, &id, &name, 0));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_close(s));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_deinit());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_deinit());
}

// MC/DC: `(i < last) && (src[i] != '\0')` bounded name copy truncate vs terminate.
test "get_cipher_suite MC/DC: bounded name copy truncate vs terminate" {
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_init());
    var s: c.ra8_tls_session_t = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_init(&s_np_bio_mac));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_open(&s, &cfg));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_handshake(s));

    var id: u16 = 0;
    var short: [4]u8 = @splat(0x7F);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_get_cipher_suite(s, &id, &short, short.len));
    try std.testing.expectEqualStrings("off", std.mem.sliceTo(&short, 0));

    var full: [c.k_ra8_tls_cipher_name_cap]u8 = @splat(0);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_get_cipher_suite(s, &id, &full, full.len));
    try std.testing.expectEqualStrings("off-target-loopback", std.mem.sliceTo(&full, 0));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_close(s));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_deinit());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_deinit());
}

test "cipher/verify accessors reject uninit + bogus handle" {
    var id: u16 = k_conn_id_b;
    var name: [c.k_ra8_tls_cipher_name_cap]u8 = @splat(0);
    var flags: u32 = k_conn_id_b;

    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.ra8_tls_get_cipher_suite(null, &id, &name, name.len),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_not_initialized), c.ra8_tls_get_verify_result(null, &flags));

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_init());
    var bogus_storage: [16]u8 = @splat(0);
    const bogus: c.ra8_tls_session_t = @ptrCast(&bogus_storage);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_tls_get_cipher_suite(bogus, &id, &name, name.len),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_invalid_arg), c.ra8_tls_get_verify_result(bogus, &flags));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_deinit());
}

test "tls handshake + one record over the ra8_net_pal frame ring" {
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_init());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_init(&s_np_bio_mac));

    var link: c.ra8_net_pal_link_state_t = @intCast(c.k_ra8_net_pal_link_up);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_link_status(&link));
    try std.testing.expectEqual(@as(c.ra8_net_pal_link_state_t, @intCast(c.k_ra8_net_pal_link_down)), link);

    var s: c.ra8_tls_session_t = null;
    const cfg = makeNpCfg();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_open(&s, &cfg));
    try std.testing.expect(s != null);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_handshake(s));

    const record = [5]u8{ 'G', 'E', 'T', ' ', '/' };
    var sent: usize = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_send(s, &record, record.len, &sent));
    try std.testing.expectEqual(record.len, sent);

    var got: [16]u8 = @splat(0);
    var received: usize = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_recv(s, &got, got.len, &received));
    try std.testing.expectEqual(record.len, received);
    try std.testing.expectEqualSlices(u8, &record, got[0..record.len]);

    var id: u16 = k_u16_unset;
    var name: [c.k_ra8_tls_cipher_name_cap]u8 = @splat(0);
    var flags: u32 = k_u16_unset;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_get_cipher_suite(s, &id, &name, name.len));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_get_verify_result(s, &flags));
    try std.testing.expectEqualStrings("off-target-loopback", std.mem.sliceTo(&name, 0));
    try std.testing.expectEqual(@as(u32, 0), flags);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_session_close(s));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_net_pal_deinit());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_tls_global_deinit());
}
