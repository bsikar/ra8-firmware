//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ATT PDU codecs, static GATT database (GAP/GATT/BAS + custom
//! 128-bit UUIDs), discovery, read/read-blob/write, CCCD subscriptions,
//! notifications/indications, and security level enforcement.

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const att = ble.att;
const gatt = ble.gatt;
const types = ble.types;

test "ATT PDU encode/decode round-trip" {
    var buf: [64]u8 = undefined;
    const req = try att.encode(&buf, .{ .exchange_mtu_req = .{ .client_rx_mtu = 247 } }, 23);
    try testing.expectEqualSlices(u8, &.{ 0x02, 0xF7, 0x00 }, req);
    const dec = try att.decode(req);
    try testing.expectEqual(@as(u16, 247), dec.exchange_mtu_req.client_rx_mtu);

    const w = try att.encode(&buf, .{ .write_req = .{ .handle = 0x0012, .value = "hello" } }, 23);
    const wd = try att.decode(w);
    try testing.expectEqual(@as(u16, 0x0012), wd.write_req.handle);
    try testing.expectEqualSlices(u8, "hello", wd.write_req.value);
}

test "Static GATT DB discovery, read/blob/write, CCCD notify/indicate, and security checks" {
    var db = gatt.Database{};
    try db.initStandardServices("EK-RA8D2", 87);

    // Add a custom 128-bit service with an encrypted-read/authenticated-write char.
    const custom_svc_uuid = types.Uuid.from128(.{
        0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
        0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0, 0x01,
    });
    const custom_chr_uuid = types.Uuid.from128(.{
        0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
        0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0, 0x02,
    });
    _ = try db.addPrimaryService(custom_svc_uuid);
    const sec_char = try db.addCharacteristic(
        custom_chr_uuid,
        gatt.CharProp.read | gatt.CharProp.write | gatt.CharProp.write_without_rsp | gatt.CharProp.indicate,
        .{
            .read = true,
            .write = true,
            .write_no_rsp = true,
            .read_sec = .encrypted,
            .write_sec = .lesc_authenticated,
        },
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ012345",
    );

    var srv = gatt.Server{ .db = &db };
    var conn_mtu: u16 = 23;
    var req_buf: [64]u8 = undefined;
    var rsp_buf: [types.max_att_mtu]u8 = undefined;

    // 1. Exchange MTU
    const mtu_req = try gatt.Client.buildExchangeMtu(&req_buf, 128);
    const mtu_res = try srv.handlePdu(1, &conn_mtu, .none, mtu_req, &rsp_buf);
    try testing.expectEqual(@as(u16, 128), conn_mtu);
    try testing.expectEqual(@as(u16, types.max_att_mtu), (try att.decode(mtu_res.response.?)).exchange_mtu_rsp.server_rx_mtu);
    try testing.expectEqual(@as(u16, 128), mtu_res.event.?.mtu_changed.mtu);

    // 2. Discover Primary Services (16-bit group first: GAP, GATT, BAS)
    const dsvc_req = try gatt.Client.buildDiscoverPrimaryServices(&req_buf, 1, 0xFFFF, conn_mtu);
    const dsvc_res = try srv.handlePdu(1, &conn_mtu, .none, dsvc_req, &rsp_buf);
    const dsvc_pdu = (try att.decode(dsvc_res.response.?)).read_by_group_type_rsp;
    var svcs: [8]gatt.DiscoveredService = undefined;
    const n_svcs = try gatt.Client.parsePrimaryServices(dsvc_pdu.entry_len, dsvc_pdu.data, &svcs);
    try testing.expectEqual(@as(usize, 3), n_svcs);
    try testing.expect(svcs[0].uuid.eql(types.Uuid.from16(gatt.Uuid16.gap_service)));
    try testing.expect(svcs[1].uuid.eql(types.Uuid.from16(gatt.Uuid16.gatt_service)));
    try testing.expect(svcs[2].uuid.eql(types.Uuid.from16(gatt.Uuid16.battery_service)));

    // Discover 128-bit custom service starting after BAS end_handle.
    const dsvc2_req = try gatt.Client.buildDiscoverPrimaryServices(&req_buf, svcs[2].end_handle + 1, 0xFFFF, conn_mtu);
    const dsvc2_res = try srv.handlePdu(1, &conn_mtu, .none, dsvc2_req, &rsp_buf);
    const dsvc2_pdu = (try att.decode(dsvc2_res.response.?)).read_by_group_type_rsp;
    const n_svcs2 = try gatt.Client.parsePrimaryServices(dsvc2_pdu.entry_len, dsvc2_pdu.data, &svcs);
    try testing.expectEqual(@as(usize, 1), n_svcs2);
    try testing.expect(svcs[0].uuid.eql(custom_svc_uuid));

    // 3. Read GAP Device Name & Battery Level
    const rd_name = try gatt.Client.buildRead(&req_buf, db.device_name_handle, conn_mtu);
    const rd_name_rsp = (try att.decode((try srv.handlePdu(1, &conn_mtu, .none, rd_name, &rsp_buf)).response.?)).read_rsp;
    try testing.expectEqualSlices(u8, "EK-RA8D2", rd_name_rsp.value);

    const rd_bas = try gatt.Client.buildRead(&req_buf, db.battery_level_handle, conn_mtu);
    const rd_bas_rsp = (try att.decode((try srv.handlePdu(1, &conn_mtu, .none, rd_bas, &rsp_buf)).response.?)).read_rsp;
    try testing.expectEqualSlices(u8, &.{87}, rd_bas_rsp.value);

    // 4. Notification denied before CCCD subscribe, allowed after CCCD write.
    try testing.expectError(error.PermissionDenied, srv.buildNotification(1, db.battery_level_handle, &.{80}, conn_mtu, &rsp_buf));
    const sub_req = try gatt.Client.buildWrite(&req_buf, db.battery_cccd_handle, &.{ 0x01, 0x00 }, conn_mtu);
    const sub_res = try srv.handlePdu(1, &conn_mtu, .none, sub_req, &rsp_buf);
    try testing.expectEqual(att.Pdu.write_rsp, try att.decode(sub_res.response.?));
    try testing.expectEqual(@as(u16, gatt.CccdBits.notify), sub_res.event.?.subscribe.cccd_bits);
    const ntf = try srv.buildNotification(1, db.battery_level_handle, &.{80}, conn_mtu, &rsp_buf);
    try testing.expectEqualSlices(u8, &.{80}, (try att.decode(ntf)).handle_value_ntf.value);

    // 5. Security enforcement on encrypted/authenticated custom characteristic.
    const rd_sec = try gatt.Client.buildRead(&req_buf, sec_char.value_handle, conn_mtu);
    const denied_rd = (try att.decode((try srv.handlePdu(1, &conn_mtu, .none, rd_sec, &rsp_buf)).response.?)).error_rsp;
    try testing.expectEqual(att.ErrorCode.insufficient_encryption, denied_rd.err_code);

    // Read Blob works once encrypted.
    const rd_blob = try gatt.Client.buildReadBlob(&req_buf, sec_char.value_handle, 26, conn_mtu);
    const blob_rsp = (try att.decode((try srv.handlePdu(1, &conn_mtu, .encrypted, rd_blob, &rsp_buf)).response.?)).read_blob_rsp;
    try testing.expectEqualSlices(u8, "012345", blob_rsp.part_value);

    // Write requires LESC authenticated -> denied with mere .encrypted, allowed with .lesc_authenticated.
    const wr_sec = try gatt.Client.buildWrite(&req_buf, sec_char.value_handle, "secret!", conn_mtu);
    const denied_wr = (try att.decode((try srv.handlePdu(1, &conn_mtu, .encrypted, wr_sec, &rsp_buf)).response.?)).error_rsp;
    try testing.expectEqual(att.ErrorCode.insufficient_authentication, denied_wr.err_code);

    const ok_wr = try srv.handlePdu(1, &conn_mtu, .lesc_authenticated, wr_sec, &rsp_buf);
    try testing.expectEqual(att.Pdu.write_rsp, try att.decode(ok_wr.response.?));
    try testing.expectEqualSlices(u8, "secret!", try db.getValue(sec_char.value_handle));
}

