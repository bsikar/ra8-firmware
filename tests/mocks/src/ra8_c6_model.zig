// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Modelled ESP32-C6 co-processor behind `fw_c6link`, using native
//! `ra8_c6proto.{schema,codec_rpc}` (zero protobuf-c dependency).

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const c = @import("mocks_src_api");
const c6m = @import("c6_model_api").forC(c);

const schema = ra8_c6proto.schema;
const codec_rpc = ra8_c6proto.codec_rpc;

var s_c6: c6m.ra8_c6_model_t = .{};

fn assertCond(ok: bool, msg: []const u8) void {
    if (!ok) {
        std.debug.print("ra8_c6_model assertion failed: {s}\n", .{msg});
        std.process.exit(1);
    }
}

export fn ra8_c6_model() callconv(.c) *c6m.ra8_c6_model_t {
    return &s_c6;
}

export fn ra8_c6_model_reset() callconv(.c) void {
    s_c6 = .{};
    s_c6.handshake = true;
}

export fn ra8_c6_model_slot() callconv(.c) ?[*]u8 {
    if (s_c6.head > 0 and s_c6.head == s_c6.tail) {
        s_c6.head = 0;
        s_c6.tail = 0;
    } else if (s_c6.head > 0 and s_c6.tail >= c6m.k_c6m_queue) {
        const rem: u8 = s_c6.tail - s_c6.head;
        const bytes: usize = @as(usize, rem) * @as(usize, c.k_ra8_c6link_frame_bytes);
        const dst: [*]u8 = @ptrCast(&s_c6.queue[0]);
        const src: [*]const u8 = @ptrCast(&s_c6.queue[s_c6.head]);
        std.mem.copyForwards(u8, dst[0..bytes], src[0..bytes]);
        s_c6.head = 0;
        s_c6.tail = rem;
    }
    if (s_c6.tail >= c6m.k_c6m_queue) return null;
    const slot: [*]u8 = &s_c6.queue[s_c6.tail];
    s_c6.tail += 1;
    @memset(slot[0..c.k_ra8_c6link_frame_bytes], 0);
    return slot;
}

fn internalEmit(msg: *const schema.RpcMessage) void {
    const slot = ra8_c6_model_slot() orelse return;
    const payload: [*]u8 = slot + c.k_ra8_c6link_header_bytes;
    const packed_len = codec_rpc.encodedRpcSize(msg) catch {
        assertCond(false, "encodedRpcSize");
        unreachable;
    };
    var body_at: u16 = 0;
    assertCond(
        c.priv_c6link_tlv_open(payload, c.k_ra8_c6link_max_payload, @intCast(packed_len), &body_at) == c.k_ra8_ok,
        "priv_c6link_tlv_open",
    );
    const out = (payload + body_at)[0..packed_len];
    const enc = codec_rpc.encodeRpc(msg, out) catch {
        assertCond(false, "encodeRpc");
        unreachable;
    };
    assertCond(enc.len == packed_len, "encodeRpc len");
    c.priv_c6link_frame_seal(slot, c.ESP_SERIAL_IF, 0, @intCast(@as(u32, body_at) + @as(u32, @intCast(packed_len))));
}

fn makeBssid(first: u8) schema.BoundedBytes(6) {
    var octets: [6]u8 = undefined;
    for (0..6) |i| octets[i] = @intCast(first + i);
    return schema.BoundedBytes(6).fromSlice(&octets) catch unreachable;
}

fn makeMacDesc() schema.BoundedBytes(18) {
    var octets: [6]u8 = undefined;
    for (0..6) |i| octets[i] = @intCast(c6m.k_c6m_mac_first - i);
    return schema.BoundedBytes(18).fromSlice(&octets) catch unreachable;
}

