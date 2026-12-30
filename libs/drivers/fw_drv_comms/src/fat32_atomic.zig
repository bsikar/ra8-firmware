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
pub const OPT_TEMP_PREFIX = "~OPT";
pub const TEMP_EXT = "TMP";

const FSINFO_LEAD_SIG: u32 = 0x4161_5252;
const FSINFO_STRUC_SIG: u32 = 0x6141_7272;
const FSINFO_TRAIL_SIG: u32 = 0xAA55_0000;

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
                const clus = allocCluster(self.vol, false) catch |err| {
                    self.faulted = true;
                    return err;
                };
                self.first_cluster = clus;
                self.cur_cluster = clus;
                self.sector_in_cluster = 0;
                self.byte_in_sector = 0;
                self.stage_sector = @splat(0);
                // Persist first_cluster into temp_slot immediately upon allocating cluster #1
                // so power loss mid-write lets cleanupOrphanTemps() reclaim the entire chain.
                writeDirSlot(self.vol, self.temp_slot.lba, self.temp_slot.offset, &self.temp_short, 0x20, clus, 0) catch |err| {
                    self.faulted = true;
                    return err;
                };
                syncDevice(self.vol) catch |err| {
                    self.faulted = true;
                    return err;
                };
            } else if (self.sector_in_cluster >= self.vol.bpb.sectors_per_cluster) {
                const next_clus = allocCluster(self.vol, false) catch |err| {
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
            // Reclaim old file's cluster chain, remove temp entry, flush FSInfo, and sync.
            if (existing.first_cluster >= 2 and existing.first_cluster != self.first_cluster) {
                _ = freeClusterChain(self.vol, existing.first_cluster) catch {};
            }
            markDirSlotDeleted(self.vol, self.temp_slot.lba, self.temp_slot.offset) catch {};
            flushFsInfo(self.vol) catch {};
            syncDevice(self.vol) catch {};
            replaced = true;
        } else {
            // Single-sector atomic rename of temp slot -> final 8.3 name.
            writeDirSlot(self.vol, self.temp_slot.lba, self.temp_slot.offset, &self.final_short, 0x20, self.first_cluster, self.bytes_written) catch |err| {
                self.abort();
                return err;
            };
            flushFsInfo(self.vol) catch {};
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
        if (self.first_cluster >= 2) {
            _ = freeClusterChain(self.vol, self.first_cluster) catch {};
        }
        markDirSlotDeleted(self.vol, self.temp_slot.lba, self.temp_slot.offset) catch {};
        flushFsInfo(self.vol) catch {};
        syncDevice(self.vol) catch {};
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

/// Crash-recovery sweep: reclaim any orphaned `~TMP*.TMP` or `~OPT*.TMP` temp files
/// and free their cluster chains.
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
            const lba = std.math.add(u32, base_lba, s) catch return AtomicError.BadCluster;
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
                    if (cleaned > 0) flushFsInfo(vol) catch {};
                    try syncDevice(vol);
                    return cleaned;
                }
                if (ent[0] == 0xE5 or ent[11] == 0x0F or (ent[11] & 0x18) != 0) continue;

                const is_orphan = (std.mem.eql(u8, ent[0..4], TEMP_PREFIX) or
                    std.mem.eql(u8, ent[0..4], OPT_TEMP_PREFIX)) and
                    std.mem.eql(u8, ent[8..11], TEMP_EXT);
                if (is_orphan) {
                    const clus_hi: u32 = std.mem.readInt(u16, ent[20..22], .little);
                    const clus_lo: u32 = std.mem.readInt(u16, ent[26..28], .little);
                    const first_clus = (clus_hi << 16) | clus_lo;
                    if (first_clus >= 2) {
                        _ = freeClusterChain(vol, first_clus) catch {};
                    }
                    ent[0] = 0xE5;
                    dirty = true;
                    cleaned += 1;
                }
            }
            if (dirty) {
                vol.io.writeSector(vol.io.ptr, lba, &sec) catch return AtomicError.IoFailed;
            }
        }
        cur = try vol.nextCluster(cluster);
    }
    if (cleaned > 0) flushFsInfo(vol) catch {};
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

