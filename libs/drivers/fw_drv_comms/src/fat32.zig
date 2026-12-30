//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap FAT32 read-only filesystem walker over `bus.BlockIo`:
//! - MBR partition table + FAT32 BPB parser & validator
//! - FAT32 cluster-chain walker with loop/cycle detection
//! - 8.3 short name + VFAT Long File Name (LFN) UCS-2 reconstruction & checksum verification
//! - Multi-level path lookup and zero-heap streaming `Fat32File` reader.

const std = @import("std");
const bus_mod = @import("bus.zig");

const BlockIo = bus_mod.BlockIo;
const SECTOR_SIZE = bus_mod.SECTOR_SIZE;

pub const MAX_NAME_LEN: usize = 128;
pub const MAX_CHAIN_STEPS: u32 = 16_384;

pub const Fat32Error = error{
    IoFailed,
    InvalidBootSector,
    UnsupportedSectorSize,
    InvalidBpb,
    BadCluster,
    ClusterLoopDetected,
    InvalidPath,
    NotFound,
    NotADirectory,
    IsADirectory,
};

pub const DirEntry = struct {
    name_buf: [MAX_NAME_LEN]u8 = @splat(0),
    name_len: u8 = 0,
    is_dir: bool = false,
    first_cluster: u32 = 0,
    file_size: u32 = 0,

    pub fn name(self: *const DirEntry) []const u8 {
        return self.name_buf[0..self.name_len];
    }
};

pub const Fat32Bpb = struct {
    partition_lba: u32 = 0,
    bytes_per_sector: u16 = 512,
    sectors_per_cluster: u8 = 1,
    reserved_sectors: u16 = 0,
    num_fats: u8 = 0,
    fat_size_sectors: u32 = 0,
    root_cluster: u32 = 2,
    total_sectors: u32 = 0,
    fat_start_lba: u32 = 0,
    data_start_lba: u32 = 0,
    total_clusters: u32 = 0,
    fsinfo_sector: u16 = 0,

    pub fn clusterToLba(self: Fat32Bpb, cluster: u32) Fat32Error!u32 {
        if (cluster < 2 or cluster - 2 >= self.total_clusters) return Fat32Error.BadCluster;
        const offset = std.math.mul(u32, cluster - 2, @as(u32, self.sectors_per_cluster)) catch
            return Fat32Error.BadCluster;
        return std.math.add(u32, self.data_start_lba, offset) catch Fat32Error.BadCluster;
    }

    pub fn clusterSizeBytes(self: Fat32Bpb) u32 {
        return @as(u32, self.sectors_per_cluster) * SECTOR_SIZE;
    }
};

pub const MountOptions = struct {
    /// Set `false` for compact synthetic host-test FAT32 images (< 65525 clusters).
    enforce_min_fat32_clusters: bool = true,
};

