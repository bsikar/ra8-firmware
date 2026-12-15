//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for GAP AD builder/parser, controller sync handshake,
//! advertising, scanning, and connection table management.

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const gap = ble.gap;
const hci = ble.hci;
const types = ble.types;

test "GAP AD builder and zero-alloc iterator match c6_ble_nimble wire bytes" {
    var ad = gap.AdBuilder{};
    try ad.addFlags(gap.AdFlags.le_general_disc | gap.AdFlags.br_edr_not_supported);
    try ad.addName("EK-RA8D2", true);
    try ad.addUuid16List(&.{ble.gatt.Uuid16.battery_service}, true);

    const bytes = ad.slice();
    // Flags (3) + Name (10) + BAS UUID16 (4) = 17 bytes.
    try testing.expectEqual(@as(usize, 17), bytes.len);

    var it = gap.AdIter{ .raw = bytes };
    const e1 = (try it.next()).?;
    try testing.expectEqual(gap.AdType.flags, e1.ad_type);
    try testing.expectEqualSlices(u8, &.{0x06}, e1.data);

    const e2 = (try it.next()).?;
    try testing.expectEqual(gap.AdType.complete_local_name, e2.ad_type);
    try testing.expectEqualSlices(u8, "EK-RA8D2", e2.data);

    const e3 = (try it.next()).?;
    try testing.expectEqual(gap.AdType.complete_uuid16, e3.ad_type);
    try testing.expectEqualSlices(u8, &.{ 0x0F, 0x18 }, e3.data);

    try testing.expectEqual(@as(?gap.AdElement, null), try it.next());
}

test "GAP sync sequence and connection lifecycle" {
    var g = gap.Gap{};
    var flow = hci.FlowControl{};

    try g.startSync(&flow);
    try testing.expectEqual(gap.SyncState.resetting, g.sync_state);
    try testing.expectEqual(@as(usize, 1), flow.cmd_queue.len());

    // Step through each Command Complete until synced.
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?gap.GapEvent, null), try g.onCommandComplete(hci.Opcode.reset, &.{0}, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?gap.GapEvent, null), try g.onCommandComplete(hci.Opcode.set_event_mask, &.{0}, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?gap.GapEvent, null), try g.onCommandComplete(hci.Opcode.read_local_version_info, &.{ 0, 11, 0, 0, 11, 0xE5, 0x02, 0, 0 }, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?gap.GapEvent, null), try g.onCommandComplete(hci.Opcode.read_bd_addr, &.{ 0, 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC }, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?gap.GapEvent, null), try g.onCommandComplete(hci.Opcode.le_set_event_mask, &.{0}, &flow));
    _ = flow.cmd_queue.pop();
    try testing.expectEqual(@as(?gap.GapEvent, null), try g.onCommandComplete(hci.Opcode.le_read_buffer_size, &.{ 0, 0xFB, 0x00, 0x04 }, &flow));
    _ = flow.cmd_queue.pop();
    const synced_ev = (try g.onCommandComplete(hci.Opcode.le_read_local_supported_features, &.{ 0, 1, 0, 0, 0, 0, 0, 0, 0 }, &flow)).?;

    try testing.expect(g.isSynced());
    try testing.expectEqualSlices(u8, &.{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC }, &synced_ev.synced.bd_addr.bytes);
    try testing.expectEqual(@as(u16, 251), synced_ev.synced.le_acl_pkt_len);
    try testing.expectEqual(@as(u8, 4), synced_ev.synced.le_acl_total_pkts);
}
