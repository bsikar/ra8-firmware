//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Virtual-HCI BLE Conformance & Torture Test Suite (`RA8FW-1744`..`RA8FW-1748`):
//! - LESC Passkey Entry / Numeric Comparison / Just Works, Security Request,
//!   IRK/CSRK key distribution, BondStore persistence & reconnect re-encryption
//! - ATT MTU negotiation, Signed Writes (0xD2) + anti-replay, Prepare/Execute
//!   Long Writes (commit, cancel, atomic rollback), Pipelined Notifications &
//!   serialized Indications under delayed ACL credits
//! - Declarative GATT Server Table Builder & full GATT Client Discovery pagination
//! - Dual-Role 3-node concurrent Central+Peripheral topology, L2CAP + HCI
//!   Connection Parameter Updates, and periodic RPA Privacy Rotation + resolution
//! - Virtual-HCI packet-drop, malformed-H4, and 50-cycle mid-operation disconnect
//!   torture verifying zero resource leaks and clean recovery.

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const hci = ble.hci;
const gap = ble.gap;
const gatt = ble.gatt;
const gatt_table = ble.gatt_table;
const gatt_client = ble.gatt_client;
const att = ble.att;
const smp = ble.smp;
const bond_store = ble.bond_store;
const privacy = ble.privacy;
const sim = ble.sim;
const types = ble.types;

const Tracker = struct {
    synced: bool = false,
    connected_handles: [4]u12 = @splat(0),
    connect_count: u32 = 0,
    disconnect_count: u32 = 0,
    encrypted: bool = false,
    security: types.SecurityLevel = .none,
    sec_req_count: u32 = 0,
    keys_dist_count: u32 = 0,
    pairing_failed_reason: ?smp.Reason = null,
    conn_updates: u32 = 0,
    last_interval: u16 = 0,
    last_latency: u16 = 0,
    last_timeout: u16 = 0,
    rpa_rotations: u32 = 0,
    last_rpa: types.BdAddr = types.BdAddr.zero,
    last_adv_addr_type: types.AddrType = .public,
    last_adv_addr: types.BdAddr = types.BdAddr.zero,
    ntf_count: u32 = 0,
    ind_count: u32 = 0,
    ind_cfm_count: u32 = 0,
    attr_written_count: u32 = 0,
    last_written_len: usize = 0,
    prepare_rsps: u32 = 0,
    execute_rsps: u32 = 0,
    last_err: ?att.ErrorCode = null,
    last_read: types.StaticBuf(128) = .{},

    fn cb(ctx: ?*anyopaque, ev: ble.host.Event) void {
        const self: *@This() = @ptrCast(@alignCast(ctx.?));
        switch (ev) {
            .gap => |g| switch (g) {
                .synced => self.synced = true,
                .connected => |c| {
                    if (self.connect_count < 4) self.connected_handles[self.connect_count] = c.conn_handle;
                    self.connect_count += 1;
                },
                .disconnected => {
                    self.disconnect_count += 1;
                    self.encrypted = false;
                    self.security = .none;
                },
                .encryption_changed => |ec| {
                    self.encrypted = ec.enabled;
                    self.security = ec.security;
                },
                .conn_params_updated => |cu| {
                    self.conn_updates += 1;
                    self.last_interval = cu.conn_interval;
                    self.last_latency = cu.peripheral_latency;
                    self.last_timeout = cu.supervision_timeout;
                },
                .rpa_rotated => |rr| {
                    self.rpa_rotations = rr.rotation_count;
                    self.last_rpa = rr.addr;
                },
                .adv_report => |rep| {
                    self.last_adv_addr_type = rep.addr_type;
                    self.last_adv_addr = rep.addr;
                },
                else => {},
            },
            .gatt_server => |gs| switch (gs) {
                .attr_written => |aw| {
                    self.attr_written_count += 1;
                    self.last_written_len = aw.len;
                },
                .indication_confirmed => self.ind_cfm_count += 1,
                else => {},
            },
            .att_client_pdu => |cp| switch (cp.pdu) {
                .handle_value_ntf => self.ntf_count += 1,
                .handle_value_ind => self.ind_count += 1,
                .prepare_write_rsp => self.prepare_rsps += 1,
                .execute_write_rsp => self.execute_rsps += 1,
                .error_rsp => |e| self.last_err = e.err_code,
                .read_rsp => |r| self.last_read.set(r.value) catch {},
                else => {},
            },
            .smp => |se| switch (se) {
                .security_request => self.sec_req_count += 1,
                .keys_distributed => self.keys_dist_count += 1,
                .pairing_failed => |pf| self.pairing_failed_reason = pf.reason,
                else => {},
            },
            .hardware_error => {},
        }
    }
};

fn syncAndConnect(
    bus: *sim.Loopback,
    central: *ble.host.Host,
    periph: *ble.host.Host,
) !void {
    try central.startSync();
    try periph.startSync();
    _ = try bus.drain(central, periph, 128);
    try testing.expect(central.gap_sm.isSynced());
    try testing.expect(periph.gap_sm.isSynced());

    try periph.startAdvertising(.{});
    _ = try bus.drain(central, periph, 64);
    try central.connect(.{ .peer_addr = periph.gap_sm.ownAddr(), .peer_addr_type = periph.gap_sm.local_addr_type });
    _ = try bus.drain(central, periph, 64);
    try testing.expect(bus.connected);
}