pub const Fat32Volume = struct {
    io: BlockIo,
    bpb: Fat32Bpb = .{},
    sector_buf: [SECTOR_SIZE]u8 = @splat(0),
    fsinfo_lba: ?u32 = null,
    next_free_hint: u32 = 2,
    free_count_hint: u32 = 0xFFFF_FFFF,

    /// Mount a FAT32 filesystem from either an MBR partition (`0x0B`/`0x0C`) or
    /// a superfloppy BPB directly at LBA 0.
    pub fn mount(io: BlockIo, opts: MountOptions) Fat32Error!Fat32Volume {
        var vol = Fat32Volume{ .io = io };
        vol.io.readSector(vol.io.ptr, 0, &vol.sector_buf) catch return Fat32Error.IoFailed;

        if (vol.sector_buf[510] != 0x55 or vol.sector_buf[511] != 0xAA) {
            return Fat32Error.InvalidBootSector;
        }

        // Try direct BPB at LBA 0 first; if not a valid FAT32 BPB, scan MBR partition entries.
        if (parseBpb(&vol.sector_buf, 0, opts)) |bpb| {
            vol.bpb = bpb;
            vol.loadFsInfo();
            return vol;
        } else |_| {}

        const part_lba = findMbrFat32Partition(&vol.sector_buf) orelse return Fat32Error.InvalidBootSector;
        vol.io.readSector(vol.io.ptr, part_lba, &vol.sector_buf) catch return Fat32Error.IoFailed;
        vol.bpb = try parseBpb(&vol.sector_buf, part_lba, opts);
        vol.loadFsInfo();
        return vol;
    }

    /// Load advisory FSInfo sector (`FSI_Free_Count` and `FSI_Nxt_Free`) if declared
    /// in the BPB and all three FAT32 FSInfo signatures match (MS FAT spec sec. 5).
    fn loadFsInfo(self: *Fat32Volume) void {
        const fsi_sec = self.bpb.fsinfo_sector;
        if (fsi_sec == 0 or fsi_sec == 0xFFFF or fsi_sec >= self.bpb.reserved_sectors) return;
        const lba = std.math.add(u32, self.bpb.partition_lba, fsi_sec) catch return;
        self.io.readSector(self.io.ptr, lba, &self.sector_buf) catch return;
        const lead = std.mem.readInt(u32, self.sector_buf[0..4], .little);
        const struc = std.mem.readInt(u32, self.sector_buf[484..488], .little);
        const trail = std.mem.readInt(u32, self.sector_buf[508..512], .little);
        if (lead != 0x4161_5252 or struc != 0x6141_7272 or trail != 0xAA55_0000) return;

        self.fsinfo_lba = lba;
        const free_cnt = std.mem.readInt(u32, self.sector_buf[488..492], .little);
        if (free_cnt != 0xFFFF_FFFF and free_cnt <= self.bpb.total_clusters) {
            self.free_count_hint = free_cnt;
        }
        const nxt_free = std.mem.readInt(u32, self.sector_buf[492..496], .little);
        if (nxt_free >= 2 and nxt_free - 2 < self.bpb.total_clusters) {
            self.next_free_hint = nxt_free;
        }
    }

    /// Look up the next cluster in the FAT32 table (`null` on end-of-chain).
    pub fn nextCluster(self: *Fat32Volume, cluster: u32) Fat32Error!?u32 {
        if (cluster < 2 or cluster - 2 >= self.bpb.total_clusters) return Fat32Error.BadCluster;
        const fat_byte_off: u64 = @as(u64, cluster) * 4;
        const fat_sector_off: u32 = @intCast(fat_byte_off / SECTOR_SIZE);
        const entry_off: usize = @intCast(fat_byte_off % SECTOR_SIZE);
        if (fat_sector_off >= self.bpb.fat_size_sectors) return Fat32Error.BadCluster;
        const fat_lba = std.math.add(u32, self.bpb.fat_start_lba, fat_sector_off) catch
            return Fat32Error.BadCluster;

        self.io.readSector(self.io.ptr, fat_lba, &self.sector_buf) catch
            return Fat32Error.IoFailed;
        const raw = std.mem.readInt(u32, self.sector_buf[entry_off..][0..4], .little) & 0x0FFF_FFFF;

        if (raw >= 0x0FFF_FFF8) return null; // End of cluster chain
        if (raw == 0 or raw == 1 or raw == 0x0FFF_FFF7) return Fat32Error.BadCluster;
        if (raw - 2 >= self.bpb.total_clusters) return Fat32Error.BadCluster;
        return raw;
    }

    /// Walk all entries in the directory starting at `dir_cluster` (use `bpb.root_cluster`
    /// for root), reconstructing VFAT LFN names and verifying 8.3 checksums.
    pub fn listDir(self: *Fat32Volume, dir_cluster: u32, out: []DirEntry) Fat32Error![]DirEntry {
        var count: usize = 0;
        var lfn = LfnAccumulator{};

        var cur: ?u32 = dir_cluster;
        var slow: ?u32 = dir_cluster;
        var steps: u32 = 0;

        while (cur) |cluster| {
            steps += 1;
            if (steps > MAX_CHAIN_STEPS) return Fat32Error.ClusterLoopDetected;

            const base_lba = try self.bpb.clusterToLba(cluster);
            var s: u32 = 0;
            while (s < self.bpb.sectors_per_cluster) : (s += 1) {
                self.io.readSector(self.io.ptr, base_lba + s, &self.sector_buf) catch
                    return Fat32Error.IoFailed;

                var off: usize = 0;
                while (off < SECTOR_SIZE) : (off += 32) {
                    const ent = self.sector_buf[off .. off + 32];
                    const first = ent[0];
                    if (first == 0x00) {
                        return out[0..count]; // End of directory
                    }
                    if (first == 0xE5) {
                        lfn.reset();
                        continue;
                    }
                    const attr = ent[11];
                    if (attr == 0x0F) {
                        lfn.feed(ent);
                        continue;
                    }
                    // Skip volume label entries.
                    if ((attr & 0x08) != 0) {
                        lfn.reset();
                        continue;
                    }

                    const is_dir = (attr & 0x10) != 0;
                    const clus_hi: u32 = std.mem.readInt(u16, ent[20..22], .little);
                    const clus_lo: u32 = std.mem.readInt(u16, ent[26..28], .little);
                    const first_cluster = (clus_hi << 16) | clus_lo;
                    const file_size = std.mem.readInt(u32, ent[28..32], .little);

                    var item = DirEntry{
                        .is_dir = is_dir,
                        .first_cluster = first_cluster,
                        .file_size = file_size,
                    };

                    const csum = lfnChecksum(ent[0..11]);
                    if (lfn.finalize(csum, &item.name_buf)) |lfn_len| {
                        item.name_len = lfn_len;
                    } else {
                        item.name_len = decodeShortName(ent[0..11], &item.name_buf);
                    }
                    lfn.reset();

                    // Skip dot entries `.` and `..`.
                    if (std.mem.eql(u8, item.name(), ".") or std.mem.eql(u8, item.name(), "..")) {
                        continue;
                    }

                    if (count < out.len) {
                        out[count] = item;
                        count += 1;
                    }
                }
            }

            cur = try self.nextCluster(cluster);
            // Floyd tortoise/hare cycle check for zero-heap loop detection.
            if ((steps & 1) == 0) {
                if (slow) |sl| {
                    slow = try self.nextCluster(sl);
                }
            }
            if (cur != null and slow != null and cur.? == slow.?) {
                return Fat32Error.ClusterLoopDetected;
            }
        }
        return out[0..count];
    }

    /// Stream directory entries across all clusters looking for `target_name`
    /// case-insensitively without any fixed entry-count buffer cap (RA8FW-2514).
    fn findEntry(self: *Fat32Volume, dir_cluster: u32, target_name: []const u8) Fat32Error!?DirEntry {
        var lfn = LfnAccumulator{};
        var cur: ?u32 = dir_cluster;
        var slow: ?u32 = dir_cluster;
        var steps: u32 = 0;

        while (cur) |cluster| {
            steps += 1;
            if (steps > MAX_CHAIN_STEPS) return Fat32Error.ClusterLoopDetected;

            const base_lba = try self.bpb.clusterToLba(cluster);
            var s: u32 = 0;
            while (s < self.bpb.sectors_per_cluster) : (s += 1) {
                self.io.readSector(self.io.ptr, base_lba + s, &self.sector_buf) catch
                    return Fat32Error.IoFailed;

                var off: usize = 0;
                while (off < SECTOR_SIZE) : (off += 32) {
                    const ent = self.sector_buf[off .. off + 32];
                    const first = ent[0];
                    if (first == 0x00) return null;
                    if (first == 0xE5) {
                        lfn.reset();
                        continue;
                    }
                    const attr = ent[11];
                    if (attr == 0x0F) {
                        lfn.feed(ent);
                        continue;
                    }
                    if ((attr & 0x08) != 0) {
                        lfn.reset();
                        continue;
                    }

                    const is_dir = (attr & 0x10) != 0;
                    const clus_hi: u32 = std.mem.readInt(u16, ent[20..22], .little);
                    const clus_lo: u32 = std.mem.readInt(u16, ent[26..28], .little);
                    const first_cluster = (clus_hi << 16) | clus_lo;
                    const file_size = std.mem.readInt(u32, ent[28..32], .little);

                    var item = DirEntry{
                        .is_dir = is_dir,
                        .first_cluster = first_cluster,
                        .file_size = file_size,
                    };
                    const csum = lfnChecksum(ent[0..11]);
                    if (lfn.finalize(csum, &item.name_buf)) |lfn_len| {
                        item.name_len = lfn_len;
                    } else {
                        item.name_len = decodeShortName(ent[0..11], &item.name_buf);
                    }
                    lfn.reset();

                    if (std.mem.eql(u8, item.name(), ".") or std.mem.eql(u8, item.name(), "..")) {
                        continue;
                    }
                    if (std.ascii.eqlIgnoreCase(item.name(), target_name)) {
                        return item;
                    }
                }
            }

            cur = try self.nextCluster(cluster);
            if ((steps & 1) == 0) {
                if (slow) |sl| {
                    slow = try self.nextCluster(sl);
                }
            }
            if (cur != null and slow != null and cur.? == slow.?) {
                return Fat32Error.ClusterLoopDetected;
            }
        }
        return null;
    }

    /// Resolve an absolute FAT32 path (e.g. `"/books/Frankenstein.epub"`) case-insensitively.
    pub fn statPath(self: *Fat32Volume, abs_path: []const u8) Fat32Error!DirEntry {
        if (abs_path.len == 0 or abs_path[0] != '/') return Fat32Error.InvalidPath;

        var cur_cluster = self.bpb.root_cluster;
        var cur_entry = DirEntry{
            .is_dir = true,
            .first_cluster = cur_cluster,
            .file_size = 0,
        };
        cur_entry.name_buf[0] = '/';
        cur_entry.name_len = 1;

        var it = std.mem.splitScalar(u8, abs_path[1..], '/');

        while (it.next()) |seg| {
            if (seg.len == 0) continue;
            if (std.mem.eql(u8, seg, ".") or std.mem.eql(u8, seg, "..")) return Fat32Error.InvalidPath;
            if (!cur_entry.is_dir) return Fat32Error.NotADirectory;

            const next = (try self.findEntry(cur_cluster, seg)) orelse return Fat32Error.NotFound;
            cur_entry = next;
            cur_cluster = next.first_cluster;
        }
        return cur_entry;
    }

    /// Open a regular file by path for zero-heap streaming reads.
    pub fn openFile(self: *Fat32Volume, abs_path: []const u8) Fat32Error!Fat32File {
        const entry = try self.statPath(abs_path);
        if (entry.is_dir) return Fat32Error.IsADirectory;
        return .{
            .vol = self,
            .first_cluster = entry.first_cluster,
            .cur_cluster = if (entry.file_size > 0) entry.first_cluster else null,
            .slow_cluster = if (entry.file_size > 0) entry.first_cluster else null,
            .file_size = entry.file_size,
        };
    }
};