fn flushFsInfo(vol: *Fat32Volume) AtomicError!void {
    const lba = vol.fsinfo_lba orelse return;
    vol.io.readSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
    const lead = std.mem.readInt(u32, vol.sector_buf[0..4], .little);
    const struc = std.mem.readInt(u32, vol.sector_buf[484..488], .little);
    const trail = std.mem.readInt(u32, vol.sector_buf[508..512], .little);
    if (lead != FSINFO_LEAD_SIG or struc != FSINFO_STRUC_SIG or trail != FSINFO_TRAIL_SIG) return;

    std.mem.writeInt(u32, vol.sector_buf[488..492], vol.free_count_hint, .little);
    std.mem.writeInt(u32, vol.sector_buf[492..496], vol.next_free_hint, .little);
    vol.io.writeSector(vol.io.ptr, lba, &vol.sector_buf) catch return AtomicError.IoFailed;
}

/// Allocate one free cluster starting from `vol.next_free_hint` (honoring FSInfo
/// `FSI_Nxt_Free` with wrap-around and FAT-sector caching). Only zero-fills the
/// allocated cluster when `zero_fill` is true (required for directory clusters;
/// skipped for file data clusters that are about to be overwritten).
fn allocCluster(vol: *Fat32Volume, zero_fill: bool) AtomicError!u32 {
    const total = vol.bpb.total_clusters;
    if (total == 0) return AtomicError.DiskFull;
    const start_idx: u32 = if (vol.next_free_hint >= 2 and vol.next_free_hint - 2 < total)
        vol.next_free_hint - 2
    else
        0;

    var cached_lba: ?u32 = null;
    var checked: u32 = 0;
    while (checked < total) : (checked += 1) {
        const idx: u32 = if (total - start_idx > checked)
            start_idx + checked
        else
            checked - (total - start_idx);
        const clus = std.math.add(u32, idx, 2) catch return AtomicError.BadCluster;
        if (clus == vol.bpb.root_cluster) continue;

        const fat_byte_off: u64 = @as(u64, clus) * 4;
        const fat_sector_off: u32 = @intCast(fat_byte_off / SECTOR_SIZE);
        const entry_off: usize = @intCast(fat_byte_off % SECTOR_SIZE);
        if (fat_sector_off >= vol.bpb.fat_size_sectors) return AtomicError.BadCluster;
        const fat_lba = std.math.add(u32, vol.bpb.fat_start_lba, fat_sector_off) catch
            return AtomicError.BadCluster;

        if (cached_lba == null or cached_lba.? != fat_lba) {
            vol.io.readSector(vol.io.ptr, fat_lba, &vol.sector_buf) catch
                return AtomicError.IoFailed;
            cached_lba = fat_lba;
        }
        const raw = std.mem.readInt(u32, vol.sector_buf[entry_off..][0..4], .little) & 0x0FFF_FFFF;
        if (raw == 0) {
            try writeFatEntryAll(vol, clus, 0x0FFF_FFFF);
            const next_idx = if (idx + 1 < total) idx + 1 else 0;
            vol.next_free_hint = std.math.add(u32, next_idx, 2) catch 2;
            if (vol.free_count_hint != 0xFFFF_FFFF and vol.free_count_hint > 0) {
                vol.free_count_hint -= 1;
            }
            if (zero_fill) {
                const base_lba = try vol.bpb.clusterToLba(clus);
                const zero_sec: [SECTOR_SIZE]u8 = @splat(0);
                var s: u32 = 0;
                while (s < vol.bpb.sectors_per_cluster) : (s += 1) {
                    const sec_lba = std.math.add(u32, base_lba, s) catch return AtomicError.BadCluster;
                    vol.io.writeSector(vol.io.ptr, sec_lba, &zero_sec) catch return AtomicError.IoFailed;
                }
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
        if (clus >= 2 and clus < vol.next_free_hint) {
            vol.next_free_hint = clus;
        }
        if (vol.free_count_hint != 0xFFFF_FFFF) {
            if (vol.free_count_hint < vol.bpb.total_clusters) {
                vol.free_count_hint += 1;
            } else {
                vol.free_count_hint = 0xFFFF_FFFF;
            }
        }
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
    var slow: ?u32 = dir_cluster;
    var last_cluster: u32 = dir_cluster;
    var steps: u32 = 0;
    while (cur) |cluster| {
        steps += 1;
        if (steps > fat32.MAX_CHAIN_STEPS) return AtomicError.ClusterLoopDetected;
        last_cluster = cluster;
        const base_lba = try vol.bpb.clusterToLba(cluster);
        var s: u32 = 0;
        while (s < vol.bpb.sectors_per_cluster) : (s += 1) {
            const lba = std.math.add(u32, base_lba, s) catch return AtomicError.BadCluster;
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
        if ((steps & 1) == 0) {
            if (slow) |sl| {
                slow = try vol.nextCluster(sl);
            }
        }
        if (cur != null and slow != null and cur.? == slow.?) {
            return AtomicError.ClusterLoopDetected;
        }
    }
    // Existing directory chain is full: extend with a freshly zero-filled cluster.
    if (steps >= fat32.MAX_CHAIN_STEPS) return AtomicError.DirectoryFull;
    const new_cluster = try allocCluster(vol, true);
    // Flush zeroed directory cluster before linking it into the directory chain.
    syncDevice(vol) catch |err| {
        _ = freeClusterChain(vol, new_cluster) catch {};
        return err;
    };
    writeFatEntryAll(vol, last_cluster, new_cluster) catch |err| {
        _ = freeClusterChain(vol, new_cluster) catch {};
        return err;
    };
    const new_base_lba = try vol.bpb.clusterToLba(new_cluster);
    return .{
        .lba = new_base_lba,
        .offset = 0,
        .first_cluster = 0,
        .file_size = 0,
        .is_dir = false,
    };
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

test "AtomicFileWriter stages multi-cluster file, verifies read-back CRC-32, and atomically renames" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    const free_before = try comms.fat32_atomic.countFreeClusters(&vol);

    var payload: [1200]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @intCast((i * 37 + 11) & 0xFF);
    const expected_crc = std.hash.Crc32.hash(&payload);

    var writer = try comms.AtomicFileWriter.begin(&vol, "/", "BOOK01.EPU", 1);
    try writer.write(payload[0..400]);
    try writer.write(payload[400..950]);
    try writer.write(payload[950..]);
    const receipt = try writer.commit(.{ .expected_crc32 = expected_crc, .verify_readback = true });

    try testing.expectEqual(@as(u32, 1200), receipt.bytes_written);
    try testing.expectEqual(expected_crc, receipt.crc32);
    try testing.expect(!receipt.replaced_existing);
    try testing.expect(disk.sync_calls >= 2);

    // Verify both FAT copies stay identical and 3 clusters (1200 / 512 ceil) are consumed.
    try testing.expectEqualSlices(u8, &disk.sectors[2], &disk.sectors[4]);
    try testing.expectEqualSlices(u8, &disk.sectors[3], &disk.sectors[5]);
    const free_after = try comms.fat32_atomic.countFreeClusters(&vol);
    try testing.expectEqual(free_before - 3, free_after);

    // Verify committed file reads back byte-for-byte with matching CRC-32 and no leftover temp entry.
    const on_disk_crc = try comms.fat32_atomic.verifyFileCrc32(&vol, "/BOOK01.EPU");
    try testing.expectEqual(expected_crc, on_disk_crc);

    var entries_buf: [8]comms.DirEntry = undefined;
    const entries = try vol.listDir(vol.bpb.root_cluster, &entries_buf);
    try testing.expectEqual(@as(usize, 1), entries.len);
    try testing.expectEqualStrings("BOOK01.EPU", entries[0].name());
}

test "AtomicFileWriter replaces existing file atomically and reclaims old cluster chain" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });

    // Commit v1 (2 clusters = 700 bytes).
    const v1: [700]u8 = @splat('A');
    var w1 = try comms.AtomicFileWriter.begin(&vol, "/", "CONFIG.BIN", 10);
    try w1.write(&v1);
    const r1 = try w1.commit(.{});
    const free_after_v1 = try comms.fat32_atomic.countFreeClusters(&vol);

    // Replace with v2 (1 cluster = 200 bytes) -> old 2 clusters freed, net +1 free cluster!
    const v2: [200]u8 = @splat('Z');
    const crc_v2 = std.hash.Crc32.hash(&v2);
    var w2 = try comms.AtomicFileWriter.begin(&vol, "/", "CONFIG.BIN", 11);
    try w2.write(&v2);
    const r2 = try w2.commit(.{ .expected_crc32 = crc_v2 });

    try testing.expect(r2.replaced_existing);
    try testing.expect(r2.first_cluster != r1.first_cluster);
    try testing.expectEqual(free_after_v1 + 1, try comms.fat32_atomic.countFreeClusters(&vol));
    try testing.expectEqual(crc_v2, try comms.fat32_atomic.verifyFileCrc32(&vol, "/CONFIG.BIN"));
}

test "AtomicFileWriter rolls back on read-back CRC mismatch or expected CRC mismatch leaving original intact" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });

    const orig = "ORIGINAL-SAFE-PAYLOAD";
    const orig_crc = std.hash.Crc32.hash(orig);
    var w0 = try comms.AtomicFileWriter.begin(&vol, "/", "STATE.DAT", 1);
    try w0.write(orig);
    _ = try w0.commit(.{});
    const free_baseline = try comms.fat32_atomic.countFreeClusters(&vol);

    // 1. Expected CRC mismatch aborts cleanly and frees staged clusters.
    var w_bad_exp = try comms.AtomicFileWriter.begin(&vol, "/", "STATE.DAT", 2);
    try w_bad_exp.write("NEW-UNVERIFIED-DATA");
    try testing.expectError(
        comms.AtomicError.CrcMismatch,
        w_bad_exp.commit(.{ .expected_crc32 = 0xDEAD_BEEF }),
    );
    try testing.expectEqual(free_baseline, try comms.fat32_atomic.countFreeClusters(&vol));
    try testing.expectEqual(orig_crc, try comms.fat32_atomic.verifyFileCrc32(&vol, "/STATE.DAT"));

    // 2. Simulated silent storage bit-flip during read-back verification triggers rollback!
    var w_flip = try comms.AtomicFileWriter.begin(&vol, "/", "STATE.DAT", 3);
    try w_flip.write("FRESH-DATA-CORRUPTED-ON-FLASH");
    const staged_lba = try vol.bpb.clusterToLba(w_flip.first_cluster);
    disk.corrupt_read_lba = staged_lba;
    try testing.expectError(comms.AtomicError.CrcMismatch, w_flip.commit(.{ .verify_readback = true }));
    disk.corrupt_read_lba = null;

    // Original file and free cluster count are 100% preserved!
    try testing.expectEqual(free_baseline, try comms.fat32_atomic.countFreeClusters(&vol));
    try testing.expectEqual(orig_crc, try comms.fat32_atomic.verifyFileCrc32(&vol, "/STATE.DAT"));
}

