//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Incremental on-flash music library catalog & deterministic sorted indices
//! (`RA8FW-1697`). Uses a CRC-32 dual-bank ping-pong journal over a clean
//! storage vtable so power loss during writes or compaction recovers cleanly
//! with zero heap allocation and zero cross-library edits.

const std = @import("std");
const metadata = @import("metadata.zig");
const FixedStr = metadata.FixedStr;
const TrackMeta = metadata.TrackMeta;

pub const StorageError = error{
    IoFailure,
    OutOfBounds,
    UnalignedErase,
    FlashBitClearedError,
    CorruptedJournal,
    JournalFull,
    CatalogFull,
    InvalidGeometry,
};

/// Hardware-neutral flash/block storage vtable.
pub const StorageVtable = struct {
    read: *const fn (ctx: *anyopaque, offset: u32, buf: []u8) StorageError!void,
    write: *const fn (ctx: *anyopaque, offset: u32, data: []const u8) StorageError!void,
    erase_sector: *const fn (ctx: *anyopaque, sector_index: u32) StorageError!void,
};

pub const FlashStorage = struct {
    ctx: *anyopaque,
    vtable: *const StorageVtable,
    sector_size: u32,
    sector_count: u32,

    pub fn read(self: FlashStorage, offset: u32, buf: []u8) StorageError!void {
        return self.vtable.read(self.ctx, offset, buf);
    }

    pub fn write(self: FlashStorage, offset: u32, data: []const u8) StorageError!void {
        return self.vtable.write(self.ctx, offset, data);
    }

    pub fn eraseSector(self: FlashStorage, sector_index: u32) StorageError!void {
        return self.vtable.erase_sector(self.ctx, sector_index);
    }
};

/// Deterministic in-memory NOR flash model with bit-clearing checks and
/// optional write-failure / torn-write fault injection for recovery tests.
pub fn RamStorage(comptime total_bytes: usize, comptime sector_sz: u32) type {
    comptime {
        std.debug.assert(sector_sz >= 512);
        std.debug.assert(total_bytes % sector_sz == 0);
        std.debug.assert(total_bytes / sector_sz >= 2);
    }
    return struct {
        const Self = @This();
        pub const sector_size: u32 = sector_sz;
        pub const sector_count: u32 = @intCast(total_bytes / sector_sz);

        data: [total_bytes]u8 = @splat(0xFF),
        write_count: u32 = 0,
        erase_count: u32 = 0,
        /// If set, fail the write when `write_count == fail_on_write`.
        fail_on_write: ?u32 = null,
        /// Number of bytes written before failing (simulates a torn flash write).
        torn_write_prefix: usize = 0,

        pub fn storage(self: *Self) FlashStorage {
            return .{
                .ctx = @ptrCast(self),
                .vtable = &vtable_impl,
                .sector_size = sector_size,
                .sector_count = sector_count,
            };
        }

        const vtable_impl = StorageVtable{
            .read = readFn,
            .write = writeFn,
            .erase_sector = eraseFn,
        };

        fn readFn(ctx: *anyopaque, offset: u32, buf: []u8) StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            const start: usize = offset;
            if (start > total_bytes or buf.len > total_bytes - start) return error.OutOfBounds;
            @memcpy(buf, self.data[start .. start + buf.len]);
        }

        fn writeFn(ctx: *anyopaque, offset: u32, src: []const u8) StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            const start: usize = offset;
            if (start > total_bytes or src.len > total_bytes - start) return error.OutOfBounds;

            const should_fail = if (self.fail_on_write) |f| self.write_count == f else false;
            self.write_count += 1;

            const limit = if (should_fail) @min(self.torn_write_prefix, src.len) else src.len;
            for (src[0..limit], 0..) |b, i| {
                // Enforce NOR flash rule: programming may only clear 1 -> 0 bits.
                if ((self.data[start + i] & b) != b) return error.FlashBitClearedError;
                self.data[start + i] = b;
            }
            if (should_fail) return error.IoFailure;
        }

        fn eraseFn(ctx: *anyopaque, sector_index: u32) StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            if (sector_index >= sector_count) return error.OutOfBounds;
            const start = @as(usize, sector_index) * sector_size;
            @memset(self.data[start .. start + sector_size], 0xFF);
            self.erase_count += 1;
        }
    };
}

pub const SortOrder = enum(u8) {
    artist = 0,
    album = 1,
    track = 2,
    genre = 3,
};

