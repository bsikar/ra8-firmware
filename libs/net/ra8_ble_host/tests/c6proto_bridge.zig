//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host/Virtual `ra8_c6proto` ESP-Hosted SPI <-> `ra8_ble_host` HCI Bridge Test
//! Harness (`RA8FW-1749`).
//!
//! Drives TWO full `ra8_ble_host.host.Host` stacks end-to-end across real
//! 1600-byte ESP-Hosted SPI transport frames encoded and verified by
//! `ra8_c6proto.Transport` (`IfType.hci = 4`, H4 indicator in header octet 11,
//! monotonic sequence numbers, and ESP-Hosted 16-bit frame checksums), while
//! interleaving `priv_init`, `sta` Ethernet, `idle` filler, Wi-Fi throttle,
//! and corrupted-checksum SPI transactions.
//!
//! NOTE: Live physical ESP32-C6 on EK-RA8D2 HIL remains PENDING PHYSICAL HARDWARE
//! (see HIL checklist in `libs/net/ra8_ble_host/README.md`).

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const c6 = @import("ra8_c6proto");

const types = ble.types;
const hci = ble.hci;
const gatt = ble.gatt;
const gatt_client = ble.gatt_client;
const smp = ble.smp;
const sim = ble.sim;

const SpiFrameBuf = [c6.Frame.bytes]u8;

/// Virtual bidirectional ESP-Hosted SPI HCI bridge connecting one `ble.host.Host`
/// to a simulated HCI controller over wire-exact `ra8_c6proto.Transport` frames.
const C6ProtoHciBridge = struct {
    /// Host-side ESP-Hosted SPI transport (encodes outbound HCI cmds/ACL, decodes inbound events/ACL).
    host_side: c6.Transport = c6.Transport.init(),
    /// Co-processor (ESP32-C6)-side ESP-Hosted SPI transport (decodes host SPI frames, encodes controller H4).
    c6_side: c6.Transport = c6.Transport.init(),
    /// Underlying virtual controller H4 sink.
    ctrl_transport: types.Transport,
    /// Queue of sealed 1600-byte SPI frames waiting on the C6 -> Host MISO wire.
    miso_queue: types.FixedQueue(SpiFrameBuf, 48) = .{},

    /// Observed non-HCI mux events on the host-side SPI link.
    non_hci_priv_init: u32 = 0,
    non_hci_eth: u32 = 0,
    non_hci_idle: u32 = 0,
    bad_checksum_frames: u32 = 0,
    h4_tx_over_spi: u32 = 0,
    h4_rx_over_spi: u32 = 0,

    pub fn init(ctrl_transport: types.Transport) C6ProtoHciBridge {
        return .{ .ctrl_transport = ctrl_transport };
    }

    /// Returns a `ble.types.Transport` for `ble.host.Host` that encapsulates
    /// every outbound H4 packet in a real 1600-byte `ra8_c6proto` SPI frame,
    /// validates it through `c6_side.processRxFrame`, and forwards to controller.
    pub fn hostTransport(self: *C6ProtoHciBridge) types.Transport {
        return .{
            .ctx = self,
            .send_h4 = sendH4OverSpi,
        };
    }

    fn sendH4OverSpi(ctx: ?*anyopaque, h4_pkt: []const u8) types.BleError!void {
        const self: *C6ProtoHciBridge = @ptrCast(@alignCast(ctx.?));
        if (h4_pkt.len < 2) return error.InvalidLength;

        var mosi_frame: SpiFrameBuf = @splat(0);
        const h4_type = h4_pkt[0];
        const h4_body = h4_pkt[1..];
        const span = self.host_side.prepareHciTx(&mosi_frame, h4_type, h4_body) orelse {
            return error.TransportFailed;
        };
        if (span != @as(usize, c6.Frame.header_bytes) + h4_body.len) {
            return error.TransportFailed;
        }
        self.h4_tx_over_spi +|= 1;

        // C6 co-processor side classifies, verifies checksum, and extracts H4 packet.
        const ev = self.c6_side.processRxFrame(&mosi_frame);
        switch (ev) {
            .hci => |h| {
                var reconstructed: [types.max_h4_packet]u8 = undefined;
                if (1 + h.data.len > reconstructed.len) return error.BufferTooSmall;
                reconstructed[0] = h.pkt_type;
                @memcpy(reconstructed[1 .. 1 + h.data.len], h.data);
                try self.ctrl_transport.send(reconstructed[0 .. 1 + h.data.len]);
            },
            else => return error.TransportFailed,
        }
    }

    /// Encapsulate an outbound controller->host H4 packet into a 1600-byte
    /// ESP-Hosted SPI MISO frame and enqueue for host SPI polling.
    pub fn enqueueControllerH4(self: *C6ProtoHciBridge, h4_pkt: []const u8) types.BleError!void {
        if (h4_pkt.len < 2) return error.InvalidLength;
        var miso: SpiFrameBuf = @splat(0);
        _ = self.c6_side.prepareHciTx(&miso, h4_pkt[0], h4_pkt[1..]) orelse {
            return error.TransportFailed;
        };
        try self.miso_queue.push(miso);
    }

    /// Inject an arbitrary raw 1600-byte SPI frame onto the MISO wire (for mux/fault tests).
    pub fn enqueueRawMisoFrame(self: *C6ProtoHciBridge, frame: SpiFrameBuf) types.BleError!void {
        try self.miso_queue.push(frame);
    }

    /// Clock one MISO SPI transaction into `host_side.processRxFrame` and route
    /// `.hci` payloads to `ble_host.onH4Rx`.
    pub fn pollOnce(self: *C6ProtoHciBridge, ble_host: *ble.host.Host) types.BleError!bool {
        const frame = self.miso_queue.pop() orelse return false;
        switch (self.host_side.processRxFrame(&frame)) {
            .hci => |h| {
                var h4: [types.max_h4_packet]u8 = undefined;
                if (1 + h.data.len > h4.len) return error.BufferTooSmall;
                h4[0] = h.pkt_type;
                @memcpy(h4[1 .. 1 + h.data.len], h.data);
                self.h4_rx_over_spi +|= 1;
                try ble_host.onH4Rx(h4[0 .. 1 + h.data.len]);
            },
            .priv_init => self.non_hci_priv_init +|= 1,
            .ethernet => self.non_hci_eth +|= 1,
            .idle => self.non_hci_idle +|= 1,
            .bad_checksum => self.bad_checksum_frames +|= 1,
            else => {},
        }
        return true;
    }
};