/// Zero-heap streaming reader over a FAT32 file cluster chain.
pub const Fat32File = struct {
    vol: *Fat32Volume,
    first_cluster: u32,
    cur_cluster: ?u32,
    slow_cluster: ?u32,
    cluster_steps: u32 = 0,
    sector_in_cluster: u32 = 0,
    byte_in_sector: usize = 0,
    file_size: u32 = 0,
    bytes_read: u32 = 0,

    pub fn size(self: *const Fat32File) u32 {
        return self.file_size;
    }

    pub fn read(self: *Fat32File, out: []u8) Fat32Error!usize {
        if (out.len == 0 or self.bytes_read >= self.file_size) return 0;

        var total: usize = 0;
        while (total < out.len and self.bytes_read < self.file_size) {
            const clus = self.cur_cluster orelse return Fat32Error.BadCluster;
            const base_lba = try self.vol.bpb.clusterToLba(clus);
            self.vol.io.readSector(
                self.vol.io.ptr,
                base_lba + self.sector_in_cluster,
                &self.vol.sector_buf,
            ) catch return Fat32Error.IoFailed;

            const rem_file: usize = @intCast(self.file_size - self.bytes_read);
            const rem_sec: usize = SECTOR_SIZE - self.byte_in_sector;
            const take: usize = @min(@min(out.len - total, rem_file), rem_sec);
            @memcpy(out[total .. total + take], self.vol.sector_buf[self.byte_in_sector .. self.byte_in_sector + take]);

            total += take;
            self.bytes_read += @intCast(take);
            self.byte_in_sector += take;

            if (self.byte_in_sector >= SECTOR_SIZE) {
                self.byte_in_sector = 0;
                self.sector_in_cluster += 1;
                if (self.sector_in_cluster >= self.vol.bpb.sectors_per_cluster) {
                    self.sector_in_cluster = 0;
                    self.cluster_steps += 1;
                    if (self.cluster_steps > MAX_CHAIN_STEPS) return Fat32Error.ClusterLoopDetected;
                    self.cur_cluster = try self.vol.nextCluster(clus);
                    if ((self.cluster_steps & 1) == 0) {
                        if (self.slow_cluster) |sl| {
                            self.slow_cluster = try self.vol.nextCluster(sl);
                        }
                    }
                    if (self.cur_cluster != null and self.slow_cluster != null and self.cur_cluster.? == self.slow_cluster.?) {
                        return Fat32Error.ClusterLoopDetected;
                    }
                }
            }
        }
        return total;
    }
};