pub const CatalogEntry = struct {
    track_id: u32 = 0,
    path_hash: u64 = 0,
    mtime_sec: u32 = 0,
    file_size: u32 = 0,
    year: u16 = 0,
    track_number: u16 = 0,
    disc_number: u16 = 0,
    duration_ms: u32 = 0,
    format: u8 = 0,
    flags: u8 = 0,
    path: FixedStr(128) = .{},
    title: FixedStr(64) = .{},
    artist: FixedStr(64) = .{},
    album_artist: FixedStr(64) = .{},
    album: FixedStr(64) = .{},
    genre: FixedStr(32) = .{},

    pub fn effectiveArtist(self: *const CatalogEntry) []const u8 {
        if (!self.album_artist.isEmpty()) return self.album_artist.slice();
        return self.artist.slice();
    }
};

pub const MountStats = struct {
    active_bank: u8 = 0,
    generation: u32 = 0,
    replayed_records: u32 = 0,
    live_tracks: u16 = 0,
    recovered_from_torn_tail: bool = false,
};

const bank_magic = "RA8CAT01";
const record_magic = "REC1";
const bank_header_size: u32 = 24;
const record_header_size: u32 = 16;
const max_encoded_entry_bytes: usize = 32 + 128 + 64 + 64 + 64 + 64 + 32 + 12;

const RecordOp = enum(u8) {
    upsert = 1,
    delete = 2,
};

const BankHeader = struct {
    generation: u32,
    base_track_id: u32,
};

/// FNV-1a 64-bit hash used for deterministic path identity lookups.
pub fn fnv1a64(bytes: []const u8) u64 {
    var h: u64 = 0xcbf29ce484222325;
    for (bytes) |b| {
        h ^= b;
        h *%= 0x100000001b3;
    }
    return h;
}

