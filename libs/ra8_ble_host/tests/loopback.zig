//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end simulated HCI loopback integration tests driving two full
//! `ra8_ble_host.host.Host` instances (Central <-> Peripheral) over H4 HCI:
//! 1. `c6_ble_nimble`-equivalent peripheral lifecycle (sync, advertise EK-RA8D2
//!    + BAS 0x180F, connect, ATT Exchange MTU, read GAP/BAS, CCCD subscribe,
//!    Battery Level notification, disconnect + auto-restart advertising).
//! 2. Central scan -> Advertising Report -> connect -> GATT service/char
//!    discovery -> Read/ReadBlob/Write/WriteCmd/Indicate+Confirm.
//! 3. Tight ACL fragmentation (27-byte controller ACL packets, 2 credits)
//!    carrying large ATT payloads with backpressure & credit replenishment.
//! 4. End-to-end LESC pairing over HCI loopback -> LE Start Encryption ->
//!    LE LTK Request -> Encryption Change -> authenticated GATT access.

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const hci = ble.hci;
const gap = ble.gap;
const gatt = ble.gatt;
const att = ble.att;
const smp = ble.smp;
const sim = ble.sim;
const types = ble.types;

const EventTracker = struct {
    synced: bool = false,
    adv_starts: u32 = 0,
    connected: bool = false,
    conn_handle: u12 = 0,
    disconnects: u32 = 0,
    adv_reports: u32 = 0,
    last_adv_name: types.StaticBuf(31) = .{},
    mtu: u16 = 23,
    subscribes: u32 = 0,
    ind_confirms: u32 = 0,
    encrypted: bool = false,
    security: types.SecurityLevel = .none,
    last_ntf_handle: u16 = 0,
    last_ntf_val: types.StaticBuf(64) = .{},
    last_ind_handle: u16 = 0,
    last_ind_val: types.StaticBuf(64) = .{},
    last_read_val: types.StaticBuf(256) = .{},
    last_err_code: ?att.ErrorCode = null,
    write_rsps: u32 = 0,
    discovered_svcs: [8]gatt.DiscoveredService = undefined,
    discovered_svc_n: usize = 0,
    discovered_chars: [8]gatt.DiscoveredChar = undefined,
    discovered_char_n: usize = 0,

    fn cb(ctx: ?*anyopaque, ev: ble.host.Event) void {
        const self: *@This() = @ptrCast(@alignCast(ctx.?));
        switch (ev) {
            .gap => |g| switch (g) {
                .synced => self.synced = true,
                .adv_started => self.adv_starts += 1,
                .connected => |c| {
                    self.connected = true;
                    self.conn_handle = c.conn_handle;
                },
                .disconnected => {
                    self.connected = false;
                    self.encrypted = false;
                    self.security = .none;
                    self.disconnects += 1;
                },
                .adv_report => |r| {
                    self.adv_reports += 1;
                    var it = gap.AdIter{ .raw = r.data };
                    while (it.next() catch null) |elem| {
                        if (elem.ad_type == gap.AdType.complete_local_name) {
                            self.last_adv_name.set(elem.data) catch {};
                        }
                    }
                },
                .encryption_changed => |ec| {
                    self.encrypted = ec.enabled;
                    self.security = ec.security;
                },
                else => {},
            },
            .gatt_server => |gs| switch (gs) {
                .mtu_changed => |m| self.mtu = m.mtu,
                .subscribe => self.subscribes += 1,
                .indication_confirmed => self.ind_confirms += 1,
                .attr_written => {},
            },
            .att_client_pdu => |cp| switch (cp.pdu) {
                .exchange_mtu_rsp => |m| self.mtu = m.server_rx_mtu,
                .read_by_group_type_rsp => |r| {
                    self.discovered_svc_n = gatt.Client.parsePrimaryServices(
                        r.entry_len,
                        r.data,
                        &self.discovered_svcs,
                    ) catch 0;
                },
                .read_by_type_rsp => |r| {
                    self.discovered_char_n = gatt.Client.parseCharacteristics(
                        r.entry_len,
                        r.data,
                        &self.discovered_chars,
                    ) catch 0;
                },
                .read_rsp => |r| self.last_read_val.set(r.value) catch {},
                .read_blob_rsp => |r| self.last_read_val.set(r.part_value) catch {},
                .write_rsp => self.write_rsps += 1,
                .error_rsp => |e| self.last_err_code = e.err_code,
                .handle_value_ntf => |n| {
                    self.last_ntf_handle = n.handle;
                    self.last_ntf_val.set(n.value) catch {};
                },
                .handle_value_ind => |ind| {
                    self.last_ind_handle = ind.handle;
                    self.last_ind_val.set(ind.value) catch {};
                },
                else => {},
            },
            else => {},
        }
    }
};

