//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap atomic FAT32 temp-file writer, rename/replace commit, read-back
//! IEEE CRC-32 verification, rollback on torn write/mismatch, and orphan temp
//! crash-recovery reclaimer over `Fat32Volume` / `bus.BlockIo`.

const std = @import("std");
const bus_mod = @import("bus.zig");
const fat32 = @import("fat32.zig");

const SECTOR_SIZE = bus_mod.SECTOR_SIZE;
const Fat32Volume = fat32.Fat32Volume;
const Fat32Error = fat32.Fat32Error;

pub const TEMP_PREFIX = "~TMP";
pub const TEMP_EXT = "TMP";

pub const AtomicError = Fat32Error || error{
    WriteProtected,
    DiskFull,
    CrcMismatch,
    InvalidFileName,
    DirectoryFull,
    NotOpen,
    AlreadyFinalized,
    Faulted,
};

pub const CommitOptions = struct {
    /// If provided, commit verifies computed CRC-32 matches `expected_crc32` before renaming.
    expected_crc32: ?u32 = null,
    /// Re-read every written byte back from `BlockIo` and verify CRC-32 before atomic rename.
    verify_readback: bool = true,
};

pub const CommitReceipt = struct {
    bytes_written: u32,
    crc32: u32,
    first_cluster: u32,
    replaced_existing: bool,
};

const DirSlot = struct {
    lba: u32,
    offset: usize,
    first_cluster: u32,
    file_size: u32,
    is_dir: bool,
};

/// Encode an ASCII 8.3 FAT filename (e.g. `"BOOK01.EPU"` -> `"BOOK01  EPU"`).
/// Rejects path separators, empty stems, spaces, wildcards, and >8.3 lengths.
pub fn encodeShortName83(name: []const u8, out: *[11]u8) AtomicError!void {
    if (name.len == 0 or name.len > 12) return AtomicError.InvalidFileName;
    if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) return AtomicError.InvalidFileName;

    const dot = std.mem.indexOfScalar(u8, name, '.');
    const stem = if (dot) |d| name[0..d] else name;
    const ext = if (dot) |d| name[d + 1 ..] else "";
    if (stem.len == 0 or stem.len > 8 or ext.len > 3) return AtomicError.InvalidFileName;
    if (dot != null and std.mem.indexOfScalar(u8, ext, '.') != null) return AtomicError.InvalidFileName;

    @memset(out, ' ');
    for (stem, 0..) |ch, i| {
        if (!isValidFat83Char(ch)) return AtomicError.InvalidFileName;
        out[i] = std.ascii.toUpper(ch);
    }
    for (ext, 0..) |ch, i| {
        if (!isValidFat83Char(ch)) return AtomicError.InvalidFileName;
        out[8 + i] = std.ascii.toUpper(ch);
    }
}