/// Deterministic zero-heap music catalog with CRC-32 dual-bank journaling
/// and sorted Artist/Album/Track/Genre views.
pub fn Catalog(comptime max_tracks: usize) type {
    comptime {
        std.debug.assert(max_tracks > 0 and max_tracks <= std.math.maxInt(u16));
    }
    return struct {
        const Self = @This();
        pub const capacity: usize = max_tracks;

        storage: FlashStorage = undefined,
        mounted: bool = false,
        active_bank: u8 = 0,
        generation: u32 = 0,
        next_track_id: u32 = 1,
        next_seq: u32 = 1,
        write_cursor: u32 = bank_header_size,
        bank_sectors: u32 = 0,
        bank_bytes: u32 = 0,
        needs_compaction: bool = false,

        entries: [max_tracks]CatalogEntry = @splat(.{}),
        occupied: [max_tracks]bool = @splat(false),
        live_count: u16 = 0,

        by_artist: [max_tracks]u16 = @splat(0),
        by_album: [max_tracks]u16 = @splat(0),
        by_track: [max_tracks]u16 = @splat(0),
        by_genre: [max_tracks]u16 = @splat(0),
        indices_dirty: bool = true,

        pub fn initInPlace(self: *Self, storage: FlashStorage) StorageError!void {
            if (storage.sector_count < 2 or storage.sector_size < 512) return error.InvalidGeometry;
            const bank_sectors = storage.sector_count / 2;
            const bank_bytes = std.math.mul(u32, bank_sectors, storage.sector_size) catch return error.InvalidGeometry;
            _ = std.math.mul(u32, bank_bytes, 2) catch return error.InvalidGeometry;
            self.* = .{
                .storage = storage,
                .bank_sectors = bank_sectors,
                .bank_bytes = bank_bytes,
            };
        }

        /// Mounts the catalog, selecting the newest valid bank and replaying
        /// CRC-32-verified journal records.
        pub fn mount(self: *Self) StorageError!MountStats {
            self.clearMemory();
            const b0 = try self.readBankHeader(0);
            const b1 = try self.readBankHeader(1);

            var chosen_bank: ?u8 = null;
            var chosen_hdr: BankHeader = .{ .generation = 0, .base_track_id = 1 };

            if (b0) |h0| {
                chosen_bank = 0;
                chosen_hdr = h0;
            }
            if (b1) |h1| {
                if (chosen_bank == null or h1.generation > chosen_hdr.generation) {
                    chosen_bank = 1;
                    chosen_hdr = h1;
                }
            }

            if (chosen_bank == null) {
                try self.formatBank(0, 1, 1);
                self.active_bank = 0;
                self.generation = 1;
                self.next_track_id = 1;
                self.next_seq = 1;
                self.write_cursor = bank_header_size;
                self.needs_compaction = false;
                self.mounted = true;
                self.indices_dirty = true;
                return .{
                    .active_bank = 0,
                    .generation = 1,
                    .replayed_records = 0,
                    .live_tracks = 0,
                    .recovered_from_torn_tail = false,
                };
            }

            self.active_bank = chosen_bank.?;
            self.generation = chosen_hdr.generation;
            self.next_track_id = chosen_hdr.base_track_id;
            const stats = try self.replayActiveBank();
            self.mounted = true;
            self.indices_dirty = true;
            return stats;
        }

        /// Returns true if `path` is absent or its `mtime_sec`/`file_size` changed.
        pub fn needsUpdate(self: *const Self, path: []const u8, mtime_sec: u32, file_size: u32) bool {
            const slot = self.findByPath(path) orelse return true;
            const e = &self.entries[slot];
            return e.mtime_sec != mtime_sec or e.file_size != file_size;
        }

        pub fn findByPath(self: *const Self, path: []const u8) ?u16 {
            const h = fnv1a64(path);
            for (0..max_tracks) |i| {
                if (!self.occupied[i]) continue;
                if (self.entries[i].path_hash == h and self.entries[i].path.eql(path)) {
                    return @intCast(i);
                }
            }
            return null;
        }

        pub fn findById(self: *const Self, track_id: u32) ?u16 {
            for (0..max_tracks) |i| {
                if (self.occupied[i] and self.entries[i].track_id == track_id) return @intCast(i);
            }
            return null;
        }

        /// Inserts or updates a track entry from normalized `TrackMeta`, journaling to flash.
        pub fn upsertFromMeta(
            self: *Self,
            path: []const u8,
            mtime_sec: u32,
            file_size: u32,
            meta: *const TrackMeta,
        ) StorageError!u32 {
            const existing_slot = self.findByPath(path);
            const slot: u16 = existing_slot orelse (self.findFreeSlot() orelse return error.CatalogFull);
            const tid: u32 = if (existing_slot) |s| self.entries[s].track_id else self.next_track_id;

            var entry: CatalogEntry = .{
                .track_id = tid,
                .path_hash = fnv1a64(path),
                .mtime_sec = mtime_sec,
                .file_size = file_size,
                .year = meta.year,
                .track_number = meta.track_number,
                .disc_number = meta.disc_number,
                .duration_ms = meta.duration_ms,
                .format = @backingInt(meta.source_format),
                .flags = if (meta.cover_art.present) 1 else 0,
                .path = FixedStr(128).fromSlice(path),
                .title = FixedStr(64).fromSlice(meta.title.slice()),
                .artist = FixedStr(64).fromSlice(meta.artist.slice()),
                .album_artist = FixedStr(64).fromSlice(meta.album_artist.slice()),
                .album = FixedStr(64).fromSlice(meta.album.slice()),
                .genre = FixedStr(32).fromSlice(meta.genre.slice()),
            };
            if (entry.title.isEmpty()) entry.title.set(basenameOf(path));

            var payload_buf: [max_encoded_entry_bytes]u8 = undefined;
            const payload_len = encodeEntry(&entry, &payload_buf);
            try self.appendRecord(.upsert, payload_buf[0..payload_len]);

            if (existing_slot == null) {
                self.occupied[slot] = true;
                self.live_count += 1;
                if (tid >= self.next_track_id) self.next_track_id = tid +| 1;
            }
            self.entries[slot] = entry;
            self.indices_dirty = true;
            return tid;
        }

        pub fn deleteByPath(self: *Self, path: []const u8) StorageError!bool {
            const slot = self.findByPath(path) orelse return false;
            return self.deleteSlot(slot);
        }

        pub fn deleteById(self: *Self, track_id: u32) StorageError!bool {
            const slot = self.findById(track_id) orelse return false;
            return self.deleteSlot(slot);
        }

        /// Compacts all live entries into the inactive flash bank with a higher
        /// generation counter, committing the bank header last so power loss
        /// mid-compaction preserves the prior bank intact.
        pub fn compact(self: *Self) StorageError!void {
            const dst_bank: u8 = 1 - self.active_bank;
            const new_gen = self.generation + 1;
            try self.eraseBank(dst_bank);

            const base_off = self.bankOffset(dst_bank);
            var cursor: u32 = bank_header_size;
            var seq: u32 = 1;
            var payload_buf: [max_encoded_entry_bytes]u8 = undefined;

            for (0..max_tracks) |i| {
                if (!self.occupied[i]) continue;
                const plen = encodeEntry(&self.entries[i], &payload_buf);
                const rec_total = record_header_size + @as(u32, @intCast(plen));
                if (cursor + rec_total > self.bank_bytes) return error.JournalFull;
                try self.writeRecordAt(base_off + cursor, seq, .upsert, payload_buf[0..plen]);
                cursor += rec_total;
                seq += 1;
            }

            // Atomic commit point: write BankHeader at offset 0 LAST.
            try self.writeBankHeader(dst_bank, new_gen, self.next_track_id);
            self.active_bank = dst_bank;
            self.generation = new_gen;
            self.next_seq = seq;
            self.write_cursor = cursor;
            self.needs_compaction = false;
        }

        pub fn rebuildIndices(self: *Self) void {
            var n: usize = 0;
            for (0..max_tracks) |i| {
                if (self.occupied[i]) {
                    const slot: u16 = @intCast(i);
                    self.by_artist[n] = slot;
                    self.by_album[n] = slot;
                    self.by_track[n] = slot;
                    self.by_genre[n] = slot;
                    n += 1;
                }
            }
            self.shellSort(self.by_artist[0..n], .artist);
            self.shellSort(self.by_album[0..n], .album);
            self.shellSort(self.by_track[0..n], .track);
            self.shellSort(self.by_genre[0..n], .genre);
            self.indices_dirty = false;
        }

        pub fn sortedView(self: *Self, order: SortOrder) []const u16 {
            if (self.indices_dirty) self.rebuildIndices();
            const n: usize = self.live_count;
            return switch (order) {
                .artist => self.by_artist[0..n],
                .album => self.by_album[0..n],
                .track => self.by_track[0..n],
                .genre => self.by_genre[0..n],
            };
        }

        pub fn queryByArtist(self: *Self, artist: []const u8, out_slots: []u16) usize {
            var written: usize = 0;
            for (self.sortedView(.artist)) |slot| {
                if (std.ascii.eqlIgnoreCase(self.entries[slot].effectiveArtist(), artist) or
                    self.entries[slot].artist.eqlIgnoreCase(artist))
                {
                    if (written < out_slots.len) {
                        out_slots[written] = slot;
                        written += 1;
                    }
                }
            }
            return written;
        }

        pub fn queryByAlbum(self: *Self, album: []const u8, out_slots: []u16) usize {
            var written: usize = 0;
            for (self.sortedView(.album)) |slot| {
                if (self.entries[slot].album.eqlIgnoreCase(album)) {
                    if (written < out_slots.len) {
                        out_slots[written] = slot;
                        written += 1;
                    }
                }
            }
            return written;
        }

        pub fn queryByGenre(self: *Self, genre: []const u8, out_slots: []u16) usize {
            var written: usize = 0;
            for (self.sortedView(.genre)) |slot| {
                if (self.entries[slot].genre.eqlIgnoreCase(genre)) {
                    if (written < out_slots.len) {
                        out_slots[written] = slot;
                        written += 1;
                    }
                }
            }
            return written;
        }

        // Internal helpers

        fn clearMemory(self: *Self) void {
            @memset(&self.occupied, false);
            self.live_count = 0;
            self.indices_dirty = true;
        }

        fn findFreeSlot(self: *const Self) ?u16 {
            for (0..max_tracks) |i| {
                if (!self.occupied[i]) return @intCast(i);
            }
            return null;
        }

        fn deleteSlot(self: *Self, slot: u16) StorageError!bool {
            var payload: [12]u8 = undefined;
            std.mem.writeInt(u32, payload[0..4], self.entries[slot].track_id, .little);
            std.mem.writeInt(u64, payload[4..12], self.entries[slot].path_hash, .little);
            try self.appendRecord(.delete, &payload);
            self.occupied[slot] = false;
            self.live_count -= 1;
            self.indices_dirty = true;
            return true;
        }

        fn bankOffset(self: *const Self, bank: u8) u32 {
            return @as(u32, bank) * self.bank_bytes;
        }

        fn eraseBank(self: *Self, bank: u8) StorageError!void {
            const first_sector = @as(u32, bank) * self.bank_sectors;
            var s: u32 = 0;
            while (s < self.bank_sectors) : (s += 1) {
                try self.storage.eraseSector(first_sector + s);
            }
        }

        fn formatBank(self: *Self, bank: u8, gen: u32, base_tid: u32) StorageError!void {
            try self.eraseBank(bank);
            try self.writeBankHeader(bank, gen, base_tid);
        }

        fn writeBankHeader(self: *Self, bank: u8, gen: u32, base_tid: u32) StorageError!void {
            var hdr: [bank_header_size]u8 = @splat(0);
            @memcpy(hdr[0..8], bank_magic);
            std.mem.writeInt(u16, hdr[8..10], 1, .little); // version
            std.mem.writeInt(u16, hdr[10..12], 0, .little); // flags
            std.mem.writeInt(u32, hdr[12..16], gen, .little);
            std.mem.writeInt(u32, hdr[16..20], base_tid, .little);
            const crc = std.hash.Crc32.hash(hdr[0..20]);
            std.mem.writeInt(u32, hdr[20..24], crc, .little);
            try self.storage.write(self.bankOffset(bank), &hdr);
        }

        fn readBankHeader(self: *Self, bank: u8) StorageError!?BankHeader {
            var hdr: [bank_header_size]u8 = undefined;
            try self.storage.read(self.bankOffset(bank), &hdr);
            if (!std.mem.eql(u8, hdr[0..8], bank_magic)) return null;
            const ver = std.mem.readInt(u16, hdr[8..10], .little);
            if (ver != 1) return null;
            const stored_crc = std.mem.readInt(u32, hdr[20..24], .little);
            if (std.hash.Crc32.hash(hdr[0..20]) != stored_crc) return null;
            return .{
                .generation = std.mem.readInt(u32, hdr[12..16], .little),
                .base_track_id = std.mem.readInt(u32, hdr[16..20], .little),
            };
        }

        fn appendRecord(self: *Self, op: RecordOp, payload: []const u8) StorageError!void {
            const total = record_header_size + @as(u32, @intCast(payload.len));
            if (self.needs_compaction or self.write_cursor + total > self.bank_bytes) {
                try self.compact();
                if (self.write_cursor + total > self.bank_bytes) return error.JournalFull;
            }
            const abs_off = self.bankOffset(self.active_bank) + self.write_cursor;
            try self.writeRecordAt(abs_off, self.next_seq, op, payload);
            self.write_cursor += total;
            self.next_seq += 1;
        }

        fn writeRecordAt(self: *Self, abs_offset: u32, seq: u32, op: RecordOp, payload: []const u8) StorageError!void {
            var frame: [record_header_size + max_encoded_entry_bytes]u8 = undefined;
            const total: usize = record_header_size + payload.len;
            @memcpy(frame[0..4], record_magic);
            std.mem.writeInt(u32, frame[4..8], seq, .little);
            frame[8] = @backingInt(op);
            frame[9] = 0;
            std.mem.writeInt(u16, frame[10..12], @intCast(payload.len), .little);
            @memcpy(frame[record_header_size..total], payload);

            var hasher = std.hash.Crc32.init();
            hasher.update(frame[0..12]);
            hasher.update(payload);
            std.mem.writeInt(u32, frame[12..16], hasher.final(), .little);

            try self.storage.write(abs_offset, frame[0..total]);
        }

        fn replayActiveBank(self: *Self) StorageError!MountStats {
            const base_off = self.bankOffset(self.active_bank);
            var cursor: u32 = bank_header_size;
            var expected_seq: u32 = 1;
            var replayed: u32 = 0;
            var torn_tail = false;

            var hdr: [record_header_size]u8 = undefined;
            var payload_buf: [max_encoded_entry_bytes]u8 = undefined;

            while (cursor + record_header_size <= self.bank_bytes) {
                try self.storage.read(base_off + cursor, &hdr);
                if (isAllErased(&hdr)) break;

                if (!std.mem.eql(u8, hdr[0..4], record_magic)) {
                    torn_tail = true;
                    break;
                }
                const seq = std.mem.readInt(u32, hdr[4..8], .little);
                const op_raw = hdr[8];
                const plen: usize = std.mem.readInt(u16, hdr[10..12], .little);
                const stored_crc = std.mem.readInt(u32, hdr[12..16], .little);

                if (seq != expected_seq or plen > max_encoded_entry_bytes or
                    cursor + record_header_size + @as(u32, @intCast(plen)) > self.bank_bytes)
                {
                    torn_tail = true;
                    break;
                }

                try self.storage.read(base_off + cursor + record_header_size, payload_buf[0..plen]);
                var hasher = std.hash.Crc32.init();
                hasher.update(hdr[0..12]);
                hasher.update(payload_buf[0..plen]);
                if (hasher.final() != stored_crc) {
                    torn_tail = true;
                    break;
                }

                if (op_raw == @backingInt(RecordOp.upsert)) {
                    var entry: CatalogEntry = .{};
                    if (!decodeEntry(payload_buf[0..plen], &entry)) {
                        torn_tail = true;
                        break;
                    }
                    self.applyUpsertInMem(&entry);
                } else if (op_raw == @backingInt(RecordOp.delete)) {
                    if (plen < 12) {
                        torn_tail = true;
                        break;
                    }
                    const tid = std.mem.readInt(u32, payload_buf[0..4], .little);
                    self.applyDeleteInMem(tid);
                } else {
                    torn_tail = true;
                    break;
                }

                cursor += record_header_size + @as(u32, @intCast(plen));
                expected_seq += 1;
                replayed += 1;
            }

            self.write_cursor = cursor;
            self.next_seq = expected_seq;
            self.needs_compaction = torn_tail;
            return .{
                .active_bank = self.active_bank,
                .generation = self.generation,
                .replayed_records = replayed,
                .live_tracks = self.live_count,
                .recovered_from_torn_tail = torn_tail,
            };
        }

        fn applyUpsertInMem(self: *Self, entry: *const CatalogEntry) void {
            const slot = self.findById(entry.track_id) orelse self.findByPath(entry.path.slice()) orelse self.findFreeSlot() orelse return;
            if (!self.occupied[slot]) {
                self.occupied[slot] = true;
                self.live_count += 1;
            }
            self.entries[slot] = entry.*;
            if (entry.track_id >= self.next_track_id) self.next_track_id = entry.track_id +| 1;
        }

        fn applyDeleteInMem(self: *Self, track_id: u32) void {
            const slot = self.findById(track_id) orelse return;
            self.occupied[slot] = false;
            self.live_count -= 1;
        }

        fn shellSort(self: *const Self, items: []u16, order: SortOrder) void {
            const gaps = [_]usize{ 701, 301, 132, 57, 23, 10, 4, 1 };
            for (gaps) |gap| {
                if (gap >= items.len) continue;
                var i = gap;
                while (i < items.len) : (i += 1) {
                    const key = items[i];
                    var j = i;
                    while (j >= gap and self.lessThan(key, items[j - gap], order)) {
                        items[j] = items[j - gap];
                        j -= gap;
                    }
                    items[j] = key;
                }
            }
        }

        fn lessThan(self: *const Self, a_slot: u16, b_slot: u16, order: SortOrder) bool {
            const a = &self.entries[a_slot];
            const b = &self.entries[b_slot];
            return switch (order) {
                .artist => cmpOrder(&.{
                    cmpStrCi(a.effectiveArtist(), b.effectiveArtist()),
                    cmpStrCi(a.album.slice(), b.album.slice()),
                    std.math.order(a.disc_number, b.disc_number),
                    std.math.order(a.track_number, b.track_number),
                    cmpStrCi(a.title.slice(), b.title.slice()),
                    std.math.order(a.track_id, b.track_id),
                }),
                .album => cmpOrder(&.{
                    cmpStrCi(a.album.slice(), b.album.slice()),
                    std.math.order(a.disc_number, b.disc_number),
                    std.math.order(a.track_number, b.track_number),
                    cmpStrCi(a.title.slice(), b.title.slice()),
                    std.math.order(a.track_id, b.track_id),
                }),
                .track => cmpOrder(&.{
                    cmpStrCi(a.title.slice(), b.title.slice()),
                    cmpStrCi(a.artist.slice(), b.artist.slice()),
                    std.math.order(a.track_id, b.track_id),
                }),
                .genre => cmpOrder(&.{
                    cmpStrCi(a.genre.slice(), b.genre.slice()),
                    cmpStrCi(a.effectiveArtist(), b.effectiveArtist()),
                    cmpStrCi(a.album.slice(), b.album.slice()),
                    std.math.order(a.track_number, b.track_number),
                    std.math.order(a.track_id, b.track_id),
                }),
            };
        }
    };
}