pub fn lfnChecksum(short_11: []const u8) u8 {
    var sum: u8 = 0;
    for (short_11[0..11]) |b| {
        sum = ((sum & 1) << 7) +% (sum >> 1) +% b;
    }
    return sum;
}

const LfnAccumulator = struct {
    active: bool = false,
    expected_seq: u8 = 0,
    checksum: u8 = 0,
    ucs2: [MAX_NAME_LEN]u16 = @splat(0),
    max_len: usize = 0,

    fn reset(self: *LfnAccumulator) void {
        self.active = false;
        self.expected_seq = 0;
        self.max_len = 0;
    }

    fn feed(self: *LfnAccumulator, ent: []const u8) void {
        const ord = ent[0];
        const seq = ord & 0x1F;
        if (seq == 0 or seq > 20) {
            self.reset();
            return;
        }
        const is_last = (ord & 0x40) != 0;
        const csum = ent[13];

        if (is_last) {
            self.active = true;
            self.expected_seq = seq;
            self.checksum = csum;
            self.ucs2 = @splat(0);
            self.max_len = 0;
        } else if (!self.active or seq != self.expected_seq or csum != self.checksum) {
            self.reset();
            return;
        }

        const base_idx: usize = @as(usize, seq - 1) * 13;
        const offsets = [_]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };
        for (offsets, 0..) |off, k| {
            const idx = base_idx + k;
            if (idx >= self.ucs2.len) break;
            const code = std.mem.readInt(u16, ent[off..][0..2], .little);
            if (code == 0x0000 or code == 0xFFFF) {
                if (idx > self.max_len and code == 0x0000) {
                    self.max_len = idx;
                }
                break;
            }
            self.ucs2[idx] = code;
            if (idx + 1 > self.max_len) self.max_len = idx + 1;
        }
        self.expected_seq = seq - 1;
    }

    fn finalize(self: *const LfnAccumulator, expected_csum: u8, out: *[MAX_NAME_LEN]u8) ?u8 {
        if (!self.active or self.expected_seq != 0 or self.checksum != expected_csum or self.max_len == 0) {
            return null;
        }
        var dst: usize = 0;
        for (self.ucs2[0..self.max_len]) |cu| {
            if (cu == 0) break;
            const cp: u21 = if (cu < 0xD800 or cu > 0xDFFF) cu else '?';
            var enc: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(cp, &enc) catch 1;
            if (dst + n > out.len) break;
            @memcpy(out[dst .. dst + n], enc[0..n]);
            dst += n;
        }
        return if (dst > 0) @intCast(dst) else null;
    }
};