test "AtomicFileWriter refuses write-protected disk, invalid 8.3 names, and reclaims orphan temps after crash" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });

    // Write-protected guard.
    disk.write_protected = true;
    try testing.expectError(comms.AtomicError.WriteProtected, comms.AtomicFileWriter.begin(&vol, "/", "A.TXT", 1));
    disk.write_protected = false;

    // Invalid 8.3 filename rejection.
    try testing.expectError(comms.AtomicError.InvalidFileName, comms.AtomicFileWriter.begin(&vol, "/", "toolongname.txt", 1));
    try testing.expectError(comms.AtomicError.InvalidFileName, comms.AtomicFileWriter.begin(&vol, "/", "../evil.bin", 1));

    // Simulate sudden power loss mid-write (never calling commit or abort, no manual dir poke).
    const free_before = try comms.fat32_atomic.countFreeClusters(&vol);
    var crashed = try comms.AtomicFileWriter.begin(&vol, "/", "BOOK.EPU", 42);
    const partial: [600]u8 = @splat('X');
    try crashed.write(&partial);
    // Cluster #1 must already be persisted in the on-disk temp dir entry so crash recovery works.
    const lba = crashed.temp_slot.lba;
    const off = crashed.temp_slot.offset;
    const clus_hi: u32 = std.mem.readInt(u16, disk.sectors[lba][off + 20 ..][0..2], .little);
    const clus_lo: u32 = std.mem.readInt(u16, disk.sectors[lba][off + 26 ..][0..2], .little);
    try testing.expectEqual(crashed.first_cluster, (clus_hi << 16) | clus_lo);
    try testing.expectEqual(free_before - 2, try comms.fat32_atomic.countFreeClusters(&vol));

    // Crash recovery sweep reclaims the orphaned ~TMP002A.TMP entry and frees all its clusters!
    const cleaned = try comms.fat32_atomic.cleanupOrphanTemps(&vol, "/");
    try testing.expectEqual(@as(u32, 1), cleaned);
    try testing.expectEqual(free_before, try comms.fat32_atomic.countFreeClusters(&vol));
}