fn isAllErased(bytes: []const u8) bool {
    for (bytes) |b| {
        if (b != 0xFF) return false;
    }
    return true;
}

fn cmpStrCi(a: []const u8, b: []const u8) std.math.Order {
    const n = @min(a.len, b.len);
    for (0..n) |i| {
        const ca = std.ascii.toLower(a[i]);
        const cb = std.ascii.toLower(b[i]);
        if (ca != cb) return std.math.order(ca, cb);
    }
    return std.math.order(a.len, b.len);
}

fn cmpOrder(orders: []const std.math.Order) bool {
    for (orders) |o| {
        if (o != .eq) return o == .lt;
    }
    return false;
}

fn basenameOf(path: []const u8) []const u8 {
    var last: usize = 0;
    for (path, 0..) |c, i| {
        if (c == '/' or c == '\\') last = i + 1;
    }
    return path[last..];
}

fn writeLenStr(buf: []u8, pos: *usize, s: []const u8) void {
    buf[pos.*] = @intCast(@min(s.len, 255));
    pos.* += 1;
    const n = @min(s.len, 255);
    @memcpy(buf[pos.* .. pos.* + n], s[0..n]);
    pos.* += n;
}

fn readLenStr(buf: []const u8, pos: *usize, out: anytype) bool {
    if (pos.* >= buf.len) return false;
    const n: usize = buf[pos.*];
    pos.* += 1;
    if (pos.* + n > buf.len) return false;
    out.set(buf[pos.* .. pos.* + n]);
    pos.* += n;
    return true;
}