fn decodeShortName(short_11: []const u8, out: *[MAX_NAME_LEN]u8) u8 {
    var dst: usize = 0;
    const base = std.mem.trimEnd(u8, short_11[0..8], " ");
    const ext = std.mem.trimEnd(u8, short_11[8..11], " ");
    for (base) |ch| {
        if (dst < out.len) {
            out[dst] = ch;
            dst += 1;
        }
    }
    if (ext.len > 0 and dst < out.len) {
        out[dst] = '.';
        dst += 1;
        for (ext) |ch| {
            if (dst < out.len) {
                out[dst] = ch;
                dst += 1;
            }
        }
    }
    return @intCast(dst);
}

fn findMbrFat32Partition(mbr: *const [SECTOR_SIZE]u8) ?u32 {
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        const off = 446 + i * 16;
        const ptype = mbr[off + 4];
        if (ptype == 0x0B or ptype == 0x0C) {
            const lba = std.mem.readInt(u32, mbr[off + 8 ..][0..4], .little);
            if (lba > 0) return lba;
        }
    }
    return null;
}

fn parseBpb(sec: *const [SECTOR_SIZE]u8, part_lba: u32, opts: MountOptions) Fat32Error!Fat32Bpb {
    if (sec[510] != 0x55 or sec[511] != 0xAA) return Fat32Error.InvalidBootSector;
    const bps = std.mem.readInt(u16, sec[11..13], .little);
    if (bps != SECTOR_SIZE) return Fat32Error.UnsupportedSectorSize;

    const spc = sec[13];
    if (spc == 0 or (spc & (spc - 1)) != 0 or spc > 128) return Fat32Error.InvalidBpb;

    const rsvd = std.mem.readInt(u16, sec[14..16], .little);
    const num_fats = sec[16];
    const root_ent_cnt = std.mem.readInt(u16, sec[17..19], .little);
    const fat_sz_16 = std.mem.readInt(u16, sec[22..24], .little);
    const tot_sec_16 = std.mem.readInt(u16, sec[19..21], .little);
    const tot_sec_32 = std.mem.readInt(u32, sec[32..36], .little);
    const fat_sz_32 = std.mem.readInt(u32, sec[36..40], .little);
    const root_clus = std.mem.readInt(u32, sec[44..48], .little);
    const fsinfo_sec = std.mem.readInt(u16, sec[48..50], .little);

    if (rsvd == 0 or num_fats == 0 or root_ent_cnt != 0 or fat_sz_16 != 0 or fat_sz_32 == 0) {
        return Fat32Error.InvalidBpb;
    }
    const total_sectors = if (tot_sec_32 != 0) tot_sec_32 else @as(u32, tot_sec_16);
    const fat_region: u64 = @as(u64, num_fats) * @as(u64, fat_sz_32);
    const data_offset: u64 = @as(u64, rsvd) + fat_region;
    if (data_offset >= total_sectors) return Fat32Error.InvalidBpb;

    const data_sectors: u32 = @intCast(@as(u64, total_sectors) - data_offset);
    const total_clusters = data_sectors / spc;
    if (opts.enforce_min_fat32_clusters and total_clusters < 65525) return Fat32Error.InvalidBpb;
    if (root_clus < 2 or root_clus >= total_clusters + 2) return Fat32Error.InvalidBpb;

    return .{
        .partition_lba = part_lba,
        .bytes_per_sector = bps,
        .sectors_per_cluster = spc,
        .reserved_sectors = rsvd,
        .num_fats = num_fats,
        .fat_size_sectors = fat_sz_32,
        .root_cluster = root_clus,
        .total_sectors = total_sectors,
        .fat_start_lba = part_lba + rsvd,
        .data_start_lba = part_lba + @as(u32, @intCast(data_offset)),
        .total_clusters = total_clusters,
        .fsinfo_sector = fsinfo_sec,
    };
}

