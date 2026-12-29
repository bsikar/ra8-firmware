//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure runtime logic for `fw_cache_store`: the on-flash entry-header record,
//! the CRC-32 that seals it, the free-run allocator over the live index and the
//! sector arithmetic the streaming reader walks.
//!
//! Nothing here touches LevelX, the staging buffer or the C ABI. Every function
//! is total over its arguments, which is what lets the allocator and the read
//! splitter be tested without a medium.

const std = @import("std");

/// LevelX logical-sector size (`k_ra8_cache_store_sector_bytes`).
pub const sector_bytes: u32 = 512;
/// Longest run the 16-bit `sector_count` field carries (`k_ra8_cs_max_run`).
pub const max_run: u32 = 0xFFFF;
/// Entry-header tag 'R','C','S','E' (`k_ra8_cs_entry_magic`).
pub const entry_magic: u32 = 0x52435345;
/// Reflected CRC-32/ISO-HDLC polynomial (`k_ra8_cs_crc32_poly`).
pub const crc32_poly: u32 = 0xEDB88320;
/// CRC-32 pre/post conditioning (`k_ra8_cs_crc32_seed`).
pub const crc32_seed: u32 = 0xFFFFFFFF;

/// Empty slot (`k_ra8_cache_store_flag_none`).
pub const flag_none: u8 = 0;
/// Slot holds a live entry (`k_ra8_cache_store_flag_in_use`).
pub const flag_in_use: u8 = 1 << 0;
/// Never-evict marker (`k_ra8_cache_store_flag_pinned`).
pub const flag_pinned: u8 = 1 << 1;

/// One in-RAM index slot (`fw_cache_store_entry_t`), pinned at 16 bytes.
pub const Entry = extern struct {
    key: u32 = 0,
    start_sector: u32 = 0,
    byte_len: u32 = 0,
    sector_count: u16 = 0,
    flags: u8 = 0,
    reserved: u8 = 0,
};

/// On-flash entry header (`ra8_cs_entry_hdr_t`), written last in a put so its
/// presence certifies a complete run.
pub const EntryHeader = extern struct {
    magic: u32 = entry_magic,
    seq: u32 = 0,
    key: u32 = 0,
    byte_len: u32 = 0,
    start_sector: u32 = 0,
    sector_count: u16 = 0,
    flags: u16 = 0,
    hdr_crc: u32 = 0,
};

comptime {
    // These are the C ABI, not implementation detail: the header is memcpy'd
    // into a sector and read back by the mount scanner in the C TU.
    std.debug.assert(@sizeOf(Entry) == 16);
    std.debug.assert(@offsetOf(Entry, "sector_count") == 12);
    std.debug.assert(@offsetOf(Entry, "flags") == 14);
    std.debug.assert(@offsetOf(Entry, "reserved") == 15);
    std.debug.assert(@sizeOf(EntryHeader) == 28);
    std.debug.assert(@offsetOf(EntryHeader, "start_sector") == 16);
    std.debug.assert(@offsetOf(EntryHeader, "sector_count") == 20);
    std.debug.assert(@offsetOf(EntryHeader, "flags") == 22);
    std.debug.assert(@offsetOf(EntryHeader, "hdr_crc") == 24);
    std.debug.assert(@sizeOf(EntryHeader) <= sector_bytes);
}

/// Bytes of an entry header covered by its CRC (everything before `hdr_crc`).
pub const header_crc_span: u32 = @sizeOf(EntryHeader) - @sizeOf(u32);

/// Fold a block into a seeded and finalised CRC-32/ISO-HDLC value bit by bit,
/// matching `mount.crc32` (no lookup table, so no .rodata).
pub fn crc32(data: []const u8) u32 {
    var crc: u32 = crc32_seed;
    for (data) |byte| {
        crc ^= byte;
        var bit: u8 = 0;
        while (bit < 8) : (bit += 1) {
            const lsb_set = (crc & 1) != 0;
            crc >>= 1;
            if (lsb_set) crc ^= crc32_poly;
        }
    }
    return crc ^ crc32_seed;
}