fn encodeEntry(e: *const CatalogEntry, out: []u8) usize {
    var pos: usize = 0;
    std.mem.writeInt(u32, out[pos .. pos + 4][0..4], e.track_id, .little);
    pos += 4;
    std.mem.writeInt(u64, out[pos .. pos + 8][0..8], e.path_hash, .little);
    pos += 8;
    std.mem.writeInt(u32, out[pos .. pos + 4][0..4], e.mtime_sec, .little);
    pos += 4;
    std.mem.writeInt(u32, out[pos .. pos + 4][0..4], e.file_size, .little);
    pos += 4;
    std.mem.writeInt(u16, out[pos .. pos + 2][0..2], e.year, .little);
    pos += 2;
    std.mem.writeInt(u16, out[pos .. pos + 2][0..2], e.track_number, .little);
    pos += 2;
    std.mem.writeInt(u16, out[pos .. pos + 2][0..2], e.disc_number, .little);
    pos += 2;
    std.mem.writeInt(u32, out[pos .. pos + 4][0..4], e.duration_ms, .little);
    pos += 4;
    out[pos] = e.format;
    out[pos + 1] = e.flags;
    pos += 2;

    writeLenStr(out, &pos, e.path.slice());
    writeLenStr(out, &pos, e.title.slice());
    writeLenStr(out, &pos, e.artist.slice());
    writeLenStr(out, &pos, e.album_artist.slice());
    writeLenStr(out, &pos, e.album.slice());
    writeLenStr(out, &pos, e.genre.slice());
    return pos;
}