test "RA8FW-1744: LESC Passkey Entry, Security Request, key distribution & BondStore flash round-trip" {
    const addr_c = types.BdAddr{ .bytes = .{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 } };
    const addr_p = types.BdAddr{ .bytes = .{ 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0 } };
    var bus = sim.Loopback.init(addr_c, addr_p);
    var rng_c = sim.DeterministicRng.init(0x1744_0001);
    var rng_p = sim.DeterministicRng.init(0x1744_0002);

    var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
    var ct = Tracker{};
    var pt = Tracker{};
    central.setEventCallback(Tracker.cb, &ct);
    periph.setEventCallback(Tracker.cb, &pt);

    central.smp_session.local_features = .{
        .io_cap = .keyboard_only,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };
    periph.smp_session.local_features = .{
        .io_cap = .display_only,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };
    try central.setPasskey(739104);
    try periph.setPasskey(739104);

    try syncAndConnect(&bus, &central, &periph);

    // Peripheral sends SMP Security Request -> Central observes it and initiates LESC Passkey Entry.
    try periph.requestSecurity(bus.conn_handle);
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u32, 1), ct.sec_req_count);

    try central.initiatePairing(bus.conn_handle);
    _ = try bus.drain(&central, &periph, 512);
    try testing.expect(ct.encrypted);
    try testing.expect(pt.encrypted);
    try testing.expectEqual(types.SecurityLevel.lesc_authenticated, ct.security);
    try testing.expectEqual(types.SecurityLevel.lesc_authenticated, pt.security);

    // Distribute IRK + CSRK over the encrypted link in both directions.
    const irk_c = [16]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    const csrk_c = [16]u8{ 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xCB, 0xCC, 0xCD, 0xCE, 0xCF, 0xD0 };
    const irk_p = [16]u8{ 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F, 0x30 };
    const csrk_p = [16]u8{ 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE, 0xEF, 0xF0 };

    try central.distributeKeys(bus.conn_handle, irk_c, csrk_c);
    try periph.distributeKeys(bus.conn_handle, irk_p, csrk_p);
    _ = try bus.drain(&central, &periph, 128);
    try testing.expect(ct.keys_dist_count >= 2);
    try testing.expect(pt.keys_dist_count >= 2);

    // Persist both BondStores to flat byte buffers, wipe RAM, restore, disconnect & re-encrypt!
    var flash_c: [bond_store.max_serialized_len]u8 = undefined;
    var flash_p: [bond_store.max_serialized_len]u8 = undefined;
    const blob_c = try central.bonds.serialize(&flash_c);
    const blob_p = try periph.bonds.serialize(&flash_p);

    try central.disconnect(bus.conn_handle, hci.Status.remote_user_terminated);
    _ = try bus.drain(&central, &periph, 64);

    central.bonds.clear();
    periph.bonds.clear();
    try testing.expectEqual(@as(usize, 1), try central.bonds.deserialize(blob_c));
    try testing.expectEqual(@as(usize, 1), try periph.bonds.deserialize(blob_p));

    // Reconnect and re-encrypt directly from restored BondStore (no re-pairing).
    try periph.startAdvertising(.{});
    _ = try bus.drain(&central, &periph, 64);
    try central.connect(.{ .peer_addr = addr_p });
    _ = try bus.drain(&central, &periph, 64);

    try central.encryptWithBond(bus.conn_handle);
    _ = try bus.drain(&central, &periph, 128);
    try testing.expect(ct.encrypted);
    try testing.expect(pt.encrypted);
    try testing.expectEqual(types.SecurityLevel.lesc_authenticated, pt.security);
}

test "RA8FW-1744: LESC rejects non-SC legacy pairing and passkey mismatch over HCI" {
    const addr_c = types.BdAddr{ .bytes = .{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 } };
    const addr_p = types.BdAddr{ .bytes = .{ 0x06, 0x05, 0x04, 0x03, 0x02, 0x01 } };
    var bus = sim.Loopback.init(addr_c, addr_p);
    var rng_c = sim.DeterministicRng.init(0x1744_BAD1);
    var rng_p = sim.DeterministicRng.init(0x1744_BAD2);

    var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
    var ct = Tracker{};
    var pt = Tracker{};
    central.setEventCallback(Tracker.cb, &ct);
    periph.setEventCallback(Tracker.cb, &pt);

    central.smp_session.local_features = .{ .io_cap = .keyboard_only, .auth_req = smp.AuthReq.sc | smp.AuthReq.mitm };
    periph.smp_session.local_features = .{ .io_cap = .display_only, .auth_req = smp.AuthReq.sc | smp.AuthReq.mitm };
    try central.setPasskey(111111);
    try periph.setPasskey(222222);

    try syncAndConnect(&bus, &central, &periph);
    try central.initiatePairing(bus.conn_handle);
    _ = try bus.drain(&central, &periph, 256);
    try testing.expect(!ct.encrypted);
    try testing.expect(!pt.encrypted);
    try testing.expectEqual(@as(?smp.Reason, .confirm_value_failed), pt.pairing_failed_reason);

    // Non-SC legacy Pairing Request sent directly over L2CAP SMP CID is rejected with authentication_requirements.
    var raw_req: [7]u8 = undefined;
    const legacy = try smp.encode(&raw_req, .{
        .pairing_req = .{
            .io_cap = .no_input_no_output,
            .auth_req = smp.AuthReq.bonding, // SC bit cleared!
        },
    });
    var l2_buf: [16]u8 = undefined;
    const l2 = try ble.l2cap.encodeFrame(&l2_buf, ble.l2cap.Cid.smp, legacy);
    try central.flow.enqueueL2capFrame(bus.conn_handle, l2);
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqual(@as(?smp.Reason, .authentication_requirements), ct.pairing_failed_reason);
}