/// Seal a header with the CRC over its preceding fields.
pub fn sealHeader(header: *EntryHeader) void {
    header.hdr_crc = crc32(std.mem.asBytes(header)[0..header_crc_span]);
}

/// True when a slot carries a live entry.
pub fn inUse(entry: Entry) bool {
    return (entry.flags & flag_in_use) != 0;
}

/// True when a slot is marked never-evict.
pub fn isPinned(entry: Entry) bool {
    return (entry.flags & flag_pinned) != 0;
}

/// Count the in-use slots (`internal_index_used`).
pub fn indexUsed(entries: []const Entry) u16 {
    var used: u16 = 0;
    for (entries) |entry| {
        if (inUse(entry)) used += 1;
    }
    return used;
}

/// Slot holding `key`, or null when absent (`mount.indexFind`).
pub fn findKey(entries: []const Entry, key: u32) ?u16 {
    for (entries, 0..) |entry, slot| {
        if (!inUse(entry)) continue;
        if (entry.key == key) return @intCast(slot);
    }
    return null;
}

/// True when `[start, start + count)` overlaps no live run (`internal_run_free`).
/// Widened to 64-bit so a nonsense length cannot wrap past the comparison the
/// way the C's `uint32_t` addition could.
pub fn runFree(entries: []const Entry, start: u32, count: u32) bool {
    const end: u64 = @as(u64, start) + count;
    for (entries) |entry| {
        if (!inUse(entry)) continue;
        const entry_start: u64 = entry.start_sector;
        const entry_end: u64 = entry_start + entry.sector_count;
        if (start < entry_end and entry_start < end) return false;
    }
    return true;
}

/// First-fit a free run of `count` sectors in `[log_start, logical_sectors)`
/// (`internal_alloc_run`); null when no such run exists.
pub fn allocRun(entries: []const Entry, log_start: u32, logical_sectors: u32, count: u32) ?u32 {
    var start: u32 = log_start;
    while (@as(u64, start) + count <= logical_sectors) : (start += 1) {
        if (runFree(entries, start, count)) return start;
    }
    return null;
}

/// Run length for a payload of `len` bytes: the header sector plus the payload
/// sectors. Null when the run would overflow the header's 16-bit field.
pub fn runLength(len: u32) ?u32 {
    const count: u64 = 1 + ((@as(u64, len) + (sector_bytes - 1)) / sector_bytes);
    if (count > max_run) return null;
    return @intCast(count);
}

/// Bytes of payload to stage into one sector starting at `offset`.
pub fn payloadChunk(len: u32, offset: u32) u32 {
    if (offset >= len) return 0;
    const remain = len - offset;
    return if (remain < sector_bytes) remain else sector_bytes;
}

/// Where one read lands: the logical sector, the byte offset inside it and how
/// many bytes this pass may copy.
pub const ReadSlice = struct {
    sector: u32,
    offset: u32,
    chunk: u32,
};

/// Split a payload-relative read into a single-sector copy (`internal_read_at`).
pub fn sliceAt(data_start: u32, byte_pos: u64, max: u32) ReadSlice {
    const sector: u32 = data_start + @as(u32, @intCast(byte_pos / sector_bytes));
    const offset: u32 = @intCast(byte_pos % sector_bytes);
    const space: u32 = sector_bytes - offset;
    return .{ .sector = sector, .offset = offset, .chunk = if (max < space) max else space };
}