fn decodeEntry(buf: []const u8, out: *CatalogEntry) bool {
    if (buf.len < 32) return false;
    out.* = .{};
    var pos: usize = 0;
    out.track_id = std.mem.readInt(u32, buf[pos .. pos + 4][0..4], .little);
    pos += 4;
    out.path_hash = std.mem.readInt(u64, buf[pos .. pos + 8][0..8], .little);
    pos += 8;
    out.mtime_sec = std.mem.readInt(u32, buf[pos .. pos + 4][0..4], .little);
    pos += 4;
    out.file_size = std.mem.readInt(u32, buf[pos .. pos + 4][0..4], .little);
    pos += 4;
    out.year = std.mem.readInt(u16, buf[pos .. pos + 2][0..2], .little);
    pos += 2;
    out.track_number = std.mem.readInt(u16, buf[pos .. pos + 2][0..2], .little);
    pos += 2;
    out.disc_number = std.mem.readInt(u16, buf[pos .. pos + 2][0..2], .little);
    pos += 2;
    out.duration_ms = std.mem.readInt(u32, buf[pos .. pos + 4][0..4], .little);
    pos += 4;
    out.format = buf[pos];
    out.flags = buf[pos + 1];
    pos += 2;

    if (!readLenStr(buf, &pos, &out.path)) return false;
    if (!readLenStr(buf, &pos, &out.title)) return false;
    if (!readLenStr(buf, &pos, &out.artist)) return false;
    if (!readLenStr(buf, &pos, &out.album_artist)) return false;
    if (!readLenStr(buf, &pos, &out.album)) return false;
    if (!readLenStr(buf, &pos, &out.genre)) return false;
    return true;
}

