// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Modelled ESP32-C6 co-processor behind `fw_c6link`, using native
//! `fw_c6link.proto.{schema,codec_rpc,spi_frame}` (zero C-ABI exports/externs).
//!
//! W5C boundary: the three `fw_c6link.Transport` callbacks (`internalTransfer`,
//! `internalHandshake`, `internalDelay`) keep `callconv(.c)` until
//! `libs/net/fw_c6link/src/internal/c6link_types.zig` drops `callconv(.c)` on
//! `Transport` function pointers.

const std = @import("std");
const err = @import("fw_core").err;
const fw_c6link = @import("fw_c6link");

const schema = fw_c6link.proto.schema;
const codec_rpc = fw_c6link.proto.codec_rpc;
const spi_frame = fw_c6link.proto.spi_frame;
const wire = fw_c6link.lib.wire;

pub const c6m_queue: u32 = 10;
pub const c6m_seen: u32 = 16;
pub const c6m_fw_major: u32 = 2;
pub const c6m_fw_minor: u32 = 12;
pub const c6m_fw_patch: u32 = 11;
pub const c6m_chip_id: u32 = 0x0D;
pub const c6m_channel: u32 = 6;
pub const c6m_reason: u32 = 15;
pub const c6m_rssi_mag: u32 = 55;
pub const c6m_eth_len: u32 = 64;
pub const c6m_wifi_ev: u32 = 2;
pub const c6m_bssid_first: u32 = 2;
pub const c6m_mac_first: u32 = 9;
pub const c6m_eth_first: u32 = 0x80;
pub const c6m_caps_bytes: u32 = 17;
pub const c6m_scan_count: u32 = 2;
pub const c6m_scan_alt_ch: u32 = 11;
pub const c6m_scan_alt_rssi: u32 = 62;
pub const c6m_scan_wpa2: u32 = 3;
pub const c6m_scan_alt_first: u32 = 3;
pub const c6m_hci_cap: u32 = 264;

pub const c6m_esp_fail: i32 = -1;
pub const c6m_esp_invalid_state: i32 = 0x103;

const frame_bytes: u16 = fw_c6link.types.ra8_c6link_frame_bytes;
const header_bytes: u16 = fw_c6link.types.ra8_c6link_header_bytes;
const max_payload: u16 = fw_c6link.types.ra8_c6link_max_payload;
const ssid_max: usize = 32;
const pass_max: usize = 64;

const esp_sta_if: u8 = 1;
const esp_serial_if: u8 = 3;
const esp_hci_if: u8 = 4;
const esp_priv_if: u8 = 5;

pub const Ra8C6Model = extern struct {
    handshake: bool = false,
    fail_transfer: bool = false,
    fail_req: u32 = 0,
    wrong_uid: bool = false,
    wrong_id: bool = false,
    mute: bool = false,
    silent_boot: bool = false,
    silent_scan: bool = false,
    scan_empty: bool = false,
    hs_quiet_polls: u16 = 0,
    transfers: u16 = 0,
    delays: u32 = 0,
    last_delay_ms: u16 = 0,
    seen: [c6m_seen]u32 = @splat(0),
    seen_n: u8 = 0,
    bt_already_inited: bool = false,
    bt_inited: bool = false,
    bt_enabled: bool = false,
    ssid: [ssid_max + 1]u8 = @splat(0),
    ssid_len: u8 = 0,
    pass: [pass_max + 1]u8 = @splat(0),
    pass_len: u8 = 0,
    caps_seen: bool = false,
    caps: [c6m_caps_bytes]u8 = @splat(0),
    caps_len: u8 = 0,
    eth_tx_len: u16 = 0,
    eth_tx: [c6m_eth_len]u8 = @splat(0),
    hci_tx_len: u16 = 0,
    hci_tx_pkt_type: u8 = 0,
    hci_tx: [c6m_hci_cap]u8 = @splat(0),
    queue: [c6m_queue][frame_bytes]u8 = @splat(@splat(0)),
    head: u8 = 0,
    tail: u8 = 0,
};

var s_c6: Ra8C6Model = .{};

fn assertCond(ok: bool, msg: []const u8) void {
    if (!ok) {
        std.debug.print("ra8_c6_model assertion failed: {s}\n", .{msg});
        std.process.exit(1);
    }
}