test "crc32, sealHeader, and run allocation invariants hold on pure inputs" {
    try std.testing.expectEqual(@as(u32, 0), crc32(&.{}));
    try std.testing.expectEqual(@as(u32, 0xCBF43926), crc32("123456789"));

    var hdr = EntryHeader{ .seq = 1, .key = 42, .byte_len = 128, .start_sector = 4, .sector_count = 2 };
    sealHeader(&hdr);
    try std.testing.expect(hdr.hdr_crc != 0);
    try std.testing.expectEqual(hdr.hdr_crc, crc32(std.mem.asBytes(&hdr)[0..header_crc_span]));

    const entries = [_]Entry{
        .{ .key = 7, .start_sector = 2, .byte_len = 512, .sector_count = 2, .flags = flag_in_use | flag_pinned },
        .{ .key = 9, .start_sector = 6, .byte_len = 100, .sector_count = 1, .flags = flag_in_use },
    };
    try std.testing.expectEqual(@as(u16, 2), indexUsed(&entries));
    try std.testing.expectEqual(@as(?u16, 0), findKey(&entries, 7));
    try std.testing.expectEqual(@as(?u16, null), findKey(&entries, 99));
    try std.testing.expect(isPinned(entries[0]));
    try std.testing.expect(!isPinned(entries[1]));
    try std.testing.expectEqual(@as(?u32, 4), allocRun(&entries, 2, 10, 2));
    try std.testing.expectEqual(@as(?u32, null), allocRun(&entries, 2, 7, 3));
    try std.testing.expectEqual(@as(?u32, 2), runLength(512));
    try std.testing.expectEqual(@as(?u32, null), runLength(std.math.maxInt(u32)));

    const sl = sliceAt(10, 500, 64);
    try std.testing.expectEqual(@as(u32, 10), sl.sector);
    try std.testing.expectEqual(@as(u32, 500), sl.offset);
    try std.testing.expectEqual(@as(u32, 12), sl.chunk);
}

const implementation = @This();

fn live(key: u32, start: u32, count: u16) Entry {
    return .{
        .key = key,
        .start_sector = start,
        .byte_len = @as(u32, count - 1) * implementation.sector_bytes,
        .sector_count = count,
        .flags = implementation.flag_in_use,
    };
}

test "crc32 of an empty block is the conditioning cancelling out" {
    try std.testing.expectEqual(@as(u32, 0), implementation.crc32(&[_]u8{}));
}

test "crc32 matches the ISO-HDLC check value" {
    try std.testing.expectEqual(@as(u32, 0xCBF43926), implementation.crc32("123456789"));
}

test "crc32 is sensitive to a single flipped bit" {
    const a = implementation.crc32("cache");
    const b = implementation.crc32("cachf");
    try std.testing.expect(a != b);
}

test "crc32 is order sensitive" {
    try std.testing.expect(implementation.crc32("ab") != implementation.crc32("ba"));
}

test "entry header is 28 bytes with the C field order" {
    try std.testing.expectEqual(@as(usize, 28), @sizeOf(implementation.EntryHeader));
    try std.testing.expectEqual(@as(u32, 24), implementation.header_crc_span);
}

test "sealHeader covers every field before the crc" {
    var header = implementation.EntryHeader{
        .seq = 7,
        .key = 0xABCD1234,
        .byte_len = 900,
        .start_sector = 12,
        .sector_count = 3,
    };
    implementation.sealHeader(&header);
    const sealed = header.hdr_crc;
    try std.testing.expect(sealed != 0);

    // Re-sealing an unchanged header is stable.
    implementation.sealHeader(&header);
    try std.testing.expectEqual(sealed, header.hdr_crc);

    // A changed field changes the seal.
    header.seq = 8;
    implementation.sealHeader(&header);
    try std.testing.expect(sealed != header.hdr_crc);
}

test "sealHeader ignores the crc field's own bytes" {
    var a = implementation.EntryHeader{ .seq = 1, .key = 2, .byte_len = 3, .start_sector = 4, .sector_count = 5 };
    var b = a;
    b.hdr_crc = 0xDEADBEEF;
    implementation.sealHeader(&a);
    implementation.sealHeader(&b);
    try std.testing.expectEqual(a.hdr_crc, b.hdr_crc);
}

test "entry slot is 16 bytes" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(Entry));
}

test "inUse and isPinned read the documented bits" {
    var entry = Entry{};
    try std.testing.expect(!implementation.inUse(entry));
    try std.testing.expect(!implementation.isPinned(entry));
    entry.flags = implementation.flag_in_use;
    try std.testing.expect(implementation.inUse(entry));
    try std.testing.expect(!implementation.isPinned(entry));
    entry.flags |= implementation.flag_pinned;
    try std.testing.expect(implementation.isPinned(entry));
}