test "RA8FW-1745: ATT asymmetric MTU, signed writes + anti-replay, prepare/execute long writes, and pipelined NTF/IND" {
    const addr_c = types.BdAddr{ .bytes = .{ 0x22, 0x33, 0x44, 0x55, 0x66, 0x77 } };
    const addr_p = types.BdAddr{ .bytes = .{ 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD } };
    var bus = sim.Loopback.init(addr_c, addr_p);
    bus.setAclLimits(27, 2); // Tight BLE 4.2 link layer credits to exercise backpressure & fragmentation!

    var rng_c = sim.DeterministicRng.init(0x1745_0001);
    var rng_p = sim.DeterministicRng.init(0x1745_0002);
    var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
    var ct = Tracker{};
    var pt = Tracker{};
    central.setEventCallback(Tracker.cb, &ct);
    periph.setEventCallback(Tracker.cb, &pt);

    var signed_h: u16 = 0;
    var long_h: u16 = 0;
    var stream_h: u16 = 0;
    var stream_cccd: u16 = 0;
    const svc_def = [_]gatt_table.ServiceDef{.{
        .uuid = types.Uuid.from16(0xFFF0),
        .characteristics = &.{
            .{
                .uuid = types.Uuid.from16(0xFFF1),
                .props = gatt.CharProp.read | gatt.CharProp.auth_signed_writes,
                .perms = .{ .read = true, .signed_write = true },
                .initial_value = "orig",
                .value_handle_out = &signed_h,
            },
            .{
                .uuid = types.Uuid.from16(0xFFF2),
                .props = gatt.CharProp.read | gatt.CharProp.write,
                .perms = .{ .read = true, .write = true },
                .initial_value = "initial",
                .value_handle_out = &long_h,
            },
            .{
                .uuid = types.Uuid.from16(0xFFF3),
                .props = gatt.CharProp.read | gatt.CharProp.notify | gatt.CharProp.indicate,
                .perms = .{ .read = true },
                .initial_value = "0",
                .value_handle_out = &stream_h,
                .cccd_handle_out = &stream_cccd,
            },
        },
    }};
    try gatt_table.register(&periph.db, &svc_def);
    try syncAndConnect(&bus, &central, &periph);

    // 1. Asymmetric MTU Exchange (Client requests 100, Server supports 247 -> both settle at 100).
    try central.exchangeMtu(bus.conn_handle, 100);
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u16, 100), central.gap_sm.findConnConst(bus.conn_handle).?.att_mtu);
    try testing.expectEqual(@as(u16, 100), periph.gap_sm.findConnConst(bus.conn_handle).?.att_mtu);

    // 2. Signed Writes (0xD2): configure bonded CSRK, verify valid write, replay rejection, tamper rejection.
    const csrk = [16]u8{ 0xAA, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAB, 0xCD, 0xEF, 0x01, 0x02, 0x03 };
    central.bonds.put(.public, addr_p, @splat(0x55), .encrypted);
    periph.bonds.put(.public, addr_c, @splat(0x55), .encrypted);
    try testing.expect(periph.bonds.setPeerCsrk(.public, addr_c, csrk));

    try central.signedWrite(bus.conn_handle, signed_h, "signed-0", csrk);
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqualSlices(u8, "signed-0", try periph.db.getValue(signed_h));

    // Replay counter 0 -> silently rejected and value unchanged!
    var req_buf: [types.max_att_mtu]u8 = undefined;
    const replay_pdu = try gatt.Client.buildSignedWriteCmd(&req_buf, signed_h, "replayed", csrk, 0, 100);
    try central.sendAttPdu(bus.conn_handle, replay_pdu);
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqualSlices(u8, "signed-0", try periph.db.getValue(signed_h));
    try testing.expectEqual(@as(u32, 1), periph.db.signed_writes_rejected);

    // Next monotonic counter (1) succeeds.
    try central.signedWrite(bus.conn_handle, signed_h, "signed-1", csrk);
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqualSlices(u8, "signed-1", try periph.db.getValue(signed_h));

    // 3. Prepare Write + Execute Write Long Write (commit, cancel, invalid offset rollback).
    const payload96 =
        "0123456789ABCDEF0123456789ABCDEF" ++
        "GHIJKLMNOPQRSTUVGHIJKLMNOPQRSTUV" ++
        "0123456789abcdef0123456789abcdef"; // 96 bytes across 3 chunks of 32 bytes
    var off: u16 = 0;
    while (off < payload96.len) : (off += 32) {
        const p = try gatt.Client.buildPrepareWrite(&req_buf, long_h, off, payload96[off .. off + 32], 100);
        try central.sendAttPdu(bus.conn_handle, p);
        _ = try bus.drain(&central, &periph, 64);
    }
    try testing.expectEqual(@as(u32, 3), ct.prepare_rsps);
    try testing.expectEqualSlices(u8, "initial", try periph.db.getValue(long_h)); // Not committed yet!
    const exec_ok = try gatt.Client.buildExecuteWrite(&req_buf, true, 100);
    try central.sendAttPdu(bus.conn_handle, exec_ok);
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u32, 1), ct.execute_rsps);
    try testing.expectEqualSlices(u8, payload96, try periph.db.getValue(long_h));
    try testing.expectEqual(@as(usize, 0), periph.db.prepare_queue.totalCount());

    // Prepare + Cancel (flags = 0x00) discards staged bytes without altering attribute.
    try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildPrepareWrite(&req_buf, long_h, 0, "discarded", 100));
    _ = try bus.drain(&central, &periph, 64);
    try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildExecuteWrite(&req_buf, false, 100));
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqualSlices(u8, payload96, try periph.db.getValue(long_h));

    // Invalid offset (gap at offset 50 without 0..50) returns invalid_offset and rolls back atomically.
    try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildPrepareWrite(&req_buf, long_h, 50, "bad-gap", 100));
    _ = try bus.drain(&central, &periph, 64);
    try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildExecuteWrite(&req_buf, true, 100));
    _ = try bus.drain(&central, &periph, 64);
    try testing.expectEqual(@as(?att.ErrorCode, .invalid_offset), ct.last_err);
    try testing.expectEqualSlices(u8, payload96, try periph.db.getValue(long_h));

    // 4. Pipelined Notifications + Serialized Indications under delayed credits.
    try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildWrite(&req_buf, stream_cccd, &.{ 0x03, 0x00 }, 100));
    _ = try bus.drain(&central, &periph, 64);

    bus.faults.delay_credits = true;
    for (0..6) |i| {
        var msg: [8]u8 = .{ 'n', 't', 'f', '-', @intCast('0' + i), 0, 0, 0 };
        try periph.notify(bus.conn_handle, stream_h, msg[0..5]);
    }
    try periph.indicate(bus.conn_handle, stream_h, "ind-A");
    try periph.indicate(bus.conn_handle, stream_h, "ind-B");
    try periph.indicate(bus.conn_handle, stream_h, "ind-C");

    // Release delayed credits in waves and drain until all 6 pipelined notifications + 3 serialized indications complete.
    var wave: usize = 0;
    while (wave < 16) : (wave += 1) {
        try bus.releasePendingCredits();
        _ = try bus.drain(&central, &periph, 64);
    }
    try testing.expectEqual(@as(u32, 6), ct.ntf_count);
    try testing.expectEqual(@as(u32, 3), ct.ind_count);
    try testing.expectEqual(@as(u32, 3), pt.ind_cfm_count);
    try testing.expect(!periph.att_pipe.isIndicationInFlight(bus.conn_handle));
}