/// Zero-heap atomic FAT32 file writer:
/// 1. Stages payload into a fresh cluster chain owned by a `~TMPxxxx.TMP` entry.
/// 2. Computes incremental IEEE CRC-32 during streaming writes.
/// 3. Flushes + issues `syncHardware` barrier + performs full read-back CRC-32 check.
/// 4. Atomically updates/renames the target directory entry in a single sector write,
///    syncs, and reclaims old/temp clusters. On any failure, rolls back cleanly leaving
///    any pre-existing target file completely untouched.
pub const AtomicFileWriter = struct {
    vol: *Fat32Volume,
    dir_cluster: u32,
    final_short: [11]u8,
    temp_short: [11]u8,
    temp_slot: DirSlot,

    first_cluster: u32 = 0,
    cur_cluster: u32 = 0,
    sector_in_cluster: u32 = 0,
    byte_in_sector: usize = 0,
    stage_sector: [SECTOR_SIZE]u8 = @splat(0),
    bytes_written: u32 = 0,
    crc: std.hash.Crc32 = std.hash.Crc32.init(),

    open: bool = false,
    finalized: bool = false,
    faulted: bool = false,

    pub fn begin(
        vol: *Fat32Volume,
        dir_path: []const u8,
        final_name: []const u8,
        temp_seq: u16,
    ) AtomicError!AtomicFileWriter {
        try checkWritable(vol);

        var final_short: [11]u8 = undefined;
        try encodeShortName83(final_name, &final_short);

        const dir_ent = try vol.statPath(dir_path);
        if (!dir_ent.is_dir) return AtomicError.NotADirectory;

        // Build unique `~TMPxxxx.TMP` name guaranteed distinct from `final_short`.
        var temp_name_buf: [12]u8 = undefined;
        const temp_name = std.fmt.bufPrint(&temp_name_buf, "~TMP{X:0>4}.TMP", .{temp_seq}) catch
            return AtomicError.InvalidFileName;
        var temp_short: [11]u8 = undefined;
        try encodeShortName83(temp_name, &temp_short);
        if (std.mem.eql(u8, &temp_short, &final_short)) return AtomicError.InvalidFileName;

        // Ensure target name is not an existing directory.
        if (try findEntryInDir(vol, dir_ent.first_cluster, &final_short)) |existing| {
            if (existing.is_dir) return AtomicError.IsADirectory;
        }

        const slot = try reserveFreeDirSlot(vol, dir_ent.first_cluster);
        try writeDirSlot(vol, slot.lba, slot.offset, &temp_short, 0x20, 0, 0);

        return .{
            .vol = vol,
            .dir_cluster = dir_ent.first_cluster,
            .final_short = final_short,
            .temp_short = temp_short,
            .temp_slot = slot,
            .open = true,
        };
    }

    pub fn write(self: *AtomicFileWriter, data: []const u8) AtomicError!void {
        if (!self.open) return AtomicError.NotOpen;
        if (self.finalized) return AtomicError.AlreadyFinalized;
        if (self.faulted) return AtomicError.Faulted;
        if (data.len == 0) return;

        checkWritable(self.vol) catch |err| {
            self.faulted = true;
            return err;
        };

        var off: usize = 0;
        while (off < data.len) {
            if (self.cur_cluster == 0) {
                const clus = allocCluster(self.vol) catch |err| {
                    self.faulted = true;
                    return err;
                };
                self.first_cluster = clus;
                self.cur_cluster = clus;
                self.sector_in_cluster = 0;
                self.byte_in_sector = 0;
                self.stage_sector = @splat(0);
            } else if (self.sector_in_cluster >= self.vol.bpb.sectors_per_cluster) {
                const next_clus = allocCluster(self.vol) catch |err| {
                    self.faulted = true;
                    return err;
                };
                writeFatEntryAll(self.vol, self.cur_cluster, next_clus) catch |err| {
                    _ = freeClusterChain(self.vol, next_clus) catch {};
                    self.faulted = true;
                    return err;
                };
                self.cur_cluster = next_clus;
                self.sector_in_cluster = 0;
                self.byte_in_sector = 0;
                self.stage_sector = @splat(0);
            }

            const space = SECTOR_SIZE - self.byte_in_sector;
            const take = @min(space, data.len - off);
            @memcpy(self.stage_sector[self.byte_in_sector .. self.byte_in_sector + take], data[off .. off + take]);
            self.crc.update(data[off .. off + take]);
            self.byte_in_sector += take;
            self.bytes_written += @intCast(take);
            off += take;

            if (self.byte_in_sector == SECTOR_SIZE) {
                self.flushStageSector() catch |err| {
                    self.faulted = true;
                    return err;
                };
                self.byte_in_sector = 0;
                self.sector_in_cluster += 1;
                self.stage_sector = @splat(0);
            }
        }
    }

    pub fn currentCrc32(self: *const AtomicFileWriter) u32 {
        return self.crc.final();
    }

    /// Flush, sync barrier, verify read-back + expected CRC-32, and atomically commit/rename.
    pub fn commit(self: *AtomicFileWriter, opts: CommitOptions) AtomicError!CommitReceipt {
        if (!self.open) return AtomicError.NotOpen;
        if (self.finalized) return AtomicError.AlreadyFinalized;
        if (self.faulted) {
            self.abort();
            return AtomicError.Faulted;
        }

        checkWritable(self.vol) catch |err| {
            self.abort();
            return err;
        };

        // 1. Flush any partial trailing sector.
        if (self.byte_in_sector > 0) {
            self.flushStageSector() catch |err| {
                self.abort();
                return err;
            };
        }

        // 2. Persist temp entry metadata and issue hardware write barrier BEFORE verification/rename.
        writeDirSlot(self.vol, self.temp_slot.lba, self.temp_slot.offset, &self.temp_short, 0x20, self.first_cluster, self.bytes_written) catch |err| {
            self.abort();
            return err;
        };
        syncDevice(self.vol) catch |err| {
            self.abort();
            return err;
        };

        // 3. Verify streaming CRC-32 against expected value and full read-back from BlockIo.
        const stream_crc = self.crc.final();
        if (opts.expected_crc32) |exp| {
            if (stream_crc != exp) {
                self.abort();
                return AtomicError.CrcMismatch;
            }
        }
        if (opts.verify_readback) {
            const disk_crc = computeChainCrc32(self.vol, self.first_cluster, self.bytes_written) catch |err| {
                self.abort();
                return err;
            };
            if (disk_crc != stream_crc) {
                self.abort();
                return AtomicError.CrcMismatch;
            }
        }

        // 4. Atomic single-sector directory commit: replace existing entry in-place OR rename temp slot.
        const existing_opt = findEntryInDir(self.vol, self.dir_cluster, &self.final_short) catch |err| {
            self.abort();
            return err;
        };

        var replaced = false;
        if (existing_opt) |existing| {
            if (existing.is_dir) {
                self.abort();
                return AtomicError.IsADirectory;
            }
            // Single-sector atomic swap of final entry to point at verified new cluster chain.
            writeDirSlot(self.vol, existing.lba, existing.offset, &self.final_short, 0x20, self.first_cluster, self.bytes_written) catch |err| {
                self.abort();
                return err;
            };
            syncDevice(self.vol) catch {};
            // Remove temp directory entry and reclaim old file's cluster chain.
            markDirSlotDeleted(self.vol, self.temp_slot.lba, self.temp_slot.offset) catch {};
            if (existing.first_cluster >= 2 and existing.first_cluster != self.first_cluster) {
                _ = freeClusterChain(self.vol, existing.first_cluster) catch {};
            }
            replaced = true;
        } else {
            // Single-sector atomic rename of temp slot -> final 8.3 name.
            writeDirSlot(self.vol, self.temp_slot.lba, self.temp_slot.offset, &self.final_short, 0x20, self.first_cluster, self.bytes_written) catch |err| {
                self.abort();
                return err;
            };
            syncDevice(self.vol) catch {};
        }

        self.finalized = true;
        self.open = false;
        return .{
            .bytes_written = self.bytes_written,
            .crc32 = stream_crc,
            .first_cluster = self.first_cluster,
            .replaced_existing = replaced,
        };
    }

    /// Roll back staged temp entry and reclaim all allocated clusters; original file untouched.
    pub fn abort(self: *AtomicFileWriter) void {
        if (self.finalized) return;
        markDirSlotDeleted(self.vol, self.temp_slot.lba, self.temp_slot.offset) catch {};
        if (self.first_cluster >= 2) {
            _ = freeClusterChain(self.vol, self.first_cluster) catch {};
        }
        self.first_cluster = 0;
        self.cur_cluster = 0;
        self.open = false;
        self.finalized = true;
    }

    fn flushStageSector(self: *AtomicFileWriter) AtomicError!void {
        const base_lba = try self.vol.bpb.clusterToLba(self.cur_cluster);
        self.vol.io.writeSector(self.vol.io.ptr, base_lba + self.sector_in_cluster, &self.stage_sector) catch
            return AtomicError.IoFailed;
    }
};