const testing = std.testing;

fn makeMeta(title: []const u8, artist: []const u8, album: []const u8, genre: []const u8, track: u16) TrackMeta {
    var m: TrackMeta = .{};
    m.title.set(title);
    m.artist.set(artist);
    m.album.set(album);
    m.genre.set(genre);
    m.track_number = track;
    m.disc_number = 1;
    m.year = 2020;
    m.duration_ms = 180_000;
    return m;
}

test "Catalog incremental indexing, sorted Artist/Album/Track/Genre views, and flash remount" {
    var ram: RamStorage(8192, 1024) = .{};
    var cat: Catalog(16) = .{};
    try cat.initInPlace(ram.storage());
    const st0 = try cat.mount();
    try testing.expectEqual(@as(u16, 0), st0.live_tracks);

    const m1 = makeMeta("So What", "Miles Davis", "Kind of Blue", "Jazz", 1);
    const m2 = makeMeta("Freddie Freeloader", "Miles Davis", "Kind of Blue", "Jazz", 2);
    const m3 = makeMeta("Airbag", "Radiohead", "OK Computer", "Rock", 1);
    const m4 = makeMeta("Clair de Lune", "Debussy", "Suite Bergamasque", "Classical", 3);

    _ = try cat.upsertFromMeta("/music/kob/02.flac", 100, 5000, &m2);
    _ = try cat.upsertFromMeta("/music/okc/01.flac", 101, 4000, &m3);
    _ = try cat.upsertFromMeta("/music/deb/03.flac", 102, 3000, &m4);
    _ = try cat.upsertFromMeta("/music/kob/01.flac", 103, 5500, &m1);

    // Incremental change detection
    try testing.expect(!cat.needsUpdate("/music/kob/01.flac", 103, 5500));
    try testing.expect(cat.needsUpdate("/music/kob/01.flac", 104, 5500));
    try testing.expect(cat.needsUpdate("/music/new.flac", 1, 100));

    // Verify sorted Artist order: Debussy, Miles Davis (#1 then #2), Radiohead.
    const by_artist = cat.sortedView(.artist);
    try testing.expectEqual(@as(usize, 4), by_artist.len);
    try testing.expectEqualStrings("Debussy", cat.entries[by_artist[0]].artist.slice());
    try testing.expectEqualStrings("So What", cat.entries[by_artist[1]].title.slice());
    try testing.expectEqualStrings("Freddie Freeloader", cat.entries[by_artist[2]].title.slice());
    try testing.expectEqualStrings("Radiohead", cat.entries[by_artist[3]].artist.slice());

    // Verify sorted Track order: Airbag, Clair de Lune, Freddie Freeloader, So What.
    const by_track = cat.sortedView(.track);
    try testing.expectEqualStrings("Airbag", cat.entries[by_track[0]].title.slice());
    try testing.expectEqualStrings("Clair de Lune", cat.entries[by_track[1]].title.slice());
    try testing.expectEqualStrings("So What", cat.entries[by_track[3]].title.slice());

    // Verify Genre query
    var jazz_slots: [8]u16 = undefined;
    const jazz_n = cat.queryByGenre("jazz", &jazz_slots);
    try testing.expectEqual(@as(usize, 2), jazz_n);

    // Delete one track and remount fresh instance from the same flash storage.
    try testing.expect(try cat.deleteByPath("/music/okc/01.flac"));
    var cat2: Catalog(16) = .{};
    try cat2.initInPlace(ram.storage());
    const st1 = try cat2.mount();
    try testing.expectEqual(@as(u16, 3), st1.live_tracks);
    try testing.expect(!st1.recovered_from_torn_tail);
    try testing.expect(cat2.findByPath("/music/okc/01.flac") == null);
    try testing.expect(cat2.findByPath("/music/kob/01.flac") != null);
}