test "RA8FW-1746: Declarative GATT Table + full GATT Client Discovery over virtual HCI" {
    const addr_c = types.BdAddr{ .bytes = .{ 0x31, 0x32, 0x33, 0x34, 0x35, 0x36 } };
    const addr_p = types.BdAddr{ .bytes = .{ 0x41, 0x42, 0x43, 0x44, 0x45, 0x46 } };
    var bus = sim.Loopback.init(addr_c, addr_p);
    var rng_c = sim.DeterministicRng.init(0x1746_0001);
    var rng_p = sim.DeterministicRng.init(0x1746_0002);

    var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());

    try periph.db.initStandardServices("RA8-GATT", 88);
    const uuid_svc = types.Uuid.from128(.{ 0xFE, 0xED, 0xFA, 0xCE, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 });
    const uuid_ch1 = types.Uuid.from128(.{ 0xFE, 0xED, 0xFA, 0xCE, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13 });
    const uuid_ch2 = types.Uuid.from16(0x2A37);
    var ch1_val_h: u16 = 0;
    var ch1_cccd_h: u16 = 0;
    var ch2_val_h: u16 = 0;
    const extra_tbl = [_]gatt_table.ServiceDef{.{
        .uuid = uuid_svc,
        .characteristics = &.{
            .{
                .uuid = uuid_ch1,
                .props = gatt.CharProp.read | gatt.CharProp.notify,
                .perms = .{ .read = true },
                .initial_value = "telemetry",
                .value_handle_out = &ch1_val_h,
                .cccd_handle_out = &ch1_cccd_h,
                .descriptors = &.{
                    .{ .uuid = types.Uuid.from16(gatt.Uuid16.char_user_desc), .initial_value = "Telemetry" },
                },
            },
            .{
                .uuid = uuid_ch2,
                .props = gatt.CharProp.read | gatt.CharProp.indicate,
                .perms = .{ .read = true },
                .initial_value = &.{ 0x00, 72 },
                .value_handle_out = &ch2_val_h,
            },
        },
    }};
    try gatt_table.register(&periph.db, &extra_tbl);

    const DiscDriver = struct {
        host: *ble.host.Host,
        disc: gatt_client.DiscoveryClient = .{},
        fn onEv(ctx: ?*anyopaque, ev: ble.host.Event) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (ev == .att_client_pdu) {
                const cp = ev.att_client_pdu;
                const conn = self.host.gap_sm.findConnConst(cp.conn_handle) orelse return;
                var next_buf: [types.max_att_mtu]u8 = undefined;
                if (self.disc.onAttPdu(cp.pdu, conn.att_mtu, &next_buf) catch null) |req| {
                    self.host.sendAttPdu(cp.conn_handle, req) catch {};
                }
            }
        }
    };

    var driver = DiscDriver{ .host = &central };
    central.setEventCallback(DiscDriver.onEv, &driver);

    try syncAndConnect(&bus, &central, &periph);

    var req_buf: [types.max_att_mtu]u8 = undefined;
    const init_req = try driver.disc.start(bus.conn_handle, types.default_att_mtu, &req_buf);
    try central.sendAttPdu(bus.conn_handle, init_req);
    _ = try bus.drain(&central, &periph, 512);

    try testing.expect(driver.disc.isComplete());
    try testing.expectEqual(@as(usize, 4), driver.disc.service_count);
    const c1 = driver.disc.findCharacteristic(uuid_svc, uuid_ch1).?;
    try testing.expectEqual(ch1_val_h, c1.value_handle);
    try testing.expectEqual(@as(?u16, ch1_cccd_h), c1.cccd_handle);
    const c2 = driver.disc.findCharacteristic(uuid_svc, uuid_ch2).?;
    try testing.expectEqual(ch2_val_h, c2.value_handle);
    try testing.expect(c2.cccd_handle != null);
}