test "cleanupOrphanTemps reclaims both ~TMP*.TMP and ~OPT*.TMP orphan chains in subdirs (RA8FW-2511)" {
    var disk = WritableFat32Disk.initFormatted();
    // Create /BOOKS directory at cluster 3.
    disk.setFatBoth(3, 0x0FFF_FFFF);
    const root_lba: usize = 6; // cluster 2
    @memcpy(disk.sectors[root_lba][0..11], "BOOKS      ");
    disk.sectors[root_lba][11] = 0x10;
    std.mem.writeInt(u16, disk.sectors[root_lba][26..28], 3, .little);

    // Plant an orphaned ~OPT0007.TMP (clusters 4 -> 5) inside /BOOKS (cluster 3 -> LBA 7).
    disk.setFatBoth(4, 5);
    disk.setFatBoth(5, 0x0FFF_FFFF);
    const books_lba: usize = 7;
    @memcpy(disk.sectors[books_lba][0..11], "~OPT0007TMP");
    disk.sectors[books_lba][11] = 0x20;
    std.mem.writeInt(u16, disk.sectors[books_lba][26..28], 4, .little);
    std.mem.writeInt(u32, disk.sectors[books_lba][28..32], 1024, .little);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    const free_with_opt = try comms.fat32_atomic.countFreeClusters(&vol);

    // Also stage a crashed ~TMP writer inside /BOOKS (2 clusters, power lost before commit).
    var crashed = try comms.AtomicFileWriter.begin(&vol, "/BOOKS", "NOVEL.EPU", 9);
    const data: [700]u8 = @splat('K');
    try crashed.write(&data);
    try testing.expectEqual(free_with_opt - 2, try comms.fat32_atomic.countFreeClusters(&vol));

    const cleaned = try comms.fat32_atomic.cleanupOrphanTemps(&vol, "/BOOKS");
    try testing.expectEqual(@as(u32, 2), cleaned);
    // Both ~OPT0007.TMP (2 clusters) and ~TMP0009.TMP (2 clusters) are reclaimed!
    try testing.expectEqual(free_with_opt + 2, try comms.fat32_atomic.countFreeClusters(&vol));
}

