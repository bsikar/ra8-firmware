//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "StateStore A/B ping-pong wear-safe commits and typed persistence" {
    var mem = os.MemorySlotStorage{};
    const storage = mem.storage();

    var store = os.StateStore.init();
    const m0 = store.mount(storage);
    try testing.expect(!m0.slot_a_valid);
    try testing.expect(!m0.slot_b_valid);
    try testing.expectEqual(@as(u64, 0), m0.generation);

    // Clean commit is a wear-safe no-op (0 flash writes).
    try testing.expect(!try store.commit(storage));
    try testing.expectEqual(@as(u32, 0), mem.write_counts[0] + mem.write_counts[1]);

    // Write OS/app state and commit -> goes to Slot A (gen 1).
    try testing.expect(try store.putU32(os.StateKey.FRONTLIGHT_WARM, 195));
    try testing.expect(try store.putU32(os.StateKey.FRONTLIGHT_COOL, 45));
    try testing.expect(try store.putBool(os.StateKey.FRONTLIGHT_ENABLED, true));
    try testing.expect(try store.putString(os.StateKey.LAST_APP_ID, "reader"));
    try testing.expect(try store.putString(os.StateKey.READER_LAST_BOOK, "moby_dick.epub"));
    try testing.expect(try store.putU32(os.StateKey.READER_LAST_PAGE, 142));
    try testing.expect(try store.putI32(os.StateKey.AUDIO_VOLUME_HALF_DB, -24));
    try testing.expect(try store.putString(os.StateKey.appKey(3, 1), "custom-val"));

    // No-op write does not re-dirty.
    try testing.expect(try store.commit(storage));
    try testing.expectEqual(os.SlotId.a, store.activeSlot());
    try testing.expectEqual(@as(u64, 1), store.generation);
    try testing.expect(!try store.putU32(os.StateKey.READER_LAST_PAGE, 142));
    try testing.expect(!try store.commit(storage));
    try testing.expectEqual(@as(u32, 1), mem.write_counts[0]);
    try testing.expectEqual(@as(u32, 0), mem.write_counts[1]);

    // Second mutation commits to Slot B (gen 2) for A/B wear leveling.
    try testing.expect(try store.putU32(os.StateKey.READER_LAST_PAGE, 143));
    try testing.expect(try store.commit(storage));
    try testing.expectEqual(os.SlotId.b, store.activeSlot());
    try testing.expectEqual(@as(u64, 2), store.generation);
    try testing.expectEqual(@as(u32, 1), mem.write_counts[0]);
    try testing.expectEqual(@as(u32, 1), mem.write_counts[1]);

    // Fresh mount selects higher generation (Slot B, gen 2) with all values intact.
    var reloaded = os.StateStore.init();
    const m1 = reloaded.mount(storage);
    try testing.expect(m1.slot_a_valid and m1.slot_b_valid);
    try testing.expectEqual(os.SlotId.b, m1.active_slot);
    try testing.expectEqual(@as(u64, 2), m1.generation);
    try testing.expect(!m1.recovered_torn_write);
    try testing.expectEqual(@as(u32, 143), reloaded.getU32(os.StateKey.READER_LAST_PAGE).?);
    try testing.expectEqual(@as(i32, -24), reloaded.getI32(os.StateKey.AUDIO_VOLUME_HALF_DB).?);
    try testing.expectEqualStrings("reader", reloaded.getString(os.StateKey.LAST_APP_ID).?);
    try testing.expectEqualStrings("custom-val", reloaded.getString(os.StateKey.appKey(3, 1)).?);

    // Delete works and commits to Slot A (gen 3).
    try testing.expect(reloaded.delete(os.StateKey.appKey(3, 1)));
    try testing.expect(try reloaded.commit(storage));
    try testing.expectEqual(os.SlotId.a, reloaded.activeSlot());
    try testing.expect(reloaded.getString(os.StateKey.appKey(3, 1)) == null);
}

test "StateStore torn-write fuzz sweep recovers previous generation at every cut byte" {
    var mem = os.MemorySlotStorage{};
    const storage = mem.storage();

    var store = os.StateStore.init();
    _ = try store.putString(os.StateKey.LAST_APP_ID, "reader");
    _ = try store.putU32(os.StateKey.READER_LAST_PAGE, 55);
    _ = try store.putU32(os.StateKey.THEME_MODE, 1);
    try testing.expect(try store.commit(storage)); // Slot A = gen 1

    // Measure encoded size for gen 2.
    _ = try store.putU32(os.StateKey.READER_LAST_PAGE, 99);
    var probe_buf: [os.state_store_mod.MAX_SLOT_BYTES]u8 = undefined;
    const total_len = try store.encodeSlot(2, &probe_buf);

    // Sweep EVERY possible power-loss tear point from 0 .. total_len - 1 bytes!
    var tear: usize = 0;
    while (tear < total_len) : (tear += 1) {
        mem.next_write_tear_bytes = tear;
        try testing.expectError(os.Error.BackendFailed, store.commit(storage));

        // Mount fresh instance: MUST recover clean Slot A (gen 1, page = 55).
        var recovered = os.StateStore.init();
        const rep = recovered.mount(storage);
        try testing.expect(rep.slot_a_valid);
        try testing.expect(!rep.slot_b_valid);
        try testing.expectEqual(os.SlotId.a, rep.active_slot);
        try testing.expectEqual(@as(u64, 1), rep.generation);
        try testing.expect(rep.recovered_torn_write);
        try testing.expectEqual(@as(u32, 55), recovered.getU32(os.StateKey.READER_LAST_PAGE).?);
        try testing.expectEqualStrings("reader", recovered.getString(os.StateKey.LAST_APP_ID).?);
    }

    // Corrupting the older slot byte while newer slot is intact also recovers cleanly.
    mem.next_write_tear_bytes = null;
    try testing.expect(try store.commit(storage)); // Slot B = gen 2 (page = 99)
    mem.corruptSlotByte(.a, 12);
    var check_b = os.StateStore.init();
    const rep_b = check_b.mount(storage);
    try testing.expect(!rep_b.slot_a_valid);
    try testing.expect(rep_b.slot_b_valid);
    try testing.expectEqual(@as(u64, 2), rep_b.generation);
    try testing.expectEqual(@as(u32, 99), check_b.getU32(os.StateKey.READER_LAST_PAGE).?);
}

test "StateStore handles double-slot corruption gracefully without panic" {
    var mem = os.MemorySlotStorage{};
    const storage = mem.storage();

    var store = os.StateStore.init();
    _ = try store.putU32(os.StateKey.THEME_MODE, 1);
    _ = try store.commit(storage);
    _ = try store.putU32(os.StateKey.THEME_MODE, 0);
    _ = try store.commit(storage);

    mem.corruptSlotByte(.a, 20);
    mem.corruptSlotByte(.b, 20);

    var clean = os.StateStore.init();
    const rep = clean.mount(storage);
    try testing.expect(!rep.slot_a_valid and !rep.slot_b_valid);
    try testing.expectEqual(@as(u64, 0), rep.generation);
    try testing.expectEqual(@as(usize, 0), clean.count());
}