/// Compute streaming IEEE CRC-32 of a committed FAT32 file on disk.
pub fn verifyFileCrc32(vol: *Fat32Volume, abs_path: []const u8) Fat32Error!u32 {
    var file = try vol.openFile(abs_path);
    var crc = std.hash.Crc32.init();
    var buf: [256]u8 = undefined;
    while (true) {
        const n = try file.read(&buf);
        if (n == 0) break;
        crc.update(buf[0..n]);
    }
    return crc.final();
}

/// Crash-recovery sweep: reclaim any orphaned `~TMP*.TMP` temp files and free their clusters.
pub fn cleanupOrphanTemps(vol: *Fat32Volume, dir_path: []const u8) AtomicError!u32 {
    try checkWritable(vol);
    const dir_ent = try vol.statPath(dir_path);
    if (!dir_ent.is_dir) return AtomicError.NotADirectory;

    var cleaned: u32 = 0;
    var cur: ?u32 = dir_ent.first_cluster;
    var steps: u32 = 0;

    while (cur) |cluster| {
        steps += 1;
        if (steps > fat32.MAX_CHAIN_STEPS) return AtomicError.ClusterLoopDetected;

        const base_lba = try vol.bpb.clusterToLba(cluster);
        var s: u32 = 0;
        while (s < vol.bpb.sectors_per_cluster) : (s += 1) {
            const lba = base_lba + s;
            var sec: [SECTOR_SIZE]u8 = undefined;
            vol.io.readSector(vol.io.ptr, lba, &sec) catch return AtomicError.IoFailed;

            var dirty = false;
            var off: usize = 0;
            while (off < SECTOR_SIZE) : (off += 32) {
                const ent = sec[off .. off + 32];
                if (ent[0] == 0x00) {
                    if (dirty) {
                        vol.io.writeSector(vol.io.ptr, lba, &sec) catch return AtomicError.IoFailed;
                    }
                    try syncDevice(vol);
                    return cleaned;
                }
                if (ent[0] == 0xE5 or ent[11] == 0x0F or (ent[11] & 0x18) != 0) continue;

                if (std.mem.eql(u8, ent[0..4], TEMP_PREFIX) and std.mem.eql(u8, ent[8..11], TEMP_EXT)) {
                    const clus_hi: u32 = std.mem.readInt(u16, ent[20..22], .little);
                    const clus_lo: u32 = std.mem.readInt(u16, ent[26..28], .little);
                    const first_clus = (clus_hi << 16) | clus_lo;
                    ent[0] = 0xE5;
                    dirty = true;
                    if (first_clus >= 2) {
                        _ = freeClusterChain(vol, first_clus) catch {};
                    }
                    cleaned += 1;
                }
            }
            if (dirty) {
                vol.io.writeSector(vol.io.ptr, lba, &sec) catch return AtomicError.IoFailed;
            }
        }
        cur = try vol.nextCluster(cluster);
    }
    try syncDevice(vol);
    return cleaned;
}