test "AtomicFileWriter extends directory cluster chain when existing dir cluster is full (RA8FW-2511)" {
    var disk = WritableFat32Disk.initFormattedSized(64, 1, false);
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });

    // With sectors_per_cluster = 1, cluster 2 holds 16 32-byte dir slots.
    // Creating 18 files must extend root dir with a second zero-filled cluster.
    var idx: u16 = 0;
    while (idx < 18) : (idx += 1) {
        var name_buf: [12]u8 = undefined;
        const name = std.fmt.bufPrint(&name_buf, "F{d:0>2}.TXT", .{idx}) catch unreachable;
        var w = try comms.AtomicFileWriter.begin(&vol, "/", name, idx);
        var payload: [16]u8 = @splat(@intCast('A' + (idx % 26)));
        try w.write(&payload);
        _ = try w.commit(.{ .verify_readback = true });
    }

    // Root directory cluster 2 must now link to an extension cluster.
    const next_dir_clus = try vol.nextCluster(vol.bpb.root_cluster);
    try testing.expect(next_dir_clus != null);

    var entries_buf: [24]comms.DirEntry = undefined;
    const entries = try vol.listDir(vol.bpb.root_cluster, &entries_buf);
    try testing.expectEqual(@as(usize, 18), entries.len);

    // Verify files in the extension cluster are readable with exact CRC-32.
    var expected_17: [16]u8 = @splat(@intCast('A' + (17 % 26)));
    try testing.expectEqual(
        std.hash.Crc32.hash(&expected_17),
        try comms.fat32_atomic.verifyFileCrc32(&vol, "/F17.TXT"),
    );
}