fn makeApRecord0() schema.WifiApRecord {
    var rec: schema.WifiApRecord = .{
        .primary = c6m.k_c6m_channel,
        .rssi = -@as(i32, @intCast(c6m.k_c6m_rssi_mag)),
        .authmode = @intCast(c6m.k_c6m_scan_wpa2),
    };
    rec.ssid.copyFrom("benc") catch unreachable;
    var mac: [6]u8 = undefined;
    for (0..6) |i| mac[i] = @intCast(c6m.k_c6m_mac_first - i);
    rec.bssid.copyFrom(&mac) catch unreachable;
    return rec;
}

fn makeApRecord1() schema.WifiApRecord {
    var rec: schema.WifiApRecord = .{
        .primary = c6m.k_c6m_channel,
        .rssi = -@as(i32, @intCast(c6m.k_c6m_rssi_mag)),
        .authmode = @intCast(c6m.k_c6m_scan_wpa2),
    };
    rec.ssid.copyFrom("ra8b") catch unreachable;
    rec.bssid = makeBssid(c6m.k_c6m_scan_alt_first);
    return rec;
}

export fn ra8_c6_model_emit_boot() callconv(.c) void {
    const msg = schema.RpcMessage.initEvent(0, .{ .esp_init = .{} });
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_connected() callconv(.c) void {
    var inner: schema.WifiEventStaConnected = .{
        .bssid = makeBssid(c6m.k_c6m_bssid_first),
        .channel = c6m.k_c6m_channel,
    };
    inner.ssid.copyFrom("benc") catch unreachable;
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_connected = .{ .sta_connected = inner } });
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_wifi_event() callconv(.c) void {
    const msg = schema.RpcMessage.initEvent(0, .{ .wifi_event_no_args = .{
        .event_id = @intCast(c6m.k_c6m_wifi_ev),
    } });
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_disconnected() callconv(.c) void {
    var inner: schema.WifiEventStaDisconnected = .{
        .bssid = makeBssid(c6m.k_c6m_bssid_first),
        .reason = c6m.k_c6m_reason,
        .rssi = -@as(i32, @intCast(c6m.k_c6m_rssi_mag)),
    };
    inner.ssid.copyFrom("benc") catch unreachable;
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_disconnected = .{ .sta_disconnected = inner } });
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_scan_done(count: u32) callconv(.c) void {
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_scan_done = .{
        .scan_done = .{ .status = 0, .number = count, .scan_id = 1 },
    } });
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_eth() callconv(.c) void {
    const slot = ra8_c6_model_slot() orelse return;
    for (0..c6m.k_c6m_eth_len) |i| {
        slot[c.k_ra8_c6link_header_bytes + i] = @intCast(c6m.k_c6m_eth_first + i);
    }
    c.priv_c6link_frame_seal(slot, c.ESP_STA_IF, 0, c6m.k_c6m_eth_len);
}

export fn ra8_c6_model_emit_hci(h4_pkt: ?[*]const u8, len: u16) callconv(.c) void {
    const pkt = h4_pkt orelse return;
    if (len == 0 or len > c.k_ra8_c6link_max_payload) return;
    const slot = ra8_c6_model_slot() orelse return;
    @memcpy((slot + c.k_ra8_c6link_header_bytes)[0..len], pkt[0..len]);
    c.priv_c6link_frame_seal(slot, c.ESP_HCI_IF, 0, len);
}

export fn ra8_c6_model_emit_hollow_events() callconv(.c) void {
    const first = schema.RpcMessage.initEvent(0, .{ .sta_connected = .{} });
    internalEmit(&first);
    const second = schema.RpcMessage.initEvent(0, .{ .sta_disconnected = .{} });
    internalEmit(&second);
}