test "Fat32Volume mounts MBR FAT32, decodes VFAT LFN + 8.3 entries, and streams multi-cluster file" {
    var disk = SyntheticFat32Disk.initFormatted();

    // Root dir (cluster 2): subdirectory `BOOKS` at cluster 3, deleted entry skipped, plus `README.TXT` at cluster 4.
    disk.writeDirEntry(2, 0, "BOOKS      ", 0x10, 3, 0);
    disk.clusterSlice(2)[32] = 0xE5; // deleted entry
    disk.writeDirEntry(2, 2, "README  TXT", 0x20, 4, 11);
    disk.setFat(3, 0x0FFF_FFFF);
    disk.setFat(4, 0x0FFF_FFFF);
    @memcpy(disk.clusterSlice(4)[0..11], "HELLO_FAT32");

    // Inside `/BOOKS` (cluster 3): 2-entry VFAT LFN "Frankenstein_1818.epub" spanning clusters 5 -> 6 (700 bytes).
    const short_name = "FRANKE~1EPU";
    const csum = comms.fat32.lfnChecksum(short_name);
    disk.writeLfnEntry(3, 0, 0x42, csum, "1818.epub"); // seq 2 (last)
    disk.writeLfnEntry(3, 1, 0x01, csum, "Frankenstein_"); // seq 1
    disk.writeDirEntry(3, 2, short_name, 0x20, 5, 700);
    disk.setFat(5, 6);
    disk.setFat(6, 0x0FFF_FFFF);
    @memset(disk.clusterSlice(5), 'A');
    @memset(disk.clusterSlice(6)[0..188], 'B');

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    try testing.expectEqual(@as(u32, 2), vol.bpb.partition_lba);
    try testing.expectEqual(@as(u32, 2), vol.bpb.root_cluster);

    // List root directory -> sees BOOKS and README.TXT (deleted entry skipped).
    var root_list: [8]comms.DirEntry = undefined;
    const root_entries = try vol.listDir(vol.bpb.root_cluster, &root_list);
    try testing.expectEqual(@as(usize, 2), root_entries.len);
    try testing.expectEqualStrings("BOOKS", root_entries[0].name());
    try testing.expect(root_entries[0].is_dir);
    try testing.expectEqualStrings("README.TXT", root_entries[1].name());

    // Resolve and stream multi-cluster LFN file case-insensitively!
    var file = try vol.openFile("/books/frankenstein_1818.epub");
    try testing.expectEqual(@as(u32, 700), file.size());

    var out: [700]u8 = undefined;
    var got: usize = 0;
    while (true) {
        const n = try file.read(out[got..@min(got + 123, out.len)]);
        if (n == 0) break;
        got += n;
    }
    try testing.expectEqual(@as(usize, 700), got);
    try testing.expectEqual(@as(u8, 'A'), out[0]);
    try testing.expectEqual(@as(u8, 'A'), out[511]);
    try testing.expectEqual(@as(u8, 'B'), out[512]);
    try testing.expectEqual(@as(u8, 'B'), out[699]);
}

test "Fat32Volume detects adversarial FAT cluster loop without infinite looping" {
    var disk = SyntheticFat32Disk.initFormatted();
    disk.writeDirEntry(2, 0, "LOOP    BIN", 0x20, 5, 4096);
    // Adversarial cycle: cluster 5 -> 6 -> 5!
    disk.setFat(5, 6);
    disk.setFat(6, 5);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    var file = try vol.openFile("/LOOP.BIN");
    var buf: [2048]u8 = undefined;
    try testing.expectError(comms.Fat32Error.ClusterLoopDetected, file.read(&buf));
}