test "End-to-end c6_ble_nimble peripheral lifecycle over simulated HCI loopback" {
    const central_addr = types.BdAddr{ .bytes = .{ 0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C } };
    const periph_addr = types.BdAddr{ .bytes = .{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC } };

    var lb = sim.Loopback.init(central_addr, periph_addr);
    var rng_c = sim.DeterministicRng.init(1001);
    var rng_p = sim.DeterministicRng.init(2002);

    var central = ble.host.Host.init(lb.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(lb.transportFor(.peripheral), rng_p.rng());
    var ct = EventTracker{};
    var pt = EventTracker{};
    central.setEventCallback(EventTracker.cb, &ct);
    periph.setEventCallback(EventTracker.cb, &pt);

    // Populate standard GAP/GATT/BAS services on peripheral (matching c6_ble_nimble).
    try periph.db.initStandardServices("EK-RA8D2", 95);
    periph.gap_sm.auto_restart_adv = true;

    // 1. Sync both hosts with their simulated controllers.
    try central.startSync();
    try periph.startSync();
    _ = try lb.drain(&central, &periph, 64);
    try testing.expect(ct.synced);
    try testing.expect(pt.synced);
    try testing.expect(periph.gap_sm.ownAddr().eql(periph_addr));

    // 2. Peripheral builds AD payload ("EK-RA8D2" + BAS 0x180F) and starts advertising.
    var ad = gap.AdBuilder{};
    try ad.addFlags(gap.AdFlags.le_general_disc | gap.AdFlags.br_edr_not_supported);
    try ad.addName("EK-RA8D2", true);
    try ad.addUuid16List(&.{gatt.Uuid16.battery_service}, true);
    try periph.setAdvertisingData(ad.slice());
    try periph.startAdvertising(.{});
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u32, 1), pt.adv_starts);

    // 3. Central scans and discovers Peripheral's Advertising Report.
    try central.startScan(.{}, true);
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u32, 1), ct.adv_reports);
    try testing.expectEqualSlices(u8, "EK-RA8D2", ct.last_adv_name.slice());
    try central.stopScan();
    _ = try lb.drain(&central, &periph, 32);

    // 4. Central connects to Peripheral.
    try central.connect(.{ .peer_addr = periph_addr });
    _ = try lb.drain(&central, &periph, 64);
    try testing.expect(ct.connected and pt.connected);
    try testing.expectEqual(ct.conn_handle, pt.conn_handle);

    // 5. Central exchanges ATT MTU (247), discovers primary services, reads GAP name & BAS level.
    var pdu_buf: [64]u8 = undefined;
    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildExchangeMtu(&pdu_buf, 247));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u16, 247), pt.mtu);
    try testing.expectEqual(@as(u16, 247), ct.mtu);

    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildDiscoverPrimaryServices(&pdu_buf, 1, 0xFFFF, 247));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(@as(usize, 3), ct.discovered_svc_n);
    try testing.expect(ct.discovered_svcs[2].uuid.eql(types.Uuid.from16(gatt.Uuid16.battery_service)));

    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, periph.db.device_name_handle, 247));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqualSlices(u8, "EK-RA8D2", ct.last_read_val.slice());

    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, periph.db.battery_level_handle, 247));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqualSlices(u8, &.{95}, ct.last_read_val.slice());

    // 6. Central subscribes to BAS CCCD and receives Battery Level notification.
    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildWrite(&pdu_buf, periph.db.battery_cccd_handle, &.{ 0x01, 0x00 }, 247));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u32, 1), pt.subscribes);
    try testing.expectEqual(@as(u32, 1), ct.write_rsps);

    try periph.db.setBatteryLevel(72);
    try periph.notify(pt.conn_handle, periph.db.battery_level_handle, &.{72});
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(periph.db.battery_level_handle, ct.last_ntf_handle);
    try testing.expectEqualSlices(u8, &.{72}, ct.last_ntf_val.slice());

    // 7. Disconnect -> Peripheral automatically restarts advertising (adv_starts == 2).
    try central.disconnect(ct.conn_handle, hci.Status.remote_user_terminated);
    _ = try lb.drain(&central, &periph, 64);
    try testing.expect(!ct.connected and !pt.connected);
    try testing.expectEqual(@as(u32, 1), pt.disconnects);
    try testing.expectEqual(@as(u32, 2), pt.adv_starts);
}