pub fn model() *Ra8C6Model {
    return &s_c6;
}

pub fn reset() void {
    s_c6 = .{};
    s_c6.handshake = true;
}

pub fn slot() ?[*]u8 {
    if (s_c6.head > 0 and s_c6.head == s_c6.tail) {
        s_c6.head = 0;
        s_c6.tail = 0;
    } else if (s_c6.head > 0 and s_c6.tail >= c6m_queue) {
        const rem: u8 = s_c6.tail - s_c6.head;
        const bytes: usize = @as(usize, rem) * @as(usize, frame_bytes);
        const dst: [*]u8 = @ptrCast(&s_c6.queue[0]);
        const src: [*]const u8 = @ptrCast(&s_c6.queue[s_c6.head]);
        std.mem.copyForwards(u8, dst[0..bytes], src[0..bytes]);
        s_c6.head = 0;
        s_c6.tail = rem;
    }
    if (s_c6.tail >= c6m_queue) return null;
    const out: [*]u8 = &s_c6.queue[s_c6.tail];
    s_c6.tail += 1;
    @memset(out[0..frame_bytes], 0);
    return out;
}

fn internalEmit(msg: *const schema.RpcMessage) void {
    const out_slot = slot() orelse return;
    const payload: [*]u8 = out_slot + header_bytes;
    const packed_len = codec_rpc.encodedRpcSize(msg) catch {
        assertCond(false, "encodedRpcSize");
        unreachable;
    };
    var body_at: u16 = 0;
    assertCond(
        wire.tlvOpen(payload, max_payload, @intCast(packed_len), &body_at) == err.ok,
        "tlvOpen",
    );
    const out = (payload + body_at)[0..packed_len];
    const enc = codec_rpc.encodeRpc(msg, out) catch {
        assertCond(false, "encodeRpc");
        unreachable;
    };
    assertCond(enc.len == packed_len, "encodeRpc len");
    wire.frameSeal(out_slot, esp_serial_if, 0, @intCast(@as(u32, body_at) + @as(u32, @intCast(packed_len))));
}

fn makeBssid(first: u8) schema.BoundedBytes(6) {
    var octets: [6]u8 = undefined;
    for (0..6) |i| octets[i] = @intCast(first + i);
    return schema.BoundedBytes(6).fromSlice(&octets) catch unreachable;
}

fn makeMacDesc() schema.BoundedBytes(18) {
    var octets: [6]u8 = undefined;
    for (0..6) |i| octets[i] = @intCast(c6m_mac_first - i);
    return schema.BoundedBytes(18).fromSlice(&octets) catch unreachable;
}

fn makeApRecord0() schema.WifiApRecord {
    var rec: schema.WifiApRecord = .{
        .primary = c6m_channel,
        .rssi = -@as(i32, @intCast(c6m_rssi_mag)),
        .authmode = @intCast(c6m_scan_wpa2),
    };
    rec.ssid.copyFrom("benc") catch unreachable;
    var mac: [6]u8 = undefined;
    for (0..6) |i| mac[i] = @intCast(c6m_mac_first - i);
    rec.bssid.copyFrom(&mac) catch unreachable;
    return rec;
}

fn makeApRecord1() schema.WifiApRecord {
    var rec: schema.WifiApRecord = .{
        .primary = c6m_scan_alt_ch,
        .rssi = -@as(i32, @intCast(c6m_scan_alt_rssi)),
        .authmode = 0,
    };
    rec.ssid.copyFrom("ra8b") catch unreachable;
    rec.bssid = makeBssid(c6m_scan_alt_first);
    return rec;
}

pub fn emitBoot() void {
    const msg = schema.RpcMessage.initEvent(0, .{ .esp_init = .{} });
    internalEmit(&msg);
}

pub fn emitConnected() void {
    var inner: schema.WifiEventStaConnected = .{
        .bssid = makeBssid(c6m_bssid_first),
        .channel = c6m_channel,
    };
    inner.ssid.copyFrom("benc") catch unreachable;
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_connected = .{ .sta_connected = inner } });
    internalEmit(&msg);
}