test "Fat32Volume falls back to 8.3 short name when LFN checksum is corrupted" {
    var disk = SyntheticFat32Disk.initFormatted();
    const short_name = "MANGA01 CBZ";
    const bad_csum = comms.fat32.lfnChecksum(short_name) ^ 0xFF;
    disk.writeLfnEntry(2, 0, 0x41, bad_csum, "CorruptLfn.cbz");
    disk.writeDirEntry(2, 1, short_name, 0x20, 5, 16);
    disk.setFat(5, 0x0FFF_FFFF);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    var entries_buf: [4]comms.DirEntry = undefined;
    const entries = try vol.listDir(vol.bpb.root_cluster, &entries_buf);
    try testing.expectEqual(@as(usize, 1), entries.len);
    try testing.expectEqualStrings("MANGA01.CBZ", entries[0].name());
}

test "Fat32Volume rejects invalid boot sector, traversal paths, and opening directories as files" {
    var disk = SyntheticFat32Disk.initFormatted();
    disk.writeDirEntry(2, 0, "BOOKS      ", 0x10, 3, 0);
    disk.setFat(3, 0x0FFF_FFFF);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    try testing.expectError(comms.Fat32Error.InvalidPath, vol.statPath("books/a.epub"));
    try testing.expectError(comms.Fat32Error.InvalidPath, vol.statPath("/books/../a.epub"));
    try testing.expectError(comms.Fat32Error.IsADirectory, vol.openFile("/books"));
    try testing.expectError(comms.Fat32Error.NotFound, vol.openFile("/books/missing.epub"));

    // Corrupt MBR/BPB signature rejected cleanly.
    disk.sectors[0][510] = 0x00;
    try testing.expectError(comms.Fat32Error.InvalidBootSector, comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false }));
}

test "Fat32Bpb clusterToLba rejects u32 cluster and LBA arithmetic overflows cleanly" {
    const huge = comms.Fat32Bpb{
        .sectors_per_cluster = 64,
        .data_start_lba = std.math.maxInt(u32) - 10,
        .total_clusters = std.math.maxInt(u32),
    };
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(0));
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(1));
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(3));
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(0x1000_0002));
}

const comms = @import("root.zig");
const testing = std.testing;