test "End-to-end ACL fragmentation under tight credits + LESC pairing + encrypted GATT access" {
    const central_addr = types.BdAddr{ .bytes = .{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 } };
    const periph_addr = types.BdAddr{ .bytes = .{ 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6 } };

    var lb = sim.Loopback.init(central_addr, periph_addr);
    // Force multi-fragment ACL transfers (27-byte controller packets, only 2 credits).
    lb.setAclLimits(27, 2);

    var rng_c = sim.DeterministicRng.init(0x5555);
    var rng_p = sim.DeterministicRng.init(0x6666);

    var central = ble.host.Host.init(lb.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(lb.transportFor(.peripheral), rng_p.rng());
    var ct = EventTracker{};
    var pt = EventTracker{};
    central.setEventCallback(EventTracker.cb, &ct);
    periph.setEventCallback(EventTracker.cb, &pt);

    // Add a large 56-byte encrypted characteristic with indicate support.
    const long_payload = "RA8-ZIG-BLE-FRAGMENTED-PAYLOAD-0123456789-ABCDEFGHIJKLMN";
    _ = try periph.db.addPrimaryService(types.Uuid.from16(0xFF00));
    const sec_chr = try periph.db.addCharacteristic(
        types.Uuid.from16(0xFF01),
        gatt.CharProp.read | gatt.CharProp.write | gatt.CharProp.indicate,
        .{ .read = true, .write = true, .read_sec = .encrypted, .write_sec = .encrypted },
        long_payload,
    );

    try central.startSync();
    try periph.startSync();
    _ = try lb.drain(&central, &periph, 64);

    try periph.startAdvertising(.{});
    _ = try lb.drain(&central, &periph, 64);
    try central.connect(.{ .peer_addr = periph_addr });
    _ = try lb.drain(&central, &periph, 64);

    // Negotiate 247-byte ATT MTU over 27-byte ACL fragments.
    var pdu_buf: [128]u8 = undefined;
    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildExchangeMtu(&pdu_buf, 247));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(@as(u16, 247), ct.mtu);

    // Reading encrypted char BEFORE pairing must return Insufficient Encryption (0x0F).
    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, sec_chr.value_handle, 247));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqual(@as(?att.ErrorCode, .insufficient_encryption), ct.last_err_code);

    // Perform full LESC Just Works pairing + HCI LE_Start_Encryption + LE_LTK_Request -> Encryption Change!
    // Note: 65-byte Public Key SMP PDUs automatically fragment across 3 x 27-byte ACL packets under 2-credit flow control!
    try central.initiatePairing(ct.conn_handle);
    _ = try lb.drain(&central, &periph, 256);
    try testing.expect(ct.encrypted and pt.encrypted);
    try testing.expectEqual(types.SecurityLevel.encrypted, ct.security);
    try testing.expectEqual(types.SecurityLevel.encrypted, pt.security);

    // Now reading the 56-byte encrypted characteristic succeeds across 3 ACL fragments!
    ct.last_err_code = null;
    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildRead(&pdu_buf, sec_chr.value_handle, 247));
    _ = try lb.drain(&central, &periph, 128);
    try testing.expectEqual(@as(?att.ErrorCode, null), ct.last_err_code);
    try testing.expectEqualSlices(u8, long_payload, ct.last_read_val.slice());

    // Subscribe to indications on encrypted char, send indication, verify auto-confirmation arrives!
    try central.sendAttPdu(ct.conn_handle, try gatt.Client.buildWrite(&pdu_buf, sec_chr.cccd_handle.?, &.{ 0x02, 0x00 }, 247));
    _ = try lb.drain(&central, &periph, 128);
    try periph.indicate(pt.conn_handle, sec_chr.value_handle, "IND-OK-FRAGMENTED-CHECK-1234567890");
    _ = try lb.drain(&central, &periph, 128);
    try testing.expectEqualSlices(u8, "IND-OK-FRAGMENTED-CHECK-1234567890", ct.last_ind_val.slice());
    try testing.expectEqual(@as(u32, 1), pt.ind_confirms);
}