test "AtomicFileWriter.abort syncs device, reclaims clusters, and updates FSInfo (RA8FW-2511)" {
    var disk = WritableFat32Disk.initFormattedSized(32, 1, true);
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    const free_before = try comms.fat32_atomic.countFreeClusters(&vol);

    var w = try comms.AtomicFileWriter.begin(&vol, "/", "ABORTED.BIN", 7);
    const payload: [800]u8 = @splat(0x5A);
    try w.write(&payload);
    try testing.expectEqual(free_before - 2, try comms.fat32_atomic.countFreeClusters(&vol));

    const syncs_before_abort = disk.sync_calls;
    w.abort();

    // abort() must flush device cache via syncHardware and reclaim all clusters.
    try testing.expect(disk.sync_calls > syncs_before_abort);
    try testing.expectEqual(free_before, try comms.fat32_atomic.countFreeClusters(&vol));

    // FSInfo on disk must reflect restored free_count and lowered next_free hint.
    const fsi_free = std.mem.readInt(u32, disk.sectors[1][488..492], .little);
    const fsi_next = std.mem.readInt(u32, disk.sectors[1][492..496], .little);
    try testing.expectEqual(free_before, fsi_free);
    try testing.expectEqual(@as(u32, 3), fsi_next);
}

test "allocCluster honors FSInfo next_free, persists updates across remount, wraps around, and skips data zero-fill (RA8FW-2511)" {
    // 64 sectors, sectors_per_cluster = 2, valid FSInfo at LBA 1.
    var disk = WritableFat32Disk.initFormattedSized(64, 2, true);
    // Point FSInfo next_free to cluster 12 (with clusters 3..11 still free, simulating high watermark).
    std.mem.writeInt(u32, disk.sectors[1][492..496], 12, .little);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    try testing.expectEqual(@as(?u32, 1), vol.fsinfo_lba);
    try testing.expectEqual(@as(u32, 12), vol.next_free_hint);
    const free_before = try comms.fat32_atomic.countFreeClusters(&vol);
    std.mem.writeInt(u32, disk.sectors[1][488..492], free_before, .little);
    vol.free_count_hint = free_before;

    // Write a 1-cluster (1024-byte = 2-sector) file; track writes to the allocated cluster's LBAs.
    const clus12_lba = try vol.bpb.clusterToLba(12);
    disk.track_range_start = clus12_lba;
    disk.track_range_end = clus12_lba + 2;
    disk.tracked_writes = 0;

    var buf: [1024]u8 = undefined;
    for (&buf, 0..) |*b, i| b.* = @intCast((i * 13 + 7) & 0xFF);
    var w1 = try comms.AtomicFileWriter.begin(&vol, "/", "HINT1.BIN", 1);
    try w1.write(&buf);
    const r1 = try w1.commit(.{ .verify_readback = true });

    // Must allocate cluster 12 directly from FSInfo hint and write each data sector ONCE (no zero-fill!).
    try testing.expectEqual(@as(u32, 12), r1.first_cluster);
    try testing.expectEqual(@as(u32, 2), disk.tracked_writes);
    try testing.expectEqual(@as(u32, 13), std.mem.readInt(u32, disk.sectors[1][492..496], .little));
    try testing.expectEqual(free_before - 1, std.mem.readInt(u32, disk.sectors[1][488..492], .little));

    // Remount and verify persisted FSInfo next_free = 13 is honored.
    var vol2 = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    try testing.expectEqual(@as(u32, 13), vol2.next_free_hint);
    var w2 = try comms.AtomicFileWriter.begin(&vol2, "/", "HINT2.BIN", 2);
    try w2.write("HELLO");
    const r2 = try w2.commit(.{ .verify_readback = true });
    try testing.expectEqual(@as(u32, 13), r2.first_cluster);

    // Hint at last cluster when last cluster is already occupied must wrap around to cluster 3.
    const last_clus = vol2.bpb.total_clusters + 1;
    disk.setFatBoth(last_clus, 0x0FFF_FFFF);
    vol2.next_free_hint = last_clus;
    var w3 = try comms.AtomicFileWriter.begin(&vol2, "/", "WRAP.BIN", 3);
    try w3.write("WRAP");
    const r3 = try w3.commit(.{ .verify_readback = true });
    try testing.expectEqual(@as(u32, 3), r3.first_cluster);
}

