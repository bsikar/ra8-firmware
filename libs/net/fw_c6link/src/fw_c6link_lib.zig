//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the static library: every C ABI file `fw_c6link` ships.

pub const arena = @import("fw_c6link_arena.zig");
pub const wire = @import("fw_c6link_wire.zig");
pub const pump = @import("fw_c6link_pump.zig");
pub const dispatch = @import("fw_c6link_dispatch.zig");
pub const field = @import("fw_c6link_field.zig");
pub const emit = @import("fw_c6link_emit.zig");
pub const lifecycle = @import("fw_c6link_lifecycle.zig");
pub const ready = @import("fw_c6link_ready.zig");
pub const eth = @import("fw_c6link_eth.zig");
pub const hci = @import("fw_c6link_hci.zig");
pub const bt = @import("fw_c6link_bt.zig");
pub const fw = @import("fw_c6link_fw.zig");
pub const wifi = @import("fw_c6link_wifi.zig");
pub const bare = @import("fw_c6link_bare.zig");
pub const take = @import("fw_c6link_take.zig");
pub const resp = @import("fw_c6link_resp.zig");
pub const event = @import("fw_c6link_event.zig");
pub const consume = @import("fw_c6link_consume.zig");
pub const call = @import("fw_c6link_call.zig");
pub const ap_info = @import("fw_c6link_ap_info.zig");
pub const mac = @import("fw_c6link_mac.zig");
pub const sta = @import("fw_c6link_sta.zig");
pub const scan = @import("fw_c6link_scan.zig");
pub const capture = @import("fw_c6link_capture.zig");
pub const tlv = @import("internal/tlv.zig");

comptime {
    _ = wire;
    _ = pump;
    _ = dispatch;
    _ = field;
    _ = emit;
    _ = lifecycle;
    _ = ready;
    _ = eth;
    _ = hci;
    _ = bt;
    _ = fw;
    _ = wifi;
    _ = bare;
    _ = take;
    _ = resp;
    _ = event;
    _ = consume;
    _ = call;
    _ = ap_info;
    _ = mac;
    _ = sta;
    _ = scan;
    _ = capture;
}

test {
    _ = wire;
    _ = pump;
    _ = dispatch;
    _ = field;
    _ = emit;
    _ = lifecycle;
    _ = ready;
    _ = eth;
    _ = hci;
    _ = bt;
    _ = fw;
    _ = wifi;
    _ = bare;
    _ = take;
    _ = resp;
    _ = event;
    _ = consume;
    _ = call;
    _ = ap_info;
    _ = mac;
    _ = sta;
    _ = scan;
    _ = capture;
    @import("std").testing.refAllDecls(rpc_abi_tests);
}

const lib_self = @This();