export fn ra8_c6_model_emit_unmodelled_event() callconv(.c) void {
    const msg = schema.RpcMessage.initEvent(0, .{ .heartbeat = .{} });
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_inbound_request() callconv(.c) void {
    const msg = schema.RpcMessage.initCmd(1, .get_coprocessor_fw_version);
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_stray() callconv(.c) void {
    const msg = schema.RpcMessage.initResp(1, .{ .get_coprocessor_fw_version = .{} });
    internalEmit(&msg);
}

fn internalTakeConfig(req: *const schema.RpcMessage) void {
    s_c6.ssid_len = 0;
    s_c6.pass_len = 0;
    const cmd = switch (req.payload) {
        .cmd => |v| switch (v) {
            .wifi_set_config => |sc| sc,
            else => return,
        },
        else => return,
    };
    const cfg = cmd.cfg orelse return;
    const sta = switch (cfg) {
        .sta => |s| s,
        else => return,
    };
    const ssid_n = @min(sta.ssid.len, s_c6.ssid.len - 1);
    @memcpy(s_c6.ssid[0..ssid_n], sta.ssid.slice()[0..ssid_n]);
    s_c6.ssid[ssid_n] = 0;
    s_c6.ssid_len = @intCast(ssid_n);

    const pass_n = @min(sta.password.len, s_c6.pass.len - 1);
    @memcpy(s_c6.pass[0..pass_n], sta.password.slice()[0..pass_n]);
    s_c6.pass[pass_n] = 0;
    s_c6.pass_len = @intCast(pass_n);

    assertCond(sta.threshold != null, "sta->threshold");
    assertCond(sta.pmf_cfg != null, "sta->pmf_cfg");
}

fn internalBtFeature(command: schema.RpcFeatureCommand) i32 {
    return switch (command) {
        .bt_init => blk: {
            if (s_c6.bt_already_inited) {
                s_c6.bt_already_inited = false;
                s_c6.bt_inited = true;
                s_c6.bt_enabled = true;
                break :blk c6m.k_c6m_esp_invalid_state;
            }
            if (s_c6.bt_inited) break :blk c6m.k_c6m_esp_invalid_state;
            s_c6.bt_inited = true;
            s_c6.bt_enabled = false;
            break :blk 0;
        },
        .bt_deinit => blk: {
            s_c6.bt_inited = false;
            s_c6.bt_enabled = false;
            break :blk 0;
        },
        .bt_enable => blk: {
            s_c6.bt_enabled = true;
            break :blk 0;
        },
        .bt_disable => blk: {
            s_c6.bt_enabled = false;
            break :blk 0;
        },
        else => c6m.k_c6m_esp_fail,
    };
}

fn buildResponse(req: *const schema.RpcMessage, resp: i32) ?schema.CtrlResp {
    return switch (req.msg_id) {
        .req_get_coprocessor_fw_version => blk: {
            var fw: schema.CtrlResp = .{ .get_coprocessor_fw_version = .{
                .resp = resp,
                .major1 = c6m.k_c6m_fw_major,
                .minor1 = c6m.k_c6m_fw_minor,
                .patch1 = c6m.k_c6m_fw_patch,
                .chip_id = c6m.k_c6m_chip_id,
            } };
            fw.get_coprocessor_fw_version.idf_target.copyFrom("esp32c6") catch unreachable;
            break :blk fw;
        },
        .req_get_mac_address => .{ .get_mac_address = .{ .resp = resp, .mac = makeMacDesc() } },
        .req_wifi_sta_get_ap_info => .{ .wifi_sta_get_ap_info = .{ .resp = resp, .ap_record = makeApRecord0() } },
        .req_wifi_init => .{ .wifi_init = .{ .resp = resp } },
        .req_set_wifi_mode => .{ .set_wifi_mode = .{ .resp = resp } },
        .req_wifi_set_config => .{ .wifi_set_config = .{ .resp = resp } },
        .req_wifi_start => .{ .wifi_start = .{ .resp = resp } },
        .req_wifi_stop => .{ .wifi_stop = .{ .resp = resp } },
        .req_wifi_deinit => .{ .wifi_deinit = .{ .resp = resp } },
        .req_wifi_connect => .{ .wifi_connect = .{ .resp = resp } },
        .req_wifi_disconnect => .{ .wifi_disconnect = .{ .resp = resp } },
        .req_wifi_scan_start => .{ .wifi_scan_start = .{ .resp = resp } },
        .req_wifi_scan_get_ap_num => .{ .wifi_scan_get_ap_num = .{
            .resp = resp,
            .number = if (s_c6.scan_empty) 0 else @intCast(c6m.k_c6m_scan_count),
        } },
        .req_wifi_scan_get_ap_records => blk: {
            const asked: i32 = switch (req.payload) {
                .cmd => |v| switch (v) {
                    .wifi_scan_get_ap_records => |sc| sc.number,
                    else => 0,
                },
                else => 0,
            };
            const avail: usize = if (s_c6.scan_empty) 0 else c6m.k_c6m_scan_count;
            const give: usize = if (asked > 0 and @as(usize, @intCast(asked)) < avail) @intCast(asked) else avail;
            var body: schema.CtrlResp = .{ .wifi_scan_get_ap_records = .{
                .resp = resp,
                .number = @intCast(give),
            } };
            if (give > 0) _ = body.wifi_scan_get_ap_records.ap_records.append(makeApRecord0());
            if (give > 1) _ = body.wifi_scan_get_ap_records.ap_records.append(makeApRecord1());
            break :blk body;
        },
        .req_feature_control => blk: {
            var verdict: i32 = resp;
            var feat: schema.RpcFeature = .none;
            var cmd: schema.RpcFeatureCommand = .none;
            var opt: schema.RpcFeatureOption = .none;
            switch (req.payload) {
                .cmd => |v| switch (v) {
                    .feature_control => |fc| {
                        feat = fc.feature;
                        cmd = fc.command;
                        opt = fc.option;
                        if (verdict == 0) {
                            verdict = if (fc.feature == .bluetooth)
                                internalBtFeature(fc.command)
                            else
                                c6m.k_c6m_esp_fail;
                        }
                    },
                    else => verdict = c6m.k_c6m_esp_fail,
                },
                else => verdict = c6m.k_c6m_esp_fail,
            }
            break :blk .{ .feature_control = .{
                .resp = verdict,
                .feature = feat,
                .command = cmd,
                .option = opt,
            } };
        },
        else => null,
    };
}

fn internalAnswer(req: *const schema.RpcMessage) void {
    const req_id: u32 = @backingInt(req.msg_id);
    if (s_c6.seen_n < c6m.k_c6m_seen) {
        s_c6.seen[s_c6.seen_n] = req_id;
        s_c6.seen_n += 1;
    }
    if (s_c6.mute or !s_c6.caps_seen) return;

    const resp: i32 = if (s_c6.fail_req == req_id) c6m.k_c6m_esp_fail else 0;
    if (req.msg_id == .req_wifi_set_config) internalTakeConfig(req);

    const payload = buildResponse(req, resp) orelse return;
    const uid = if (s_c6.wrong_uid) req.uid +% 1 else req.uid;
    var out = schema.RpcMessage.initResp(uid, payload);
    if (s_c6.wrong_id) out.msg_id = .resp_wifi_stop;
    internalEmit(&out);

    if (req.msg_id == .req_wifi_scan_start and resp == 0 and !s_c6.wrong_id and !s_c6.wrong_uid and !s_c6.silent_scan) {
        ra8_c6_model_emit_scan_done(if (s_c6.scan_empty) 0 else c6m.k_c6m_scan_count);
    }
}

const PayloadHeader = struct {
    if_type: u8,
    len: u16,
    offset: u16,
    checksum: u16,
    hci_pkt_type: u8,

    fn decode(tx: [*]const u8) PayloadHeader {
        return .{
            .if_type = tx[0] & 0x0F,
            .len = std.mem.readInt(u16, tx[2..4], .little),
            .offset = std.mem.readInt(u16, tx[4..6], .little),
            .checksum = std.mem.readInt(u16, tx[6..8], .little),
            .hci_pkt_type = tx[11],
        };
    }
};

fn internalVerifyFraming(tx: [*]const u8, hdr: PayloadHeader) void {
    var copy: [c.k_ra8_c6link_frame_bytes]u8 = undefined;
    @memcpy(&copy, tx[0..copy.len]);
    copy[6] = 0;
    copy[7] = 0;
    const total_len: u16 = @intCast(hdr.offset + hdr.len);
    assertCond(hdr.checksum == c.compute_checksum(&copy, total_len), "checksum");
    assertCond(c.k_ra8_c6link_header_bytes == hdr.offset, "header_bytes == offset");
}

fn internalObserve(tx: [*]const u8) void {
    const hdr = PayloadHeader.decode(tx);
    if (hdr.len == 0) return;
    internalVerifyFraming(tx, hdr);

    if (hdr.if_type == c.ESP_STA_IF) {
        s_c6.eth_tx_len = hdr.len;
        const take: usize = @min(hdr.len, c6m.k_c6m_eth_len);
        @memcpy(s_c6.eth_tx[0..take], (tx + hdr.offset)[0..take]);
        return;
    }
    if (hdr.if_type == c.ESP_HCI_IF) {
        s_c6.hci_tx_len = hdr.len;
        s_c6.hci_tx_pkt_type = hdr.hci_pkt_type;
        const take: usize = @min(hdr.len, c6m.k_c6m_hci_cap);
        @memcpy(s_c6.hci_tx[0..take], (tx + hdr.offset)[0..take]);
        return;
    }
    if (hdr.if_type == c.ESP_PRIV_IF) {
        s_c6.caps_seen = true;
        const take: usize = @min(hdr.len, c6m.k_c6m_caps_bytes);
        @memcpy(s_c6.caps[0..take], (tx + hdr.offset)[0..take]);
        s_c6.caps_len = @intCast(take);
        if (!s_c6.silent_boot) ra8_c6_model_emit_boot();
        return;
    }
    if (hdr.if_type != c.ESP_SERIAL_IF) return;

    var proto_len: u16 = 0;
    const proto = c.priv_c6link_tlv_body(tx + hdr.offset, hdr.len, &proto_len);
    assertCond(proto != null, "priv_c6link_tlv_body");
    const req = codec_rpc.decodeRpc(proto[0..proto_len]) catch {
        assertCond(false, "decodeRpc");
        unreachable;
    };
    assertCond(req.msg_type == .req, "msg_type == .req");
    internalAnswer(&req);
}

fn internalTransfer(ctx: ?*anyopaque, tx: [*c]const u8, rx: [*c]u8, len: u16) callconv(.c) c.ra8_err_t {
    _ = ctx;
    assertCond(len == c.k_ra8_c6link_frame_bytes, "frame_bytes == len");
    if (s_c6.fail_transfer) return c.k_ra8_err_spi_error;
    s_c6.transfers += 1;
    if (s_c6.head < s_c6.tail) {
        @memcpy(rx[0..len], s_c6.queue[s_c6.head][0..len]);
        s_c6.head += 1;
        if (s_c6.head == s_c6.tail) {
            s_c6.head = 0;
            s_c6.tail = 0;
        }
    } else {
        c.priv_c6link_frame_filler(rx);
    }
    internalObserve(tx);
    return c.k_ra8_ok;
}

fn internalHandshake(ctx: ?*anyopaque) callconv(.c) bool {
    _ = ctx;
    if (s_c6.hs_quiet_polls != 0) {
        s_c6.hs_quiet_polls -= 1;
        return false;
    }
    return s_c6.handshake;
}

fn internalDelay(ctx: ?*anyopaque, ms: u16) callconv(.c) void {
    _ = ctx;
    s_c6.delays += 1;
    s_c6.last_delay_ms = ms;
}

export fn ra8_c6_model_bind(out: ?*c.fw_c6link_transport_t) callconv(.c) void {
    const t = out orelse return;
    t.transfer = &internalTransfer;
    t.handshake_active = &internalHandshake;
    t.delay_ms = &internalDelay;
    t.ctx = &s_c6;
}