pub fn emitWifiEvent() void {
    const msg = schema.RpcMessage.initEvent(0, .{ .wifi_event_no_args = .{
        .event_id = @intCast(c6m_wifi_ev),
    } });
    internalEmit(&msg);
}

pub fn emitDisconnected() void {
    var inner: schema.WifiEventStaDisconnected = .{
        .bssid = makeBssid(c6m_bssid_first),
        .reason = c6m_reason,
        .rssi = -@as(i32, @intCast(c6m_rssi_mag)),
    };
    inner.ssid.copyFrom("benc") catch unreachable;
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_disconnected = .{ .sta_disconnected = inner } });
    internalEmit(&msg);
}

pub fn emitScanDone(count: u32) void {
    const msg = schema.RpcMessage.initEvent(0, .{ .sta_scan_done = .{
        .scan_done = .{ .status = 0, .number = count, .scan_id = 1 },
    } });
    internalEmit(&msg);
}

pub fn emitEth() void {
    const out_slot = slot() orelse return;
    for (0..c6m_eth_len) |i| {
        out_slot[header_bytes + i] = @intCast(c6m_eth_first + i);
    }
    wire.frameSeal(out_slot, esp_sta_if, 0, c6m_eth_len);
}

pub fn emitHci(h4_pkt: ?[*]const u8, len: u16) void {
    const pkt = h4_pkt orelse return;
    if (len == 0 or len > max_payload) return;
    const out_slot = slot() orelse return;
    @memcpy((out_slot + header_bytes)[0..len], pkt[0..len]);
    wire.frameSeal(out_slot, esp_hci_if, 0, len);
}

pub fn emitHollowEvents() void {
    const first = schema.RpcMessage.initEvent(0, .{ .sta_connected = .{} });
    internalEmit(&first);
    const second = schema.RpcMessage.initEvent(0, .{ .sta_disconnected = .{} });
    internalEmit(&second);
}

pub fn emitUnmodelledEvent() void {
    const msg = schema.RpcMessage.initEvent(0, .{ .heartbeat = .{} });
    internalEmit(&msg);
}

pub fn emitInboundRequest() void {
    const msg = schema.RpcMessage.initCmd(1, .get_coprocessor_fw_version);
    internalEmit(&msg);
}

pub fn emitStray() void {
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
                break :blk c6m_esp_invalid_state;
            }
            if (s_c6.bt_inited) break :blk c6m_esp_invalid_state;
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
        else => c6m_esp_fail,
    };
}