/// Count free clusters currently available in FAT copy 0 (for tests & capacity checks).
pub fn countFreeClusters(vol: *Fat32Volume) Fat32Error!u32 {
    var free_count: u32 = 0;
    var idx: u32 = 0;
    while (idx < vol.bpb.total_clusters) : (idx += 1) {
        const clus = std.math.add(u32, idx, 2) catch return Fat32Error.BadCluster;
        if (try readFatRaw(vol, clus) == 0) free_count += 1;
    }
    return free_count;
}

// ---------------------------------------------------------------------------
// Internal FAT32 write & verification helpers
// ---------------------------------------------------------------------------

fn checkWritable(vol: *const Fat32Volume) AtomicError!void {
    if (!vol.io.isCardInserted(vol.io.ptr)) return AtomicError.IoFailed;
    if (vol.io.isWriteProtected(vol.io.ptr)) return AtomicError.WriteProtected;
}

fn syncDevice(vol: *Fat32Volume) AtomicError!void {
    if (vol.io.syncHardware) |sync_fn| {
        sync_fn(vol.io.ptr) catch return AtomicError.IoFailed;
    }
}

fn readFatRaw(vol: *Fat32Volume, cluster: u32) Fat32Error!u32 {
    const fat_byte_off: u64 = @as(u64, cluster) * 4;
    const fat_sector_off: u32 = @intCast(fat_byte_off / SECTOR_SIZE);
    const entry_off: usize = @intCast(fat_byte_off % SECTOR_SIZE);
    if (fat_sector_off >= vol.bpb.fat_size_sectors) return Fat32Error.BadCluster;
    const fat_lba = std.math.add(u32, vol.bpb.fat_start_lba, fat_sector_off) catch
        return Fat32Error.BadCluster;

    vol.io.readSector(vol.io.ptr, fat_lba, &vol.sector_buf) catch
        return Fat32Error.IoFailed;
    return std.mem.readInt(u32, vol.sector_buf[entry_off..][0..4], .little) & 0x0FFF_FFFF;
}