test "fat32_atomic guards against u32 total_clusters and fat_start_lba overflow without panicking" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    vol.bpb.fat_start_lba = std.math.maxInt(u32);
    vol.bpb.fat_size_sectors = 16;
    vol.bpb.total_clusters = std.math.maxInt(u32);
    // Cluster 128 has fat_sector_off = 1 -> fat_start_lba + 1 overflows u32 -> BadCluster.
    try testing.expectError(comms.Fat32Error.BadCluster, vol.nextCluster(128));
    // total_clusters = maxInt(u32) with fat_size_sectors = 0 must not overflow total_clusters + 2.
    vol.bpb.fat_size_sectors = 0;
    try testing.expectError(comms.Fat32Error.BadCluster, comms.fat32_atomic.countFreeClusters(&vol));
}

const comms = @import("root.zig");
const testing = std.testing;

const WritableFat32Disk = struct {
    sectors: [64][comms.SECTOR_SIZE]u8 = @splat(@splat(0)),
    active_sectors: u32 = 32,
    inserted: bool = true,
    write_protected: bool = false,
    sync_calls: u32 = 0,
    corrupt_read_lba: ?u32 = null,
    fail_write_after: ?u32 = null,
    writes_seen: u32 = 0,
    track_range_start: u32 = 0,
    track_range_end: u32 = 0,
    tracked_writes: u32 = 0,

    fn initFormatted() WritableFat32Disk {
        return initFormattedSized(32, 1, false);
    }

    fn initFormattedSized(total_sectors: u32, spc: u8, with_fsinfo: bool) WritableFat32Disk {
        var d = WritableFat32Disk{ .active_sectors = total_sectors };
        // Superfloppy FAT32 BPB at LBA 0:
        // reserved=2, num_fats=2, fat_size=2 -> data starts at LBA 6.
        var bpb = &d.sectors[0];
        std.mem.writeInt(u16, bpb[11..13], 512, .little);
        bpb[13] = spc; // sectors_per_cluster
        std.mem.writeInt(u16, bpb[14..16], 2, .little); // reserved_sectors
        bpb[16] = 2; // num_fats
        std.mem.writeInt(u32, bpb[32..36], total_sectors, .little); // total_sectors
        std.mem.writeInt(u32, bpb[36..40], 2, .little); // fat_size_sectors
        std.mem.writeInt(u32, bpb[44..48], 2, .little); // root_cluster
        if (with_fsinfo) {
            std.mem.writeInt(u16, bpb[48..50], 1, .little); // FSInfo at LBA 1
            const total_clusters = (total_sectors - 6) / spc;
            var fsi = &d.sectors[1];
            std.mem.writeInt(u32, fsi[0..4], FSINFO_LEAD_SIG, .little);
            std.mem.writeInt(u32, fsi[484..488], FSINFO_STRUC_SIG, .little);
            std.mem.writeInt(u32, fsi[488..492], total_clusters - 1, .little); // cluster 2 used by root
            std.mem.writeInt(u32, fsi[492..496], 3, .little); // next_free = 3
            std.mem.writeInt(u32, fsi[508..512], FSINFO_TRAIL_SIG, .little);
        }
        bpb[510] = 0x55;
        bpb[511] = 0xAA;

        // Reserve FAT[0], FAT[1], FAT[2] (root dir) in both FAT copies.
        d.setFatBoth(0, 0x0FFF_FFF8);
        d.setFatBoth(1, 0x0FFF_FFFF);
        d.setFatBoth(2, 0x0FFF_FFFF);
        return d;
    }

    fn setFatBoth(self: *WritableFat32Disk, cluster: u32, val: u32) void {
        const sec_off = (cluster * 4) / 512;
        const ent_off = (cluster * 4) % 512;
        std.mem.writeInt(u32, self.sectors[2 + sec_off][ent_off..][0..4], val, .little);
        std.mem.writeInt(u32, self.sectors[4 + sec_off][ent_off..][0..4], val, .little);
    }

    fn io(self: *WritableFat32Disk) comms.BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = isInsertedFn,
            .isWriteProtected = isWriteProtectedFn,
            .readCidCsd = readCidCsdFn,
            .readSector = readSectorFn,
            .writeSector = writeSectorFn,
            .syncHardware = syncHardwareFn,
        };
    }

    fn isInsertedFn(raw: *anyopaque) bool {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        return self.inserted;
    }

    fn isWriteProtectedFn(raw: *anyopaque) bool {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        return self.write_protected;
    }

    fn readCidCsdFn(_: *anyopaque, cid: *[16]u8, csd: *[16]u8) comms.BusError!void {
        @memset(cid, 0);
        @memset(csd, 0);
    }

    fn readSectorFn(raw: *anyopaque, lba: u32, out: *[comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        if (lba >= self.active_sectors) return comms.BusError.OutOfRange;
        out.* = self.sectors[lba];
        if (self.corrupt_read_lba) |bad_lba| {
            if (lba == bad_lba) out[7] ^= 0xFF; // simulated silent bit-flip on read-back!
        }
    }

    fn writeSectorFn(raw: *anyopaque, lba: u32, data: *const [comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        if (self.write_protected) return comms.BusError.WriteProtected;
        if (lba >= self.active_sectors) return comms.BusError.OutOfRange;
        if (self.fail_write_after) |limit| {
            if (self.writes_seen >= limit) return comms.BusError.IoError;
        }
        self.writes_seen += 1;
        if (lba >= self.track_range_start and lba < self.track_range_end) {
            self.tracked_writes += 1;
        }
        self.sectors[lba] = data.*;
    }

    fn syncHardwareFn(raw: *anyopaque) comms.BusError!void {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        self.sync_calls += 1;
    }
};