/// Deterministic in-memory synthetic FAT32 disk image (MBR + BPB + FAT + 1-sector clusters).
const SyntheticFat32Disk = struct {
    const TOTAL_SECTORS: usize = 64;
    const PART_LBA: u32 = 2;
    const RSVD_SECTORS: u16 = 2;
    const FAT_SECTORS: u32 = 2;
    const FAT_LBA: u32 = PART_LBA + RSVD_SECTORS; // 4
    const DATA_LBA: u32 = FAT_LBA + FAT_SECTORS; // 6 (cluster 2 = LBA 6, cluster N = LBA 4 + N)

    sectors: [TOTAL_SECTORS][comms.SECTOR_SIZE]u8 = @splat(@splat(0)),

    fn initFormatted() SyntheticFat32Disk {
        var d = SyntheticFat32Disk{};

        // LBA 0: MBR with FAT32 LBA partition (type 0x0C) starting at LBA 2.
        d.sectors[0][446 + 4] = 0x0C;
        std.mem.writeInt(u32, d.sectors[0][446 + 8 ..][0..4], PART_LBA, .little);
        std.mem.writeInt(u32, d.sectors[0][446 + 12 ..][0..4], TOTAL_SECTORS - PART_LBA, .little);
        d.sectors[0][510] = 0x55;
        d.sectors[0][511] = 0xAA;

        // LBA 2: FAT32 BPB (1 FAT, 1 sector/cluster, root cluster = 2).
        const bpb = &d.sectors[PART_LBA];
        bpb[0] = 0xEB;
        bpb[1] = 0x58;
        bpb[2] = 0x90;
        std.mem.writeInt(u16, bpb[11..13], 512, .little);
        bpb[13] = 1; // sectors_per_cluster
        std.mem.writeInt(u16, bpb[14..16], RSVD_SECTORS, .little);
        bpb[16] = 1; // num_fats
        std.mem.writeInt(u32, bpb[32..36], TOTAL_SECTORS - PART_LBA, .little);
        std.mem.writeInt(u32, bpb[36..40], FAT_SECTORS, .little);
        std.mem.writeInt(u32, bpb[44..48], 2, .little); // root_cluster
        bpb[510] = 0x55;
        bpb[511] = 0xAA;

        // Initialize FAT media entries + root cluster 2 EOC.
        d.setFat(0, 0x0FFF_FFF8);
        d.setFat(1, 0x0FFF_FFFF);
        d.setFat(2, 0x0FFF_FFFF);
        return d;
    }

    fn setFat(self: *SyntheticFat32Disk, cluster: u32, value: u32) void {
        const byte_off = cluster * 4;
        const sec = FAT_LBA + (byte_off / 512);
        const off = byte_off % 512;
        std.mem.writeInt(u32, self.sectors[sec][off..][0..4], value, .little);
    }

    fn clusterSlice(self: *SyntheticFat32Disk, cluster: u32) *[comms.SECTOR_SIZE]u8 {
        return &self.sectors[DATA_LBA + (cluster - 2)];
    }

    fn writeDirEntry(
        self: *SyntheticFat32Disk,
        dir_cluster: u32,
        slot_idx: usize,
        short_11: *const [11]u8,
        attr: u8,
        first_cluster: u32,
        size: u32,
    ) void {
        const buf = self.clusterSlice(dir_cluster);
        const ent = buf[slot_idx * 32 ..][0..32];
        @memset(ent, 0);
        @memcpy(ent[0..11], short_11);
        ent[11] = attr;
        std.mem.writeInt(u16, ent[20..22], @intCast(first_cluster >> 16), .little);
        std.mem.writeInt(u16, ent[26..28], @intCast(first_cluster & 0xFFFF), .little);
        std.mem.writeInt(u32, ent[28..32], size, .little);
    }

    fn writeLfnEntry(
        self: *SyntheticFat32Disk,
        dir_cluster: u32,
        slot_idx: usize,
        order: u8,
        checksum: u8,
        chars_13: []const u8,
    ) void {
        const buf = self.clusterSlice(dir_cluster);
        const ent = buf[slot_idx * 32 ..][0..32];
        @memset(ent, 0xFF);
        ent[0] = order;
        ent[11] = 0x0F;
        ent[12] = 0;
        ent[13] = checksum;
        ent[26] = 0;
        ent[27] = 0;
        const offsets = [_]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };
        for (offsets, 0..) |off, i| {
            const val: u16 = if (i < chars_13.len)
                chars_13[i]
            else if (i == chars_13.len)
                0x0000
            else
                0xFFFF;
            std.mem.writeInt(u16, ent[off..][0..2], val, .little);
        }
    }

    fn io(self: *SyntheticFat32Disk) comms.BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = alwaysTrue,
            .isWriteProtected = alwaysFalse,
            .readCidCsd = dummyCidCsd,
            .readSector = readSectorFn,
            .writeSector = writeSectorFn,
        };
    }

    fn alwaysTrue(_: *anyopaque) bool {
        return true;
    }
    fn alwaysFalse(_: *anyopaque) bool {
        return false;
    }
    fn dummyCidCsd(_: *anyopaque, cid: *[16]u8, csd: *[16]u8) comms.BusError!void {
        @memset(cid, 0);
        @memset(csd, 0);
    }
    fn readSectorFn(raw: *anyopaque, lba: u32, out: *[comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *SyntheticFat32Disk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        out.* = self.sectors[lba];
    }
    fn writeSectorFn(raw: *anyopaque, lba: u32, data: *const [comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *SyntheticFat32Disk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        self.sectors[lba] = data.*;
    }
};

test "statPath resolves entries past the 32nd directory slot (RA8FW-2514)" {
    var disk = SyntheticFat32Disk.initFormatted();
    // Chain 3 clusters for root dir (2 -> 10 -> 11 -> EOC) holding 40 files.
    // 1 sector per cluster = 16 dir entries per cluster -> 40 entries span 3 clusters.
    disk.setFat(2, 10);
    disk.setFat(10, 11);
    disk.setFat(11, 0x0FFFFFFF);
    disk.setFat(12, 0x0FFFFFFF);
    const payload = "found-past-32";
    @memcpy(disk.clusterSlice(12)[0..payload.len], payload);

    var idx: usize = 0;
    while (idx < 40) : (idx += 1) {
        const clus: u32 = if (idx < 16) 2 else if (idx < 32) 10 else 11;
        const slot = idx % 16;
        var name83: [11]u8 = "F00     TXT".*;
        name83[1] = @intCast('0' + (idx / 10));
        name83[2] = @intCast('0' + (idx % 10));
        const target_clus: u32 = if (idx == 38) 12 else 0;
        const sz: u32 = if (idx == 38) payload.len else 0;
        disk.writeDirEntry(clus, slot, &name83, 0x20, target_clus, sz);
    }

    var vol = try Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    const st = try vol.statPath("/f38.txt");
    try std.testing.expectEqual(@as(u32, payload.len), st.file_size);
    var file = try vol.openFile("/F38.TXT");
    var buf: [32]u8 = undefined;
    const n = try file.read(&buf);
    try std.testing.expectEqualStrings(payload, buf[0..n]);
}