test "adversarial GATT: find_by_type_value enforces read/security, prepare_write rejects MTU overflow, DiscoveryClient rejects regressing handles" {
    var db = gatt.Database{};
    const svc_uuid = types.Uuid.from16(0xFFE0);
    const secret_uuid = types.Uuid.from16(0xFFE1);
    const write_uuid = types.Uuid.from16(0xFFE2);
    _ = try db.addPrimaryService(svc_uuid);
    const sec_ch = try db.addCharacteristic(secret_uuid, gatt.CharProp.read, .{
        .read = true,
        .read_sec = .lesc_authenticated,
    }, "SECRET");
    const wr_only = try db.addCharacteristic(write_uuid, gatt.CharProp.write, .{
        .read = false,
        .write = true,
    }, "HIDDEN");

    var srv = gatt.Server{ .db = &db };
    var req_buf: [64]u8 = undefined;
    var rsp_buf: [64]u8 = undefined;
    var mtu: u16 = 23;

    // Unauthenticated find_by_type_value must NOT reveal secret value.
    const probe1 = try att.encode(&req_buf, .{ .find_by_type_value_req = .{
        .start_handle = 0x0001,
        .end_handle = 0xFFFF,
        .attr_type = 0xFFE1,
        .attr_value = "SECRET",
    } }, mtu);
    const rsp1 = (try att.decode((try srv.handlePdu(1, &mtu, .none, probe1, &rsp_buf)).response.?)).error_rsp;
    try testing.expectEqual(att.ErrorCode.attribute_not_found, rsp1.err_code);

    // Authenticated find_by_type_value succeeds on readable secret attribute.
    const rsp1_ok = (try att.decode((try srv.handlePdu(1, &mtu, .lesc_authenticated, probe1, &rsp_buf)).response.?)).find_by_type_value_rsp;
    try testing.expectEqual(@as(usize, 4), rsp1_ok.handles_info.len);
    try testing.expectEqual(sec_ch.value_handle, types.readU16Le(rsp1_ok.handles_info[0..2]));

    // Unreadable attribute (read=false) must NEVER match find_by_type_value even at LESC level.
    const probe2 = try att.encode(&req_buf, .{ .find_by_type_value_req = .{
        .start_handle = 0x0001,
        .end_handle = 0xFFFF,
        .attr_type = 0xFFE2,
        .attr_value = "HIDDEN",
    } }, mtu);
    const rsp2 = (try att.decode((try srv.handlePdu(1, &mtu, .lesc_authenticated, probe2, &rsp_buf)).response.?)).error_rsp;
    try testing.expectEqual(att.ErrorCode.attribute_not_found, rsp2.err_code);

    // prepare_write_req exceeding MTU (5 + part_value.len > 23) must fail WITHOUT enqueuing.
    const big_part: [20]u8 = @splat(0xAA);
    const prep_req = try att.encode(&req_buf, .{ .prepare_write_req = .{
        .handle = wr_only.value_handle,
        .offset = 0,
        .part_value = &big_part,
    } }, 64);
    const prep_rsp = (try att.decode((try srv.handlePdu(1, &mtu, .none, prep_req, &rsp_buf)).response.?)).error_rsp;
    try testing.expectEqual(att.ErrorCode.invalid_attr_value_len, prep_rsp.err_code);
    try testing.expectEqual(@as(usize, 0), db.prepare_queue.countForConnection(1));

    // DiscoveryClient must fail instead of looping forever when server returns regressing/invalid service handles.
    var disc = ble.gatt_client.DiscoveryClient{};
    var out_pdu: [64]u8 = undefined;
    _ = try disc.start(1, 23, &out_pdu);
    // Valid first page: 0x0001..0x0005
    const page1 = [_]u8{ 0x01, 0x00, 0x05, 0x00, 0x00, 0x18 };
    const next_req = try disc.onAttPdu(.{ .read_by_group_type_rsp = .{ .entry_len = 6, .data = &page1 } }, 23, &out_pdu);
    try testing.expect(next_req != null);
    // Malicious second page regresses back to 0x0001..0x0005 -> must fail!
    const bad_next = try disc.onAttPdu(.{ .read_by_group_type_rsp = .{ .entry_len = 6, .data = &page1 } }, 23, &out_pdu);
    try testing.expect(bad_next == null);
    try testing.expectEqual(ble.gatt_client.DiscoveryPhase.failed, disc.phase);
}