fn writeFatEntryAll(vol: *Fat32Volume, cluster: u32, value_28: u32) AtomicError!void {
    const fat_byte_off: u64 = @as(u64, cluster) * 4;
    const fat_sector_off: u32 = @intCast(fat_byte_off / SECTOR_SIZE);
    const entry_off: usize = @intCast(fat_byte_off % SECTOR_SIZE);
    if (fat_sector_off >= vol.bpb.fat_size_sectors) return AtomicError.BadCluster;

    var fat_idx: u32 = 0;
    while (fat_idx < vol.bpb.num_fats) : (fat_idx += 1) {
        const fat_span = std.math.mul(u32, fat_idx, vol.bpb.fat_size_sectors) catch
            return AtomicError.BadCluster;
        const fat_base = std.math.add(u32, vol.bpb.fat_start_lba, fat_span) catch
            return AtomicError.BadCluster;
        const lba = std.math.add(u32, fat_base, fat_sector_off) catch
            return AtomicError.BadCluster;
        vol.io.readSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
        const old = std.mem.readInt(u32, vol.sector_buf[entry_off..][0..4], .little);
        const updated = (old & 0xF000_0000) | (value_28 & 0x0FFF_FFFF);
        std.mem.writeInt(u32, vol.sector_buf[entry_off..][0..4], updated, .little);
        vol.io.writeSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
    }
}

fn allocCluster(vol: *Fat32Volume) AtomicError!u32 {
    var idx: u32 = 0;
    while (idx < vol.bpb.total_clusters) : (idx += 1) {
        const clus = std.math.add(u32, idx, 2) catch return AtomicError.BadCluster;
        if (clus == vol.bpb.root_cluster) continue;
        if ((try readFatRaw(vol, clus)) == 0) {
            try writeFatEntryAll(vol, clus, 0x0FFF_FFFF);
            const base_lba = try vol.bpb.clusterToLba(clus);
            const zero_sec: [SECTOR_SIZE]u8 = @splat(0);
            var s: u32 = 0;
            while (s < vol.bpb.sectors_per_cluster) : (s += 1) {
                const sec_lba = std.math.add(u32, base_lba, s) catch return AtomicError.BadCluster;
                vol.io.writeSector(vol.io.ptr, sec_lba, &zero_sec) catch return AtomicError.IoFailed;
            }
            return clus;
        }
    }
    return AtomicError.DiskFull;
}

fn freeClusterChain(vol: *Fat32Volume, start_cluster: u32) AtomicError!u32 {
    var freed: u32 = 0;
    var cur: ?u32 = start_cluster;
    var steps: u32 = 0;
    while (cur) |clus| {
        steps += 1;
        if (steps > fat32.MAX_CHAIN_STEPS) return AtomicError.ClusterLoopDetected;
        const next = vol.nextCluster(clus) catch null;
        try writeFatEntryAll(vol, clus, 0);
        freed += 1;
        cur = next;
    }
    return freed;
}

fn computeChainCrc32(vol: *Fat32Volume, first_cluster: u32, file_size: u32) AtomicError!u32 {
    var crc = std.hash.Crc32.init();
    if (file_size == 0) return crc.final();

    var cur: ?u32 = first_cluster;
    var rem: u32 = file_size;
    var steps: u32 = 0;

    while (rem > 0) {
        const clus = cur orelse return AtomicError.BadCluster;
        steps += 1;
        if (steps > fat32.MAX_CHAIN_STEPS) return AtomicError.ClusterLoopDetected;

        const base_lba = try vol.bpb.clusterToLba(clus);
        var s: u32 = 0;
        while (s < vol.bpb.sectors_per_cluster and rem > 0) : (s += 1) {
            vol.io.readSector(vol.io.ptr, base_lba + s, &vol.sector_buf) catch return AtomicError.IoFailed;
            const take: usize = @intCast(@min(rem, @as(u32, SECTOR_SIZE)));
            crc.update(vol.sector_buf[0..take]);
            rem -= @intCast(take);
        }
        if (rem > 0) {
            cur = try vol.nextCluster(clus);
        }
    }
    return crc.final();
}