fn buildResponse(req: *const schema.RpcMessage, resp: i32) ?schema.CtrlResp {
    return switch (req.msg_id) {
        .req_get_coprocessor_fw_version => blk: {
            var fw: schema.CtrlResp = .{ .get_coprocessor_fw_version = .{
                .resp = resp,
                .major1 = c6m_fw_major,
                .minor1 = c6m_fw_minor,
                .patch1 = c6m_fw_patch,
                .chip_id = c6m_chip_id,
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
            .number = if (s_c6.scan_empty) 0 else @intCast(c6m_scan_count),
        } },
        .req_wifi_scan_get_ap_records => blk: {
            const asked: i32 = switch (req.payload) {
                .cmd => |v| switch (v) {
                    .wifi_scan_get_ap_records => |sc| sc.number,
                    else => 0,
                },
                else => 0,
            };
            const avail: usize = if (s_c6.scan_empty) 0 else c6m_scan_count;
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
                                c6m_esp_fail;
                        }
                    },
                    else => verdict = c6m_esp_fail,
                },
                else => verdict = c6m_esp_fail,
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
    if (s_c6.seen_n < c6m_seen) {
        s_c6.seen[s_c6.seen_n] = req_id;
        s_c6.seen_n += 1;
    }
    if (s_c6.mute or !s_c6.caps_seen) return;

    const resp: i32 = if (s_c6.fail_req == req_id) c6m_esp_fail else 0;
    if (req.msg_id == .req_wifi_set_config) internalTakeConfig(req);

    const payload = buildResponse(req, resp) orelse return;
    const uid = if (s_c6.wrong_uid) req.uid +% 1 else req.uid;
    var out = schema.RpcMessage.initResp(uid, payload);
    if (s_c6.wrong_id) out.msg_id = .resp_wifi_stop;
    internalEmit(&out);

    if (req.msg_id == .req_wifi_scan_start and resp == 0 and !s_c6.wrong_id and !s_c6.wrong_uid and !s_c6.silent_scan) {
        emitScanDone(if (s_c6.scan_empty) 0 else c6m_scan_count);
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
    const total_len: usize = @as(usize, hdr.offset) + @as(usize, hdr.len);
    assertCond(hdr.checksum == spi_frame.checksumAsZeroed(tx[0..frame_bytes], total_len), "checksum");
    assertCond(header_bytes == hdr.offset, "header_bytes == offset");
}

fn internalObserve(tx: [*]const u8) void {
    const hdr = PayloadHeader.decode(tx);
    if (hdr.len == 0) return;
    internalVerifyFraming(tx, hdr);

    if (hdr.if_type == esp_sta_if) {
        s_c6.eth_tx_len = hdr.len;
        const take: usize = @min(hdr.len, c6m_eth_len);
        @memcpy(s_c6.eth_tx[0..take], (tx + hdr.offset)[0..take]);
        return;
    }
    if (hdr.if_type == esp_hci_if) {
        s_c6.hci_tx_len = hdr.len;
        s_c6.hci_tx_pkt_type = hdr.hci_pkt_type;
        const take: usize = @min(hdr.len, c6m_hci_cap);
        @memcpy(s_c6.hci_tx[0..take], (tx + hdr.offset)[0..take]);
        return;
    }
    if (hdr.if_type == esp_priv_if) {
        s_c6.caps_seen = true;
        const take: usize = @min(hdr.len, c6m_caps_bytes);
        @memcpy(s_c6.caps[0..take], (tx + hdr.offset)[0..take]);
        s_c6.caps_len = @intCast(take);
        if (!s_c6.silent_boot) emitBoot();
        return;
    }
    if (hdr.if_type != esp_serial_if) return;

    var proto_len: u16 = 0;
    const proto = wire.tlvBody(tx + hdr.offset, hdr.len, &proto_len);
    assertCond(proto != null, "tlvBody");
    const req = codec_rpc.decodeRpc(proto.?[0..proto_len]) catch {
        assertCond(false, "decodeRpc");
        unreachable;
    };
    assertCond(req.msg_type == .req, "msg_type == .req");
    internalAnswer(&req);
}

fn internalTransfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u16) callconv(.c) err.Err {
    _ = ctx;
    assertCond(len == frame_bytes, "frame_bytes == len");
    if (s_c6.fail_transfer) return err.spi_error;
    s_c6.transfers += 1;
    if (s_c6.head < s_c6.tail) {
        @memcpy(rx.?[0..len], s_c6.queue[s_c6.head][0..len]);
        s_c6.head += 1;
        if (s_c6.head == s_c6.tail) {
            s_c6.head = 0;
            s_c6.tail = 0;
        }
    } else {
        wire.frameFiller(rx);
    }
    internalObserve(tx.?);
    return err.ok;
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

pub fn bind(out: ?*fw_c6link.Transport) void {
    const t = out orelse return;
    t.transfer = &internalTransfer;
    t.handshake_active = &internalHandshake;
    t.delay_ms = &internalDelay;
    t.ctx = &s_c6;
}

pub const ra8_c6_model = model;
pub const ra8_c6_model_reset = reset;
pub const ra8_c6_model_bind = bind;
pub const ra8_c6_model_slot = slot;
pub const ra8_c6_model_emit_boot = emitBoot;
pub const ra8_c6_model_emit_connected = emitConnected;
pub const ra8_c6_model_emit_wifi_event = emitWifiEvent;
pub const ra8_c6_model_emit_disconnected = emitDisconnected;
pub const ra8_c6_model_emit_scan_done = emitScanDone;
pub const ra8_c6_model_emit_eth = emitEth;
pub const ra8_c6_model_emit_hci = emitHci;
pub const ra8_c6_model_emit_hollow_events = emitHollowEvents;
pub const ra8_c6_model_emit_unmodelled_event = emitUnmodelledEvent;
pub const ra8_c6_model_emit_inbound_request = emitInboundRequest;
pub const ra8_c6_model_emit_stray = emitStray;