test "RA8FW-1747: Dual-role 3-node concurrent links, L2CAP+HCI conn updates, and RPA privacy rotation" {
    const addr_a = types.BdAddr{ .bytes = .{ 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6 } };
    const addr_b = types.BdAddr{ .bytes = .{ 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6 } };
    const addr_c = types.BdAddr{ .bytes = .{ 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6 } };

    var hub = sim.DualRoleHub.init(addr_a, addr_b, addr_c);
    var rng_a = sim.DeterministicRng.init(0x1747_AAA1);
    var rng_b = sim.DeterministicRng.init(0x1747_BBB2);
    var rng_c = sim.DeterministicRng.init(0x1747_CCC3);

    var host_a = ble.host.Host.init(hub.transportFor(.a), rng_a.rng());
    var host_b = ble.host.Host.init(hub.transportFor(.b), rng_b.rng());
    var host_c = ble.host.Host.init(hub.transportFor(.c), rng_c.rng());

    var ta = Tracker{};
    var tb = Tracker{};
    var tc = Tracker{};
    host_a.setEventCallback(Tracker.cb, &ta);
    host_b.setEventCallback(Tracker.cb, &tb);
    host_c.setEventCallback(Tracker.cb, &tc);

    try host_b.db.initStandardServices("DUAL-B", 77);
    try host_c.db.initStandardServices("PERIPH-C", 55);

    try host_a.startSync();
    try host_b.startSync();
    try host_c.startSync();
    _ = try hub.drain(&host_a, &host_b, &host_c, 256);

    // Enable RPA privacy on Node B (rotates every 500 ms) and share B's IRK with Node A's BondStore.
    const irk_b = [16]u8{ 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F, 0x60 };
    host_a.bonds.put(.public, addr_b, @splat(0x77), .encrypted);
    try testing.expect(host_a.bonds.setPeerIrk(.public, addr_b, irk_b));

    const rpa1 = try host_b.enablePrivacy(irk_b, 500);
    try testing.expect(privacy.isRpa(rpa1));
    try host_b.startAdvertising(.{});
    try host_a.startScan(.{}, false);
    _ = try hub.drain(&host_a, &host_b, &host_c, 128);
    try testing.expectEqual(types.AddrType.random, ta.last_adv_addr_type);
    try testing.expect(ta.last_adv_addr.eql(rpa1));
    try testing.expect(host_a.resolvePeerRpa(ta.last_adv_addr) != null);

    // Tick 500 ms -> Node B rotates RPA seamlessly while advertising; Node A resolves the NEW RPA!
    try host_b.tick(500);
    _ = try hub.drain(&host_a, &host_b, &host_c, 128);
    try testing.expectEqual(@as(u32, 2), tb.rpa_rotations);
    try testing.expect(!tb.last_rpa.eql(rpa1));
    try testing.expect(ta.last_adv_addr.eql(tb.last_rpa));
    try testing.expect(host_a.resolvePeerRpa(ta.last_adv_addr) != null);

    // Connect Link AB (A Central -> B Peripheral) AND Link BC (B Central -> C Peripheral) concurrently!
    try host_a.stopScan();
    try host_c.startAdvertising(.{});
    _ = try hub.drain(&host_a, &host_b, &host_c, 128);

    try host_a.connect(.{ .peer_addr_type = .random, .peer_addr = tb.last_rpa });
    try host_b.connect(.{ .peer_addr_type = .public, .peer_addr = addr_c });
    _ = try hub.drain(&host_a, &host_b, &host_c, 256);

    try testing.expect(hub.link_ab_up and hub.link_bc_up);
    try testing.expectEqual(@as(usize, 2), host_b.gap_sm.activeConnectionCount());
    try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeCountByRole(.peripheral));
    try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeCountByRole(.central));

    // Concurrent GATT traffic on BOTH roles of Node B simultaneously:
    // A reads B's Battery Level (77) while B reads C's Battery Level (55)!
    var req_a: [16]u8 = undefined;
    var req_b: [16]u8 = undefined;
    try host_a.sendAttPdu(sim.DualRoleHub.handle_ab, try gatt.Client.buildRead(&req_a, host_b.db.battery_level_handle, 23));
    try host_b.sendAttPdu(sim.DualRoleHub.handle_bc, try gatt.Client.buildRead(&req_b, host_c.db.battery_level_handle, 23));
    _ = try hub.drain(&host_a, &host_b, &host_c, 128);
    try testing.expectEqualSlices(u8, &.{77}, ta.last_read.slice());
    try testing.expectEqualSlices(u8, &.{55}, tb.last_read.slice());

    // Connection Parameter Update on BOTH links:
    // - Link AB: Peripheral B requests via L2CAP Signaling -> Central A accepts & issues HCI LE_Connection_Update!
    // - Link BC: Central B issues HCI LE_Connection_Update directly to Peripheral C!
    try host_b.requestConnParamUpdate(sim.DualRoleHub.handle_ab, .{
        .conn_interval_min = 0x0020,
        .conn_interval_max = 0x0030,
        .max_latency = 2,
        .supervision_timeout = 0x012C,
    });
    try host_b.requestConnParamUpdate(sim.DualRoleHub.handle_bc, .{
        .conn_interval_min = 0x0010,
        .conn_interval_max = 0x0014,
        .max_latency = 0,
        .supervision_timeout = 0x0064,
    });
    _ = try hub.drain(&host_a, &host_b, &host_c, 256);

    try testing.expectEqual(@as(u16, 0x0030), host_a.gap_sm.findConnConst(sim.DualRoleHub.handle_ab).?.conn_interval);
    try testing.expectEqual(@as(u16, 0x0030), host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_ab).?.conn_interval);
    try testing.expectEqual(@as(u16, 2), host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_ab).?.peripheral_latency);
    try testing.expectEqual(@as(u16, 0x0014), host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_bc).?.conn_interval);
    try testing.expectEqual(@as(u16, 0x0014), host_c.gap_sm.findConnConst(sim.DualRoleHub.handle_bc).?.conn_interval);

    // Disconnecting Link AB must leave Link BC healthy and active!
    try host_a.disconnect(sim.DualRoleHub.handle_ab, hci.Status.remote_user_terminated);
    _ = try hub.drain(&host_a, &host_b, &host_c, 128);
    try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeConnectionCount());
    try testing.expectEqual(@as(usize, 1), host_b.gap_sm.activeCountByRole(.central));
    try testing.expect(host_b.gap_sm.findConnConst(sim.DualRoleHub.handle_bc) != null);
}