fn findEntryInDir(vol: *Fat32Volume, dir_cluster: u32, short_11: *const [11]u8) AtomicError!?DirSlot {
    var cur: ?u32 = dir_cluster;
    var steps: u32 = 0;
    while (cur) |cluster| {
        steps += 1;
        if (steps > fat32.MAX_CHAIN_STEPS) return AtomicError.ClusterLoopDetected;
        const base_lba = try vol.bpb.clusterToLba(cluster);
        var s: u32 = 0;
        while (s < vol.bpb.sectors_per_cluster) : (s += 1) {
            const lba = base_lba + s;
            vol.io.readSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
            var off: usize = 0;
            while (off < SECTOR_SIZE) : (off += 32) {
                const ent = vol.sector_buf[off .. off + 32];
                if (ent[0] == 0x00) return null;
                if (ent[0] == 0xE5 or ent[11] == 0x0F or (ent[11] & 0x08) != 0) continue;
                if (std.mem.eql(u8, ent[0..11], short_11)) {
                    const hi: u32 = std.mem.readInt(u16, ent[20..22], .little);
                    const lo: u32 = std.mem.readInt(u16, ent[26..28], .little);
                    return .{
                        .lba = lba,
                        .offset = off,
                        .first_cluster = (hi << 16) | lo,
                        .file_size = std.mem.readInt(u32, ent[28..32], .little),
                        .is_dir = (ent[11] & 0x10) != 0,
                    };
                }
            }
        }
        cur = try vol.nextCluster(cluster);
    }
    return null;
}

fn reserveFreeDirSlot(vol: *Fat32Volume, dir_cluster: u32) AtomicError!DirSlot {
    var cur: ?u32 = dir_cluster;
    var steps: u32 = 0;
    while (cur) |cluster| {
        steps += 1;
        if (steps > fat32.MAX_CHAIN_STEPS) return AtomicError.ClusterLoopDetected;
        const base_lba = try vol.bpb.clusterToLba(cluster);
        var s: u32 = 0;
        while (s < vol.bpb.sectors_per_cluster) : (s += 1) {
            const lba = base_lba + s;
            vol.io.readSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
            var off: usize = 0;
            while (off < SECTOR_SIZE) : (off += 32) {
                const first = vol.sector_buf[off];
                if (first == 0x00 or first == 0xE5) {
                    return .{
                        .lba = lba,
                        .offset = off,
                        .first_cluster = 0,
                        .file_size = 0,
                        .is_dir = false,
                    };
                }
            }
        }
        cur = try vol.nextCluster(cluster);
    }
    return AtomicError.DirectoryFull;
}

fn writeDirSlot(
    vol: *Fat32Volume,
    lba: u32,
    offset: usize,
    short_11: *const [11]u8,
    attr: u8,
    first_cluster: u32,
    file_size: u32,
) AtomicError!void {
    vol.io.readSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
    const ent = vol.sector_buf[offset .. offset + 32];
    @memset(ent, 0);
    @memcpy(ent[0..11], short_11);
    ent[11] = attr;
    std.mem.writeInt(u16, ent[20..22], @intCast((first_cluster >> 16) & 0xFFFF), .little);
    std.mem.writeInt(u16, ent[26..28], @intCast(first_cluster & 0xFFFF), .little);
    std.mem.writeInt(u32, ent[28..32], file_size, .little);
    vol.io.writeSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
}

fn markDirSlotDeleted(vol: *Fat32Volume, lba: u32, offset: usize) AtomicError!void {
    vol.io.readSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
    vol.sector_buf[offset] = 0xE5;
    vol.io.writeSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
}

fn isValidFat83Char(ch: u8) bool {
    if (ch <= 0x20 or ch >= 0x7F) return false;
    return switch (ch) {
        '"', '*', '/', ':', '<', '>', '?', '\\', '|', '+', ',', ';', '=', '[', ']' => false,
        else => true,
    };
}