const rpc_abi_tests = struct {
    const std = @import("std");
    const c6proto = @import("c6proto");
    const c = @import("c6link_rpc_h");

    const schema = c6proto.schema;
    const codec_rpc = c6proto.codec_rpc;

    const stub_ok: c.Ra8Err = 0;

    const stub_Hook = *const fn (link: *c.Link, req: *const schema.RpcMessage, call_idx: usize) ?schema.RpcMessage;

    const stub_State = struct {
        calls: usize = 0,
        last_req: schema.RpcMessage = .{},
        reqs: [8]schema.RpcMessage = @splat(.{}),
        resp_ids: [8]u32 = @splat(0),
        pump_ret: c.Ra8Err = 0,
        hook: ?stub_Hook = null,
    };

    var stub_state: stub_State = .{};

    fn stub_reset(hook: ?stub_Hook) void {
        stub_state = .{ .hook = hook };
        lib_self.pump.test_hook = pumpHook;
        lib_self.consume.test_hook = null;
        lib_self.fw.test_hook = null;
    }

    fn stub_openLink() c.Link {
        var link = @import("std").mem.zeroes(c.Link);
        link.open = true;
        return link;
    }

    fn pumpHook(h: *c.Link, _: u16, _: *c.Stats) u16 {
        const idx = stub_state.calls;
        stub_state.calls += 1;
        const hdr: usize = @intCast(c.ra8_c6link_header_bytes);
        const body = lib_self.tlv.body(h.tx[hdr..][0..h.tx_len]) orelse return 0x406;
        const decoded = codec_rpc.decodeRpc(body) catch return 0x406;
        stub_state.last_req = decoded;
        if (idx < stub_state.reqs.len) {
            stub_state.reqs[idx] = decoded;
            stub_state.resp_ids[idx] = h.wait.resp_id;
        }
        if (stub_state.pump_ret != stub_ok) return stub_state.pump_ret;
        if (stub_state.hook) |fn_hook| {
            if (fn_hook(h, &decoded, idx)) |reply| {
                const take_fn = h.wait.take orelse return stub_ok;
                h.wait.result = take_fn(h.wait.take_ctx, &reply);
                h.wait.satisfied = true;
            }
        }
        return stub_ok;
    }

    // --- tests/ap_info_abi.zig ---
    const ap_info_schema = c6proto.schema;

    var ap_info_include_rec: bool = true;
    var ap_info_ap_resp_code: i32 = 0;

    fn ap_info_replyAp(_: *c.Link, req: *const ap_info_schema.RpcMessage, _: usize) ?ap_info_schema.RpcMessage {
        var rec: ap_info_schema.WifiApRecord = .{ .primary = 6, .rssi = -55, .authmode = 3 };
        rec.ssid.copyFrom("benc") catch unreachable;
        rec.bssid.copyFrom(&.{ 1, 2, 3, 4, 5, 6 }) catch unreachable;
        return ap_info_schema.RpcMessage.initResp(req.uid, .{ .wifi_sta_get_ap_info = .{
            .resp = ap_info_ap_resp_code,
            .ap_record = if (ap_info_include_rec) rec else null,
        } });
    }

    test "wifi_ap_info copies associated AP record and rejects missing/error" {
        ap_info_include_rec = true;
        ap_info_ap_resp_code = 0;
        stub_reset(ap_info_replyAp);
        var link = stub_openLink();
        var out: c.ApInfo = .{};
        try std.testing.expectEqual(@as(u16, 0), ap_info.fw_c6link_wifi_ap_info(&link, &out));
        try std.testing.expectEqualStrings("benc", out.ssid[0..out.ssid_len]);
        try std.testing.expectEqual(@as(u8, 6), out.channel);
        try std.testing.expectEqual(@as(i8, -55), out.rssi);
        try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6 }, &out.bssid.octet);

        ap_info_include_rec = false;
        try std.testing.expectEqual(@as(u16, 0x406), ap_info.fw_c6link_wifi_ap_info(&link, &out));
        ap_info_ap_resp_code = -1;
        try std.testing.expectEqual(@as(u16, 0x406), ap_info.fw_c6link_wifi_ap_info(&link, &out));
    }

    // --- tests/bare_abi.zig ---
    const bare_schema = c6proto.schema;

    fn bare_replyOk(_: *c.Link, req: *const bare_schema.RpcMessage, _: usize) ?bare_schema.RpcMessage {
        return switch (req.msg_id) {
            .req_wifi_start => bare_schema.RpcMessage.initResp(req.uid, .{ .wifi_start = .{ .resp = 0 } }),
            .req_wifi_stop => bare_schema.RpcMessage.initResp(req.uid, .{ .wifi_stop = .{ .resp = 0 } }),
            .req_wifi_deinit => bare_schema.RpcMessage.initResp(req.uid, .{ .wifi_deinit = .{ .resp = 0 } }),
            .req_wifi_connect => bare_schema.RpcMessage.initResp(req.uid, .{ .wifi_connect = .{ .resp = 0 } }),
            .req_wifi_disconnect => bare_schema.RpcMessage.initResp(req.uid, .{ .wifi_disconnect = .{ .resp = 0 } }),
            else => null,
        };
    }

    test "all five bare requests encode and match their response IDs" {
        const cases = [_]struct { req: bare_schema.RpcId, resp: bare_schema.RpcId }{
            .{ .req = .req_wifi_deinit, .resp = .resp_wifi_deinit },
            .{ .req = .req_wifi_start, .resp = .resp_wifi_start },
            .{ .req = .req_wifi_stop, .resp = .resp_wifi_stop },
            .{ .req = .req_wifi_connect, .resp = .resp_wifi_connect },
            .{ .req = .req_wifi_disconnect, .resp = .resp_wifi_disconnect },
        };
        var link = stub_openLink();
        for (cases) |tc| {
            stub_reset(bare_replyOk);
            try std.testing.expectEqual(@as(u16, 0), bare.bareReqAbi(&link, @backingInt(tc.req)));
            try std.testing.expectEqual(@as(usize, 1), stub_state.calls);
            try std.testing.expectEqual(tc.req, stub_state.last_req.msg_id);
            try std.testing.expectEqual(@backingInt(tc.resp), stub_state.resp_ids[0]);
        }
    }

    test "null link and non-bare id fail cleanly" {
        stub_reset(bare_replyOk);
        var link = stub_openLink();
        try std.testing.expectEqual(@as(u16, 0x504), bare.bareReqAbi(null, 280));
        try std.testing.expectEqual(@as(u16, 0x107), bare.bareReqAbi(&link, 278));
        try std.testing.expectEqual(@as(usize, 0), stub_state.calls);
    }

    // --- tests/bt_abi.zig ---
    const bt_schema = c6proto.schema;

    var bt_fail_first_init: bool = false;

    fn bt_replyBt(_: *c.Link, req: *const bt_schema.RpcMessage, idx: usize) ?bt_schema.RpcMessage {
        // ESP_ERR_INVALID_STATE = 0x103 -> mapped to RA8 Err.invalid_state (0x104)
        const resp_code: i32 = if (bt_fail_first_init and idx == 0) 0x103 else 0;
        return bt_schema.RpcMessage.initResp(req.uid, .{ .feature_control = .{ .resp = resp_code } });
    }

    test "bt_start sends init then enable, and retries once on invalid_state" {
        var link = stub_openLink();
        bt_fail_first_init = false;
        stub_reset(bt_replyBt);
        try std.testing.expectEqual(@as(u16, 0), bt.fw_c6link_bt_start(&link));
        try std.testing.expectEqual(@as(usize, 2), stub_state.calls);
        try std.testing.expectEqual(bt_schema.RpcFeatureCommand.bt_init, stub_state.reqs[0].payload.cmd.feature_control.command);
        try std.testing.expectEqual(bt_schema.RpcFeatureCommand.bt_enable, stub_state.reqs[1].payload.cmd.feature_control.command);

        bt_fail_first_init = true;
        stub_reset(bt_replyBt);
        try std.testing.expectEqual(@as(u16, 0), bt.fw_c6link_bt_start(&link));
        try std.testing.expectEqual(@as(usize, 5), stub_state.calls);
        try std.testing.expectEqual(bt_schema.RpcFeatureCommand.bt_disable, stub_state.reqs[1].payload.cmd.feature_control.command);
        try std.testing.expectEqual(bt_schema.RpcFeatureCommand.bt_deinit, stub_state.reqs[2].payload.cmd.feature_control.command);
    }

    test "bt_stop sends disable then deinit and guards closed/null" {
        var link = stub_openLink();
        bt_fail_first_init = false;
        stub_reset(bt_replyBt);
        try std.testing.expectEqual(@as(u16, 0), bt.fw_c6link_bt_stop(&link));
        try std.testing.expectEqual(@as(usize, 2), stub_state.calls);
        try std.testing.expectEqual(bt_schema.RpcFeatureCommand.bt_disable, stub_state.reqs[0].payload.cmd.feature_control.command);
        try std.testing.expectEqual(bt_schema.RpcFeatureCommand.bt_deinit, stub_state.reqs[1].payload.cmd.feature_control.command);

        try std.testing.expectEqual(@as(u16, 0x504), bt.fw_c6link_bt_start(null));
        link.open = false;
        try std.testing.expectEqual(@as(u16, 0x10F), bt.fw_c6link_bt_stop(&link));
    }

    // --- tests/fw_abi.zig ---
    const fw_schema = c6proto.schema;

    var fw_fw_resp_code: i32 = 0;

    fn fw_replyFw(_: *c.Link, req: *const fw_schema.RpcMessage, _: usize) ?fw_schema.RpcMessage {
        var body: fw_schema.CtrlResp = .{ .get_coprocessor_fw_version = .{
            .resp = fw_fw_resp_code,
            .major1 = 2,
            .minor1 = 3,
            .patch1 = 4,
            .chip_id = 13,
        } };
        body.get_coprocessor_fw_version.idf_target.copyFrom("esp32c6") catch unreachable;
        return fw_schema.RpcMessage.initResp(req.uid, body);
    }

    test "fw_version copies fields and handles guards/errors" {
        fw_fw_resp_code = 0;
        stub_reset(fw_replyFw);
        var link = stub_openLink();
        var out: c.FwVersion = .{};
        try std.testing.expectEqual(@as(u16, 0), fw.fw_c6link_fw_version(&link, &out));
        try std.testing.expectEqual(fw_schema.RpcId.req_get_coprocessor_fw_version, stub_state.last_req.msg_id);
        try std.testing.expectEqual(@as(u32, 2), out.major);
        try std.testing.expectEqual(@as(u32, 3), out.minor);
        try std.testing.expectEqual(@as(u32, 4), out.patch);
        try std.testing.expectEqual(@as(u32, 13), out.chip_id);
        try std.testing.expectEqualStrings("esp32c6", out.target[0..out.target_len]);

        try std.testing.expectEqual(@as(u16, 0x504), fw.fw_c6link_fw_version(null, &out));
        try std.testing.expectEqual(@as(u16, 0x504), fw.fw_c6link_fw_version(&link, null));
        fw_fw_resp_code = -1;
        try std.testing.expectEqual(@as(u16, 0x406), fw.fw_c6link_fw_version(&link, &out));
    }

    // --- tests/mac_abi.zig ---
    const mac_schema = c6proto.schema;

    var mac_mac_bytes: []const u8 = &.{ 0x24, 0x0A, 0xC4, 0x01, 0x02, 0x03 };
    var mac_mac_resp_code: i32 = 0;

    fn mac_replyMac(_: *c.Link, req: *const mac_schema.RpcMessage, _: usize) ?mac_schema.RpcMessage {
        var body: mac_schema.CtrlResp = .{ .get_mac_address = .{ .resp = mac_mac_resp_code } };
        body.get_mac_address.mac.copyFrom(mac_mac_bytes) catch unreachable;
        return mac_schema.RpcMessage.initResp(req.uid, body);
    }

    test "wifi_mac asks station interface, copies mac, rejects bad len and errors" {
        mac_mac_bytes = &.{ 0x24, 0x0A, 0xC4, 0x01, 0x02, 0x03 };
        mac_mac_resp_code = 0;
        stub_reset(mac_replyMac);
        var link = stub_openLink();
        var out: c.Mac = .{};
        try std.testing.expectEqual(@as(u16, 0), mac.fw_c6link_wifi_mac(&link, &out));
        try std.testing.expectEqual(@as(i32, 0), stub_state.last_req.payload.cmd.get_mac_address.mode);
        try std.testing.expectEqualSlices(u8, mac_mac_bytes, &out.octet);

        mac_mac_bytes = &.{ 1, 2, 3 };
        try std.testing.expectEqual(@as(u16, 0x406), mac.fw_c6link_wifi_mac(&link, &out));
        mac_mac_resp_code = -1;
        try std.testing.expectEqual(@as(u16, 0x406), mac.fw_c6link_wifi_mac(&link, &out));
        try std.testing.expectEqual(@as(u16, 0x504), mac.fw_c6link_wifi_mac(null, &out));
    }

    // --- tests/scan_abi.zig ---
    const scan_schema = c6proto.schema;

    var scan_announced: i32 = 2;

    fn scan_replyScan(link: *c.Link, req: *const scan_schema.RpcMessage, _: usize) ?scan_schema.RpcMessage {
        switch (req.msg_id) {
            .req_wifi_scan_start => {
                link.scan_done = true;
                return scan_schema.RpcMessage.initResp(req.uid, .{ .wifi_scan_start = .{ .resp = 0 } });
            },
            .req_wifi_scan_get_ap_num => {
                return scan_schema.RpcMessage.initResp(req.uid, .{ .wifi_scan_get_ap_num = .{ .resp = 0, .number = scan_announced } });
            },
            .req_wifi_scan_get_ap_records => {
                var body: scan_schema.CtrlResp = .{ .wifi_scan_get_ap_records = .{ .resp = 0, .number = 2 } };
                var r0: scan_schema.WifiApRecord = .{ .primary = 1, .rssi = -40 };
                r0.ssid.copyFrom("ap0") catch unreachable;
                r0.bssid.copyFrom(&.{ 1, 1, 1, 1, 1, 1 }) catch unreachable;
                _ = body.wifi_scan_get_ap_records.ap_records.append(r0);
                var r1: scan_schema.WifiApRecord = .{ .primary = 11, .rssi = -70 };
                r1.ssid.copyFrom("ap1") catch unreachable;
                r1.bssid.copyFrom(&.{ 2, 2, 2, 2, 2, 2 }) catch unreachable;
                _ = body.wifi_scan_get_ap_records.ap_records.append(r1);
                return scan_schema.RpcMessage.initResp(req.uid, body);
            },
            else => return null,
        }
    }

    test "wifi_scan runs start -> ap_num -> ap_records and fills output" {
        scan_announced = 2;
        stub_reset(scan_replyScan);
        var link = stub_openLink();
        var out: [4]c.ApInfo = @splat(.{});
        var count: u16 = 99;
        try std.testing.expectEqual(@as(u16, 0), scan.fw_c6link_wifi_scan(&link, &out, 4, &count));
        try std.testing.expectEqual(@as(u16, 2), count);
        try std.testing.expectEqualStrings("ap0", out[0].ssid[0..out[0].ssid_len]);
        try std.testing.expectEqualStrings("ap1", out[1].ssid[0..out[1].ssid_len]);
        try std.testing.expectEqual(@as(usize, 3), stub_state.calls);

        scan_announced = 0;
        stub_reset(scan_replyScan);
        try std.testing.expectEqual(@as(u16, 0), scan.fw_c6link_wifi_scan(&link, &out, 4, &count));
        try std.testing.expectEqual(@as(u16, 0), count);
        try std.testing.expectEqual(@as(usize, 2), stub_state.calls);
    }

    // --- tests/sta_abi.zig ---
    const sta_schema = c6proto.schema;

    fn sta_replySta(_: *c.Link, req: *const sta_schema.RpcMessage, _: usize) ?sta_schema.RpcMessage {
        return switch (req.msg_id) {
            .req_wifi_set_config => sta_schema.RpcMessage.initResp(req.uid, .{ .wifi_set_config = .{ .resp = 0 } }),
            .req_wifi_connect => sta_schema.RpcMessage.initResp(req.uid, .{ .wifi_connect = .{ .resp = 0 } }),
            else => null,
        };
    }

    test "sta_cfg_set and wifi_join encode credentials and connect" {
        stub_reset(sta_replySta);
        var cfg: c.StaCfg = .{};
        try std.testing.expectEqual(@as(u16, 0), sta.fw_c6link_sta_cfg_set(&cfg, "bench-ap", "secret123"));
        try std.testing.expectEqual(@as(u8, 8), cfg.ssid_len);
        try std.testing.expectEqual(@as(u8, 9), cfg.pass_len);

        var link = stub_openLink();
        cfg.channel = 6;
        cfg.bssid_set = true;
        cfg.bssid.octet = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
        try std.testing.expectEqual(@as(u16, 0), sta.fw_c6link_wifi_join(&link, &cfg));
        try std.testing.expectEqual(@as(usize, 2), stub_state.calls);
        const wire_sta = stub_state.reqs[0].payload.cmd.wifi_set_config.cfg.?.sta;
        try std.testing.expectEqualStrings("bench-ap", wire_sta.ssid.slice());
        try std.testing.expectEqualStrings("secret123", wire_sta.password.slice());
        try std.testing.expectEqual(@as(u32, 6), wire_sta.channel);
        try std.testing.expect(wire_sta.bssid_set);
        try std.testing.expectEqualSlices(u8, &cfg.bssid.octet, wire_sta.bssid.slice());
        try std.testing.expectEqual(sta_schema.RpcId.req_wifi_connect, stub_state.reqs[1].msg_id);
        try std.testing.expect(std.mem.allEqual(u8, &link.tx, 0));
    }

    // --- tests/wifi_abi.zig ---
    const wifi_schema = c6proto.schema;

    fn wifi_replyWifi(_: *c.Link, req: *const wifi_schema.RpcMessage, _: usize) ?wifi_schema.RpcMessage {
        return switch (req.msg_id) {
            .req_wifi_init => wifi_schema.RpcMessage.initResp(req.uid, .{ .wifi_init = .{ .resp = 0 } }),
            .req_set_wifi_mode => wifi_schema.RpcMessage.initResp(req.uid, .{ .set_wifi_mode = .{ .resp = 0 } }),
            .req_wifi_start => wifi_schema.RpcMessage.initResp(req.uid, .{ .wifi_start = .{ .resp = 0 } }),
            .req_wifi_stop => wifi_schema.RpcMessage.initResp(req.uid, .{ .wifi_stop = .{ .resp = 0 } }),
            .req_wifi_deinit => wifi_schema.RpcMessage.initResp(req.uid, .{ .wifi_deinit = .{ .resp = 0 } }),
            .req_wifi_disconnect => wifi_schema.RpcMessage.initResp(req.uid, .{ .wifi_disconnect = .{ .resp = 0 } }),
            else => null,
        };
    }

    test "wifi_start sends init, set_mode=STA, then bare start" {
        stub_reset(wifi_replyWifi);
        var link = stub_openLink();
        try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_start(&link));
        try std.testing.expectEqual(@as(usize, 3), stub_state.calls);
        try std.testing.expect(stub_state.reqs[0].payload.cmd.wifi_init.cfg != null);
        try std.testing.expectEqual(@as(i32, 1), stub_state.reqs[1].payload.cmd.set_wifi_mode.mode);
        try std.testing.expectEqual(wifi_schema.RpcId.req_wifi_start, stub_state.reqs[2].msg_id);
    }

    test "wifi_stop and wifi_leave issue bare requests" {
        stub_reset(wifi_replyWifi);
        var link = stub_openLink();
        try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_stop(&link));
        try std.testing.expectEqual(@as(usize, 2), stub_state.calls);
        try std.testing.expectEqual(wifi_schema.RpcId.req_wifi_stop, stub_state.reqs[0].msg_id);
        try std.testing.expectEqual(wifi_schema.RpcId.req_wifi_deinit, stub_state.reqs[1].msg_id);

        stub_reset(wifi_replyWifi);
        try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_leave(&link));
        try std.testing.expectEqual(@as(usize, 1), stub_state.calls);
        try std.testing.expectEqual(wifi_schema.RpcId.req_wifi_disconnect, stub_state.reqs[0].msg_id);
    }
};