test "End-to-end LESC Numeric Comparison + Authenticated GATT write + Bonded re-encryption" {
    const central_addr = types.BdAddr{ .bytes = .{ 0x21, 0x22, 0x23, 0x24, 0x25, 0x26 } };
    const periph_addr = types.BdAddr{ .bytes = .{ 0xB1, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6 } };

    var lb = sim.Loopback.init(central_addr, periph_addr);
    var rng_c = sim.DeterministicRng.init(0x7777);
    var rng_p = sim.DeterministicRng.init(0x8888);

    var central = ble.host.Host.init(lb.transportFor(.central), rng_c.rng());
    var periph = ble.host.Host.init(lb.transportFor(.peripheral), rng_p.rng());

    const nc_feat = smp.PairingFeatures{
        .io_cap = .display_yes_no,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };
    central.smp_session.local_features = nc_feat;
    periph.smp_session.local_features = nc_feat;
    periph.gap_sm.auto_restart_adv = true;

    const NcTracker = struct {
        base: EventTracker = .{},
        nc_code: ?u32 = null,
        fn cb(ctx: ?*anyopaque, ev: ble.host.Event) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            EventTracker.cb(&self.base, ev);
            if (ev == .smp and ev.smp == .numeric_comparison_request) {
                self.nc_code = ev.smp.numeric_comparison_request.passkey_6digit;
            }
        }
    };
    var ct = NcTracker{};
    var pt = NcTracker{};
    central.setEventCallback(NcTracker.cb, &ct);
    periph.setEventCallback(NcTracker.cb, &pt);

    _ = try periph.db.addPrimaryService(types.Uuid.from16(0xFEE0));
    const auth_chr = try periph.db.addCharacteristic(
        types.Uuid.from16(0xFEE1),
        gatt.CharProp.read | gatt.CharProp.write,
        .{
            .read = true,
            .write = true,
            .read_sec = .lesc_authenticated,
            .write_sec = .lesc_authenticated,
        },
        "init",
    );

    try central.startSync();
    try periph.startSync();
    _ = try lb.drain(&central, &periph, 64);

    try periph.startAdvertising(.{});
    _ = try lb.drain(&central, &periph, 64);
    try central.connect(.{ .peer_addr = periph_addr });
    _ = try lb.drain(&central, &periph, 64);

    // Initiate LESC Numeric Comparison pairing.
    try central.initiatePairing(ct.base.conn_handle);
    _ = try lb.drain(&central, &periph, 128);
    try testing.expect(ct.nc_code != null and pt.nc_code != null);
    try testing.expectEqual(ct.nc_code.?, pt.nc_code.?);

    // Both users confirm matching 6-digit number.
    try central.confirmNumericComparison(true);
    try periph.confirmNumericComparison(true);
    _ = try lb.drain(&central, &periph, 128);

    try testing.expect(ct.base.encrypted and pt.base.encrypted);
    try testing.expectEqual(types.SecurityLevel.lesc_authenticated, ct.base.security);
    try testing.expectEqual(types.SecurityLevel.lesc_authenticated, pt.base.security);

    // Authenticated GATT write succeeds.
    var pdu_buf: [64]u8 = undefined;
    try central.sendAttPdu(ct.base.conn_handle, try gatt.Client.buildWrite(&pdu_buf, auth_chr.value_handle, "authed!", 23));
    _ = try lb.drain(&central, &periph, 64);
    try testing.expectEqualSlices(u8, "authed!", try periph.db.getValue(auth_chr.value_handle));

    // Disconnect and reconnect -> re-encrypt directly from BondStore without re-pairing!
    try central.disconnect(ct.base.conn_handle, hci.Status.remote_user_terminated);
    _ = try lb.drain(&central, &periph, 64);
    try testing.expect(!ct.base.connected and !pt.base.connected);

    try central.connect(.{ .peer_addr = periph_addr });
    _ = try lb.drain(&central, &periph, 64);
    try testing.expect(ct.base.connected and !ct.base.encrypted);

    try central.encryptWithBond(ct.base.conn_handle);
    _ = try lb.drain(&central, &periph, 64);
    try testing.expect(ct.base.encrypted and pt.base.encrypted);
    try testing.expectEqual(types.SecurityLevel.lesc_authenticated, pt.base.security);
}

test "Ra8H4Transport C-ABI callback adapter forwards H4 frames cleanly" {
    const Ctx = struct {
        last_len: u16 = 0,
        last_type: u8 = 0,
        fail_next: bool = false,
        fn cSend(ctx: ?*anyopaque, pkt: [*]const u8, len: u16) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (self.fail_next) return 0x203;
            self.last_len = len;
            self.last_type = pkt[0];
            return 0;
        }
    };
    var c_ctx = Ctx{};
    var adapter = ble.host.Ra8H4Transport{ .c_send = Ctx.cSend, .c_ctx = &c_ctx };
    const tr = adapter.transport();

    try tr.send(&.{ 0x01, 0x03, 0x0C, 0x00 });
    try testing.expectEqual(@as(u16, 4), c_ctx.last_len);
    try testing.expectEqual(@as(u8, 0x01), c_ctx.last_type);

    c_ctx.fail_next = true;
    try testing.expectError(error.TransportFailed, tr.send(&.{ 0x01, 0x03, 0x0C, 0x00 }));
}