test "indexUsed counts only in-use slots" {
    var entries = [_]Entry{ live(1, 8, 2), .{}, live(2, 10, 3), .{} };
    try std.testing.expectEqual(@as(u16, 2), implementation.indexUsed(&entries));
}

test "indexUsed of an empty index is zero" {
    var entries = [_]Entry{ .{}, .{} };
    try std.testing.expectEqual(@as(u16, 0), implementation.indexUsed(&entries));
}

test "findKey returns the slot of a live entry" {
    var entries = [_]Entry{ .{}, live(0x11, 8, 2), live(0x22, 10, 2) };
    try std.testing.expectEqual(@as(?u16, 2), implementation.findKey(&entries, 0x22));
    try std.testing.expectEqual(@as(?u16, 1), implementation.findKey(&entries, 0x11));
}

test "findKey skips a freed slot that still carries the key bytes" {
    var entries = [_]Entry{Entry{ .key = 0x33, .start_sector = 8, .sector_count = 2, .flags = 0 }};
    try std.testing.expectEqual(@as(?u16, null), implementation.findKey(&entries, 0x33));
}

test "findKey on an all-empty index misses" {
    var entries = [_]Entry{ .{}, .{} };
    try std.testing.expectEqual(@as(?u16, null), implementation.findKey(&entries, 9));
}

test "runFree accepts a gap before a live run" {
    var entries = [_]Entry{live(1, 10, 4)};
    try std.testing.expect(implementation.runFree(&entries, 6, 4));
}

test "runFree accepts a run that starts exactly where a live run ends" {
    var entries = [_]Entry{live(1, 10, 4)};
    try std.testing.expect(implementation.runFree(&entries, 14, 2));
}

test "runFree rejects a run overlapping the live run's tail" {
    var entries = [_]Entry{live(1, 10, 4)};
    try std.testing.expect(!implementation.runFree(&entries, 13, 2));
}

test "runFree rejects a run that contains a live run" {
    var entries = [_]Entry{live(1, 10, 2)};
    try std.testing.expect(!implementation.runFree(&entries, 8, 8));
}

test "runFree ignores freed slots" {
    var entries = [_]Entry{Entry{ .start_sector = 10, .sector_count = 4, .flags = 0 }};
    try std.testing.expect(implementation.runFree(&entries, 10, 4));
}

test "runFree does not wrap past a live run on an absurd length" {
    // The C computed `start + count` in uint32_t, so a length this large wrapped
    // the end sector below the live run and reported the candidate free. The
    // 64-bit widening keeps the overlap visible.
    var entries = [_]Entry{live(1, 10, 2)};
    try std.testing.expect(!implementation.runFree(&entries, 5, 0xFFFFFFFF));
    try std.testing.expect(implementation.runFree(&entries, 12, 0xFFFF));
}

test "allocRun first-fits from log_start" {
    var entries = [_]Entry{ .{}, .{} };
    try std.testing.expectEqual(@as(?u32, 4), implementation.allocRun(&entries, 4, 64, 3));
}

test "allocRun skips past a live run" {
    var entries = [_]Entry{live(1, 4, 3)};
    try std.testing.expectEqual(@as(?u32, 7), implementation.allocRun(&entries, 4, 64, 2));
}

test "allocRun fills a hole big enough between two live runs" {
    var entries = [_]Entry{ live(1, 4, 2), live(2, 9, 2) };
    try std.testing.expectEqual(@as(?u32, 6), implementation.allocRun(&entries, 4, 64, 3));
}

test "allocRun refuses a hole one sector too small" {
    var entries = [_]Entry{ live(1, 4, 2), live(2, 8, 2) };
    try std.testing.expectEqual(@as(?u32, 10), implementation.allocRun(&entries, 4, 64, 3));
}

test "allocRun returns null when the span cannot hold the run" {
    var entries = [_]Entry{ .{}, .{} };
    try std.testing.expectEqual(@as(?u32, null), implementation.allocRun(&entries, 60, 64, 8));
}