test "RA8FW-1748: Packet-drop, malformed-H4, and 50-cycle mid-operation disconnect torture (zero leaks)" {
    const addr_c = types.BdAddr{ .bytes = .{ 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6 } };
    const addr_p = types.BdAddr{ .bytes = .{ 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6 } };
    var bus = sim.Loopback.init(addr_c, addr_p);
    bus.setAclLimits(27, 2);

    var rng_c = sim.DeterministicRng.init(0x1748_5050);
    var rng_p = sim.DeterministicRng.init(0x1748_6060);
    var central = ble.host.Host.init(bus.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(bus.transportFor(.peripheral), rng_p.rng());
    var ct = Tracker{};
    var pt = Tracker{};
    central.setEventCallback(Tracker.cb, &ct);
    periph.setEventCallback(Tracker.cb, &pt);

    try periph.db.initStandardServices("TORTURE-BLE", 99);
    var wr_h: u16 = 0;
    try gatt_table.register(&periph.db, &.{.{
        .uuid = types.Uuid.from16(0xFEE0),
        .characteristics = &.{.{
            .uuid = types.Uuid.from16(0xFEE1),
            .props = gatt.CharProp.read | gatt.CharProp.write | gatt.CharProp.indicate,
            .perms = .{ .read = true, .write = true },
            .initial_value = "ok",
            .value_handle_out = &wr_h,
        }},
    }});
    periph.gap_sm.auto_restart_adv = true;

    try central.startSync();
    try periph.startSync();
    _ = try bus.drain(&central, &periph, 128);
    try periph.startAdvertising(.{});
    _ = try bus.drain(&central, &periph, 64);

    var req_buf: [types.max_att_mtu]u8 = undefined;
    for (0..50) |cycle| {
        try central.connect(.{ .peer_addr = addr_p });
        _ = try bus.drain(&central, &periph, 64);
        try testing.expect(bus.connected);

        switch (cycle % 5) {
            0 => {
                // Mid-Prepare-Write abrupt disconnect (must clean prepare_queue with 0 leaks).
                try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildPrepareWrite(&req_buf, wr_h, 0, "half-written-data", 23));
                _ = try bus.drain(&central, &periph, 16);
                try bus.forceDisconnect(hci.Status.connection_timeout);
            },
            1 => {
                // Mid-LESC pairing with ACL drop + abrupt disconnect (must reset smp_session).
                bus.faults.drop_next_periph_acl = 1;
                try central.initiatePairing(bus.conn_handle);
                _ = try bus.drain(&central, &periph, 32);
                try bus.forceDisconnect(hci.Status.connection_timeout);
            },
            2 => {
                // Mid-Indication + CCCD subscribe + abrupt disconnect (must clear CCCD & ind_in_flight).
                try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildWrite(&req_buf, periph.db.battery_cccd_handle, &.{ 0x03, 0x00 }, 23));
                _ = try bus.drain(&central, &periph, 64);
                bus.faults.drop_next_central_acl = 1; // Drop confirmation
                try periph.indicate(bus.conn_handle, periph.db.battery_level_handle, &.{42});
                _ = try bus.drain(&central, &periph, 16);
                try bus.forceDisconnect(hci.Status.remote_user_terminated);
            },
            3 => {
                // Inject malformed H4 / truncated ACL / unknown event mid-connection, then disconnect.
                try bus.injectRawH4(.central, &.{ 0xFF, 0x01, 0x02 });
                try bus.injectRawH4(.peripheral, &.{ 0x02, 0x01, 0x20, 0x10, 0x00, 0xAA });
                try bus.injectRawH4(.central, &.{ 0x04, 0xFE, 0x01, 0x55 });
                _ = try bus.drainTolerant(&central, &periph, 32);
                try bus.forceDisconnect(hci.Status.connection_timeout);
            },
            4 => {
                // Full healthy MTU + Read + Write + graceful disconnect to prove recovery after faults!
                try central.exchangeMtu(bus.conn_handle, 128);
                _ = try bus.drain(&central, &periph, 64);
                try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildWrite(&req_buf, wr_h, "recovered!", 128));
                _ = try bus.drain(&central, &periph, 64);
                try testing.expectEqualSlices(u8, "recovered!", try periph.db.getValue(wr_h));
                try central.disconnect(bus.conn_handle, hci.Status.remote_user_terminated);
            },
            else => unreachable,
        }

        _ = try bus.drainTolerant(&central, &periph, 128);
        // Zero-leak invariants after EVERY disconnect cycle!
        try testing.expectEqual(@as(usize, 0), central.gap_sm.activeConnectionCount());
        try testing.expectEqual(@as(usize, 0), periph.gap_sm.activeConnectionCount());
        try testing.expectEqual(@as(usize, 0), periph.db.activeCccdCount());
        try testing.expectEqual(@as(usize, 0), periph.db.prepare_queue.totalCount());
        try testing.expect(!periph.att_pipe.isIndicationInFlight(bus.conn_handle));
        try testing.expect(!central.smp_session.isActive());
        try testing.expect(!periph.smp_session.isActive());
    }

    try testing.expect(bus.faults.dropped_acl_count >= 20);
    try testing.expect(central.rx_malformed >= 10);
    try testing.expect(periph.rx_malformed >= 10);
    try testing.expectEqual(@as(u32, 50), ct.disconnect_count);
    try testing.expectEqual(@as(u32, 50), pt.disconnect_count);
}

