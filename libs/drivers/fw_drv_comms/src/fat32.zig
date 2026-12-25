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
            return vol;
        } else |_| {}

        const part_lba = findMbrFat32Partition(&vol.sector_buf) orelse return Fat32Error.InvalidBootSector;
        vol.io.readSector(vol.io.ptr, part_lba, &vol.sector_buf) catch return Fat32Error.IoFailed;
        vol.bpb = try parseBpb(&vol.sector_buf, part_lba, opts);
        return vol;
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
        var list_buf: [32]DirEntry = undefined;

        while (it.next()) |seg| {
            if (seg.len == 0) continue;
            if (std.mem.eql(u8, seg, ".") or std.mem.eql(u8, seg, "..")) return Fat32Error.InvalidPath;
            if (!cur_entry.is_dir) return Fat32Error.NotADirectory;

            const entries = try self.listDir(cur_cluster, &list_buf);
            var found: ?DirEntry = null;
            for (entries) |e| {
                if (std.ascii.eqlIgnoreCase(e.name(), seg)) {
                    found = e;
                    break;
                }
            }
            const next = found orelse return Fat32Error.NotFound;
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
    };
}