test "allocRun returns null when every sector is live" {
    var entries = [_]Entry{live(1, 4, 8)};
    try std.testing.expectEqual(@as(?u32, null), implementation.allocRun(&entries, 4, 12, 2));
}

test "allocRun can place a run ending on the last usable sector" {
    var entries = [_]Entry{ .{}, .{} };
    try std.testing.expectEqual(@as(?u32, 4), implementation.allocRun(&entries, 4, 8, 4));
}

test "runLength charges one header sector plus the payload sectors" {
    try std.testing.expectEqual(@as(?u32, 2), implementation.runLength(1));
    try std.testing.expectEqual(@as(?u32, 2), implementation.runLength(512));
    try std.testing.expectEqual(@as(?u32, 3), implementation.runLength(513));
    try std.testing.expectEqual(@as(?u32, 3), implementation.runLength(1024));
    try std.testing.expectEqual(@as(?u32, 4), implementation.runLength(1025));
}

test "runLength refuses a payload that would overflow sector_count" {
    const too_long: u32 = implementation.max_run * implementation.sector_bytes;
    try std.testing.expectEqual(@as(?u32, null), implementation.runLength(too_long));
}

test "runLength accepts the largest payload that still fits the field" {
    const widest: u32 = (implementation.max_run - 1) * implementation.sector_bytes;
    try std.testing.expectEqual(@as(?u32, implementation.max_run), implementation.runLength(widest));
}

test "payloadChunk saturates at one sector then tapers to the tail" {
    try std.testing.expectEqual(@as(u32, 512), implementation.payloadChunk(1200, 0));
    try std.testing.expectEqual(@as(u32, 512), implementation.payloadChunk(1200, 512));
    try std.testing.expectEqual(@as(u32, 176), implementation.payloadChunk(1200, 1024));
}

test "payloadChunk is zero once the payload is consumed" {
    try std.testing.expectEqual(@as(u32, 0), implementation.payloadChunk(512, 512));
    try std.testing.expectEqual(@as(u32, 0), implementation.payloadChunk(0, 0));
}

test "sliceAt maps a payload offset onto a sector and an in-sector offset" {
    const slice = implementation.sliceAt(9, 0, 512);
    try std.testing.expectEqual(@as(u32, 9), slice.sector);
    try std.testing.expectEqual(@as(u32, 0), slice.offset);
    try std.testing.expectEqual(@as(u32, 512), slice.chunk);
}

test "sliceAt never crosses a sector boundary" {
    const slice = implementation.sliceAt(9, 500, 512);
    try std.testing.expectEqual(@as(u32, 9), slice.sector);
    try std.testing.expectEqual(@as(u32, 500), slice.offset);
    try std.testing.expectEqual(@as(u32, 12), slice.chunk);
}

test "sliceAt advances a sector at the boundary" {
    const slice = implementation.sliceAt(9, 512, 64);
    try std.testing.expectEqual(@as(u32, 10), slice.sector);
    try std.testing.expectEqual(@as(u32, 0), slice.offset);
    try std.testing.expectEqual(@as(u32, 64), slice.chunk);
}

test "sliceAt honours a small request inside a sector" {
    const slice = implementation.sliceAt(3, 1030, 5);
    try std.testing.expectEqual(@as(u32, 5), slice.sector);
    try std.testing.expectEqual(@as(u32, 6), slice.offset);
    try std.testing.expectEqual(@as(u32, 5), slice.chunk);
}

test "sliceAt walks a whole payload in sector-bounded steps" {
    const len: u32 = 1300;
    var done: u32 = 0;
    var passes: u32 = 0;
    while (done < len) {
        const slice = implementation.sliceAt(2, done, len - done);
        try std.testing.expect(slice.chunk >= 1);
        try std.testing.expect(slice.offset + slice.chunk <= implementation.sector_bytes);
        done += slice.chunk;
        passes += 1;
        try std.testing.expect(passes <= 8);
    }
    try std.testing.expectEqual(len, done);
    try std.testing.expectEqual(@as(u32, 3), passes);
}