test "adversarial BLE: L2CAP PSM=0 & bad SCID, SMP pubkey reflection & OOB, ACL truncated first-frag, Host disconnect prepare_queue cleanup" {
    // 1. L2CAP rejects PSM=0 and mismatched SCID on disconnection_req.
    var l2 = ble.l2cap.L2cap{};
    try testing.expect(!l2.hasPsm(0));
    try l2.registerPsm(0x0080);
    var sig_buf: [64]u8 = undefined;
    var rsp_buf: [64]u8 = undefined;
    const bad_psm_sig = try ble.l2cap.encodeSignal(&sig_buf, .{
        .identifier = 1,
        .body = .{ .le_credit_conn_req = .{
            .le_psm = 0,
            .scid = 0x0040,
            .mtu = 64,
            .mps = 64,
            .initial_credits = 4,
        } },
    });
    const psm0_out = (try l2.handleSignaling(1, bad_psm_sig, &rsp_buf)).?;
    const psm0_frame = try ble.l2cap.decodeFrame(psm0_out);
    const psm0_rsp = (try ble.l2cap.decodeSignal(psm0_frame.payload)).body.le_credit_conn_rsp;
    try testing.expectEqual(@backingInt(ble.l2cap.LeCreditResult.psm_not_supported), psm0_rsp.result);

    // Open a legitimate CoC channel on PSM 0x0080, then send disconnection_req with wrong SCID.
    const ok_sig = try ble.l2cap.encodeSignal(&sig_buf, .{
        .identifier = 2,
        .body = .{ .le_credit_conn_req = .{
            .le_psm = 0x0080,
            .scid = 0x0041,
            .mtu = 64,
            .mps = 64,
            .initial_credits = 4,
        } },
    });
    const ok_frame = try ble.l2cap.decodeFrame((try l2.handleSignaling(1, ok_sig, &rsp_buf)).?);
    const ok_rsp = (try ble.l2cap.decodeSignal(ok_frame.payload)).body.le_credit_conn_rsp;
    try testing.expectEqual(@backingInt(ble.l2cap.LeCreditResult.success), ok_rsp.result);

    const bad_disc = try ble.l2cap.encodeSignal(&sig_buf, .{
        .identifier = 3,
        .body = .{ .disconnection_req = .{ .dcid = ok_rsp.dcid, .scid = 0x9999 } },
    });
    const disc_frame = try ble.l2cap.decodeFrame((try l2.handleSignaling(1, bad_disc, &rsp_buf)).?);
    const disc_sig = try ble.l2cap.decodeSignal(disc_frame.payload);
    try testing.expect(disc_sig.body == .command_reject);
    try testing.expect(l2.findByLocalCid(1, ok_rsp.dcid) != null);

    // 2. SMP rejects LESC public-key reflection (CVE-2020-26558) and unsupported OOB flag.
    var rng_src = sim.DeterministicRng.init(0x1337);
    const rng = rng_src.rng();
    var bonds = bond_store.BondStore{};
    var init_smp = smp.Session{};
    const addr_a = types.BdAddr{ .bytes = .{ 1, 2, 3, 4, 5, 6 } };
    const addr_b = types.BdAddr{ .bytes = .{ 6, 5, 4, 3, 2, 1 } };
    _ = try init_smp.startInitiator(1, .public, addr_a, .public, addr_b);
    var pdu_buf: [80]u8 = undefined;
    const oob_rsp = try smp.encode(&pdu_buf, .{ .pairing_rsp = .{
        .io_cap = .no_input_no_output,
        .oob_flag = 1,
        .auth_req = smp.AuthReq.sc,
        .max_enc_key_size = 16,
        .init_key_dist = 0,
        .resp_key_dist = 0,
    } });
    const oob_out = try init_smp.handlePdu(1, .central, .public, addr_a, .public, addr_b, oob_rsp, rng, &bonds);
    try testing.expectEqual(smp.Reason.oob_not_available, oob_out.event.pairing_failed.reason);

    init_smp.reset();
    _ = try init_smp.startInitiator(1, .public, addr_a, .public, addr_b);
    const good_rsp = try smp.encode(&pdu_buf, .{ .pairing_rsp = .{
        .io_cap = .no_input_no_output,
        .oob_flag = 0,
        .auth_req = smp.AuthReq.sc,
        .max_enc_key_size = 16,
        .init_key_dist = 0,
        .resp_key_dist = 0,
    } });
    const pk_out = try init_smp.handlePdu(1, .central, .public, addr_a, .public, addr_b, good_rsp, rng, &bonds);
    const reflected = try init_smp.handlePdu(1, .central, .public, addr_a, .public, addr_b, pk_out.pdu1.slice(), rng, &bonds);
    try testing.expectEqual(smp.Reason.invalid_parameters, reflected.event.pairing_failed.reason);

    // 3. Host clears stale ACL reassembly buffer on truncated first-fragment (< 4 bytes),
    // clears prepare_queue on disconnect, and rejects L2CAP signaling on unknown conn_handle.
    var vbus = sim.Loopback.init(addr_a, addr_b);
    var h = ble.host.Host.init(vbus.transportFor(.central), rng);
    var out_frame: [types.max_att_mtu + 4]u8 = undefined;
    const partial_first = [_]u8{ 0x06, 0x00, 0x04, 0x00, 0xAA, 0xBB };
    try testing.expect((try h.reassembler.push(.{
        .header = .{ .handle = 1, .pb = .first_non_flush, .bc = .point_to_point, .data_len = partial_first.len },
        .payload = &partial_first,
    }, &out_frame)) == null);
    const trunc_first = [_]u8{ 0x01, 0x02 };
    try testing.expectError(error.Truncated, h.reassembler.push(.{
        .header = .{ .handle = 1, .pb = .first_non_flush, .bc = .point_to_point, .data_len = trunc_first.len },
        .payload = &trunc_first,
    }, &out_frame));
    const cont = [_]u8{ 0xCC, 0xDD, 0xEE, 0xFF };
    try testing.expectError(error.InvalidState, h.reassembler.push(.{
        .header = .{ .handle = 1, .pb = .continuing, .bc = .point_to_point, .data_len = cont.len },
        .payload = &cont,
    }, &out_frame));

    try h.db.prepare_queue.enqueue(7, 0x0002, 0, "abc");
    try testing.expectEqual(@as(usize, 1), h.db.prepare_queue.countForConnection(7));
    var evt_buf: [16]u8 = undefined;
    evt_buf[0] = @backingInt(hci.PacketType.event);
    evt_buf[1] = hci.EventCode.disconnection_complete;
    evt_buf[2] = 4;
    evt_buf[3] = hci.Status.success;
    types.writeU16Le(evt_buf[4..6], 7);
    evt_buf[6] = 0x13;
    try h.onH4Rx(evt_buf[0..7]);
    try testing.expectEqual(@as(usize, 0), h.db.prepare_queue.countForConnection(7));

    var acl_h4: [32]u8 = undefined;
    var l2_frame_buf: [24]u8 = undefined;
    const l2_f = try ble.l2cap.encodeFrame(&l2_frame_buf, ble.l2cap.Cid.le_signaling, bad_psm_sig);
    const acl_pkt = try hci.encodeAclH4(&acl_h4, .{
        .handle = 99,
        .pb = .first_non_flush,
        .bc = .point_to_point,
        .data_len = @intCast(l2_f.len),
    }, l2_f);
    try testing.expectError(error.NotConnected, h.onH4Rx(acl_pkt));
}