test "Catalog power-loss torn write recovery and atomic dual-bank compaction" {
    var ram: RamStorage(4096, 512) = .{};
    var cat: Catalog(16) = .{};
    try cat.initInPlace(ram.storage());
    _ = try cat.mount();

    const m1 = makeMeta("Track One", "Artist A", "Album 1", "Pop", 1);
    const m2 = makeMeta("Track Two", "Artist B", "Album 2", "Pop", 2);
    const m3 = makeMeta("Track Three", "Artist C", "Album 3", "Pop", 3);

    _ = try cat.upsertFromMeta("/a/1.flac", 10, 1000, &m1);
    _ = try cat.upsertFromMeta("/a/2.flac", 11, 1000, &m2);

    // Simulate power loss halfway through writing the 3rd record.
    ram.fail_on_write = ram.write_count;
    ram.torn_write_prefix = 20;
    try testing.expectError(error.IoFailure, cat.upsertFromMeta("/a/3.flac", 12, 1000, &m3));
    ram.fail_on_write = null;

    // Reboot & remount: must recover tracks 1 & 2 cleanly and detect torn tail.
    var recovered: Catalog(16) = .{};
    try recovered.initInPlace(ram.storage());
    const st = try recovered.mount();
    try testing.expect(st.recovered_from_torn_tail);
    try testing.expectEqual(@as(u16, 2), st.live_tracks);
    try testing.expect(recovered.findByPath("/a/1.flac") != null);
    try testing.expect(recovered.findByPath("/a/2.flac") != null);
    try testing.expect(recovered.findByPath("/a/3.flac") == null);

    // Next write automatically compacts to bank 1 and commits track 3 cleanly.
    _ = try recovered.upsertFromMeta("/a/3.flac", 12, 1000, &m3);
    try testing.expectEqual(@as(u8, 1), recovered.active_bank);
    try testing.expectEqual(@as(u32, 2), recovered.generation);

    // Simulate power failure mid-compaction before header commit: bank 1 must survive!
    ram.fail_on_write = ram.write_count + 1;
    ram.torn_write_prefix = 10;
    try testing.expectError(error.IoFailure, recovered.compact());
    ram.fail_on_write = null;

    var after_crash: Catalog(16) = .{};
    try after_crash.initInPlace(ram.storage());
    const st2 = try after_crash.mount();
    try testing.expectEqual(@as(u8, 1), st2.active_bank);
    try testing.expectEqual(@as(u32, 2), st2.generation);
    try testing.expectEqual(@as(u16, 3), st2.live_tracks);
}