fn drainOverC6Proto(
    bus: *sim.Loopback,
    br_c: *C6ProtoHciBridge,
    br_p: *C6ProtoHciBridge,
    central: *ble.host.Host,
    periph: *ble.host.Host,
    max_steps: usize,
) !usize {
    var steps: usize = 0;
    while (steps < max_steps) {
        var progressed = false;
        while (bus.central.to_host.pop()) |msg| {
            try br_c.enqueueControllerH4(msg.buf.slice());
            progressed = true;
        }
        while (bus.peripheral.to_host.pop()) |msg| {
            try br_p.enqueueControllerH4(msg.buf.slice());
            progressed = true;
        }
        if (try br_c.pollOnce(central)) {
            progressed = true;
            steps += 1;
        }
        if (try br_p.pollOnce(periph)) {
            progressed = true;
            steps += 1;
        }
        if ((try central.pumpTx()) > 0) progressed = true;
        if ((try periph.pumpTx()) > 0) progressed = true;
        if (!progressed) break;
    }
    return steps;
}

test "RA8FW-1749: ESP-Hosted SPI HCI frame wire layout conformance (IfType.hci + octet 11 + checksum)" {
    var tx = c6.Transport.init();
    var rx = c6.Transport.init();
    var cmd_buf: [16]u8 = undefined;
    const reset_h4 = try hci.encodeReset(&cmd_buf);
    try testing.expectEqual(@as(u8, 0x01), reset_h4[0]); // H4 Command indicator

    var spi_buf: SpiFrameBuf = @splat(0);
    const span = tx.prepareHciTx(&spi_buf, reset_h4[0], reset_h4[1..]).?;
    try testing.expectEqual(@as(usize, 12 + 3), span);

    const hdr = c6.Header.decode(spi_buf[0..12]);
    try testing.expectEqual(c6.IfType.hci, hdr.if_type);
    try testing.expectEqual(@as(u8, 0x01), hdr.pkt_type); // H4 indicator in octet 11
    try testing.expectEqual(@as(u16, 3), hdr.len);
    try testing.expectEqual(@as(u16, 12), hdr.offset);
    try testing.expectEqualSlices(u8, reset_h4[1..], spi_buf[12..15]);

    const ev = rx.processRxFrame(&spi_buf);
    try testing.expectEqual(@as(u8, 0x01), ev.hci.pkt_type);
    try testing.expectEqualSlices(u8, reset_h4[1..], ev.hci.data);

    // Bit-flip in payload must trigger bad_checksum.
    spi_buf[13] ^= 0x01;
    try testing.expectEqual(c6.RxEvent.bad_checksum, rx.processRxFrame(&spi_buf));
}

test "RA8FW-1749: Full BLE Host sync, GATT discovery, LESC pairing, and encrypted notify over virtual ra8_c6proto SPI bridge" {
    const addr_c = types.BdAddr{ .bytes = .{ 0xC6, 0x01, 0x02, 0x03, 0x04, 0x05 } };
    const addr_p = types.BdAddr{ .bytes = .{ 0xC6, 0x11, 0x12, 0x13, 0x14, 0x15 } };
    var bus = sim.Loopback.init(addr_c, addr_p);
    var br_c = C6ProtoHciBridge.init(bus.transportFor(.central));
    var br_p = C6ProtoHciBridge.init(bus.transportFor(.peripheral));

    var rng_c = sim.DeterministicRng.init(0x1749_0001);
    var rng_p = sim.DeterministicRng.init(0x1749_0002);
    var central = ble.host.Host.init(br_c.hostTransport(), rng_c.rng());
    var periph = ble.host.Host.init(br_p.hostTransport(), rng_p.rng());

    const StateTracker = struct {
        host: *ble.host.Host,
        encrypted: bool = false,
        ntf_val: u8 = 0,
        nc_val: ?u32 = null,
        disc: gatt_client.DiscoveryClient = .{},
        disc_active: bool = false,

        fn cb(ctx: ?*anyopaque, ev: ble.host.Event) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            switch (ev) {
                .gap => |g| switch (g) {
                    .encryption_changed => |ec| self.encrypted = ec.enabled,
                    else => {},
                },
                .smp => |se| switch (se) {
                    .numeric_comparison_request => |nc| {
                        self.nc_val = nc.passkey_6digit;
                        self.host.confirmNumericComparison(true) catch {};
                    },
                    else => {},
                },
                .att_client_pdu => |cp| {
                    if (cp.pdu == .handle_value_ntf and cp.pdu.handle_value_ntf.value.len > 0) {
                        self.ntf_val = cp.pdu.handle_value_ntf.value[0];
                    } else if (self.disc_active) {
                        const conn = self.host.gap_sm.findConnConst(cp.conn_handle) orelse return;
                        var next_buf: [types.max_att_mtu]u8 = undefined;
                        if (self.disc.onAttPdu(cp.pdu, conn.att_mtu, &next_buf) catch null) |req| {
                            self.host.sendAttPdu(cp.conn_handle, req) catch {};
                        }
                    }
                },
                else => {},
            }
        }
    };

    var tc = StateTracker{ .host = &central };
    var tp = StateTracker{ .host = &periph };
    central.setEventCallback(StateTracker.cb, &tc);
    periph.setEventCallback(StateTracker.cb, &tp);

    central.smp_session.local_features = .{
        .io_cap = .display_yes_no,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };
    periph.smp_session.local_features = .{
        .io_cap = .display_yes_no,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };

    try periph.db.initStandardServices("EK-RA8D2-C6", 91);

    // Interleave realistic ESP32-C6 boot/idle/Wi-Fi/bad-checksum SPI frames alongside BLE HCI traffic!
    var priv_frame: SpiFrameBuf = @splat(0);
    _ = br_p.c6_side.prepareCapsInitTx(&priv_frame, .{ .host_capabilities = 0x05 }).?;
    try br_p.enqueueRawMisoFrame(priv_frame);

    var idle_frame: SpiFrameBuf = @splat(0);
    br_p.c6_side.prepareFillerTx(&idle_frame);
    try br_p.enqueueRawMisoFrame(idle_frame);

    var eth_frame: SpiFrameBuf = @splat(0);
    const dummy_eth = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x08, 0x06 };
    _ = br_p.c6_side.prepareEthTx(&eth_frame, .sta, 0, &dummy_eth, false).?;
    try br_p.enqueueRawMisoFrame(eth_frame);

    // Wi-Fi throttle ON frame + corrupted-checksum frame must NOT stall BLE HCI!
    var throttle_frame: SpiFrameBuf = @splat(0);
    try testing.expect(c6.spi_frame.packFrame(&throttle_frame, .{
        .if_type = .sta,
        .throttle_cmd = .on,
    }, &dummy_eth));
    try br_p.enqueueRawMisoFrame(throttle_frame);

    var bad_frame = eth_frame;
    bad_frame[20] ^= 0xFF;
    try br_p.enqueueRawMisoFrame(bad_frame);

    // 1. Controller sync over ra8_c6proto SPI framing.
    try central.startSync();
    try periph.startSync();
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 256);
    try testing.expect(central.gap_sm.isSynced());
    try testing.expect(periph.gap_sm.isSynced());
    try testing.expect(br_p.host_side.wifi_tx_throttled); // Wi-Fi throttle observed
    try testing.expectEqual(@as(u32, 1), br_p.non_hci_priv_init);
    try testing.expectEqual(@as(u32, 2), br_p.non_hci_eth);
    try testing.expectEqual(@as(u32, 1), br_p.non_hci_idle);
    try testing.expectEqual(@as(u32, 1), br_p.bad_checksum_frames);

    // 2. Advertise -> Connect -> MTU Exchange -> Full GATT Discovery over ra8_c6proto.
    try periph.startAdvertising(.{});
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 64);
    try central.connect(.{ .peer_addr = addr_p });
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 64);

    try central.exchangeMtu(bus.conn_handle, 185);
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 64);
    try testing.expectEqual(@as(u16, 185), central.gap_sm.findConnConst(bus.conn_handle).?.att_mtu);

    var req_buf: [types.max_att_mtu]u8 = undefined;
    tc.disc_active = true;
    try central.sendAttPdu(bus.conn_handle, try tc.disc.start(bus.conn_handle, 185, &req_buf));
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 256);
    tc.disc_active = false;
    try testing.expect(tc.disc.isComplete());
    const bas = tc.disc.findCharacteristic(types.Uuid.from16(gatt.Uuid16.battery_service), types.Uuid.from16(gatt.Uuid16.battery_level)).?;
    try testing.expectEqual(periph.db.battery_level_handle, bas.value_handle);

    // 3. LESC Numeric Comparison pairing + link encryption over ra8_c6proto.
    try central.initiatePairing(bus.conn_handle);
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 512);
    try testing.expect(tc.encrypted);
    try testing.expect(tp.encrypted);
    try testing.expectEqual(tc.nc_val.?, tp.nc_val.?);

    // 4. Subscribe CCCD & send encrypted Battery Level Notification over ra8_c6proto.
    try central.sendAttPdu(bus.conn_handle, try gatt.Client.buildWrite(&req_buf, bas.cccd_handle.?, &.{ 0x01, 0x00 }, 185));
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 64);
    try periph.notify(bus.conn_handle, periph.db.battery_level_handle, &.{84});
    _ = try drainOverC6Proto(&bus, &br_c, &br_p, &central, &periph, 64);
    try testing.expectEqual(@as(u8, 84), tc.ntf_val);

    // Verify zero malformed H4 packets leaked into either BLE Host despite SPI mux/fault traffic.
    try testing.expectEqual(@as(u32, 0), central.rx_malformed);
    try testing.expectEqual(@as(u32, 0), periph.rx_malformed);
    try testing.expect(br_c.h4_tx_over_spi > 10 and br_c.h4_rx_over_spi > 10);
    try testing.expect(br_p.h4_tx_over_spi > 10 and br_p.h4_rx_over_spi > 10);
}
