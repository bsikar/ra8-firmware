//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT volume geometry and partition selection: BPB sector-size validation,
//! mount geometry derivation, and MBR/GPT partition lookup. Ported out of
//! sibling modules (RA8FW-1130); the C half consumes these through the
//! extern declarations at the top of that file. The whole mount path is Zig
//! now: BPB parse, boot-sector read, probe, format, mount/unmount, and the
//! five public lock-bracket entry points. sibling modules is retired
//! with RA8FW-1136.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_exfat_fmt = @import("ra8_fs_exfat_fmt.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_fmt = @import("ra8_fs_fmt.zig");
const fs_gpt = @import("ra8_fs_gpt.zig");
const fs_lock = @import("ra8_fs_lock.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

/// True when `bs` is a power of two inside the supported sector range.
///
/// Every BPB `bytes_per_sector` and every format option passes through here
/// before it is allowed to size a buffer, so the guard is the single place
/// the 512..4096 power-of-two rule lives.
pub fn bps_valid(bs: u32) bool {
    const valid = bs >= c.ra8_fs_sector_min and bs <= c.ra8_fs_sector_max and
        (bs & (bs - 1)) == 0;
    return valid;
}

/// Derive region LBAs and the FAT type from an already-parsed BPB.
///
/// Walks the mount's BPB fields forward: the FAT region starts at the
/// reserved sectors, the root directory follows both FAT copies, and the
/// data region follows the fixed root (FAT12/16) or none (FAT32/exFAT).
/// The cluster count then selects the FAT type with the thresholds from
/// MS FAT spec sec 3.5. Returns `ra8_err_validation_failed` when the
/// medium ends before the data region begins.
pub fn compute_geometry(m: *c.FsMount) c.Ra8Err {
    const bps: u32 = m.*.bytes_per_sector;
    m.*.first_fat_lba = m.*.reserved_sectors;
    const root_dir_sectors: u32 =
        (m.*.root_entries * c.ra8_fs_dir_entry_bytes + bps - 1) / bps;
    m.*.first_root_lba = @as(u64, m.*.first_fat_lba) +
        @as(u64, m.*.num_fats) * m.*.fat_size_sectors;
    m.*.first_data_lba = m.*.first_root_lba + root_dir_sectors;
    if (m.*.total_sectors < m.*.first_data_lba) {
        return c.ra8_err_validation_failed;
    }
    const data_sectors: u64 = m.*.total_sectors - m.*.first_data_lba;
    const clusters64: u64 = data_sectors / m.*.sectors_per_cluster;
    if (clusters64 == 0 or clusters64 >= 0x0FFF_FFF5) {
        return c.ra8_err_validation_failed;
    }
    m.*.count_of_clusters = @intCast(clusters64);
    if (m.*.count_of_clusters < c.cluster_count_fat12_max) {
        m.*.type = c.ra8_fs_type_fat12;
    } else if (m.*.count_of_clusters < c.cluster_count_fat16_max) {
        m.*.type = c.ra8_fs_type_fat16;
    } else {
        m.*.type = c.ra8_fs_type_fat32;
        if (m.*.root_cluster < c.cluster_first_data or (m.*.root_cluster - c.cluster_first_data) >= m.*.count_of_clusters) {
            return c.ra8_err_validation_failed;
        }
    }
    return c.ra8_ok;
}

/// Return partition 0's first LBA from an MBR in `buf`, or 0.
///
/// Used only after the LBA-0 BPB parse fails: a standard SD card is
/// MBR-partitioned, so the FAT boot sector lives at partition 0's start
/// LBA, not at LBA 0. Returns 0 when the buffer is not a usable MBR (no
/// 0x55AA signature, or an unused partition 0), which leaves the caller's
/// original error in force.
pub fn mbr_part0_lba(buf: [*]const u8) u32 {
    if (buf[c.bpb_off_signature_lo] != c.bpb_sig_lo) {
        return 0;
    }
    if (buf[c.bpb_off_signature_hi] != c.bpb_sig_hi) {
        return 0;
    }
    if (buf[c.mbr_off_part0_type] == 0) {
        return 0;
    }
    return std.mem.readInt(u32, buf[c.mbr_off_part0_lba..][0..4], .little);
}

/// Return the first LBA of MBR primary entry `index`.
///
/// Walks the four 16-byte primary entries, reading the type byte and the
/// first LBA of entry `index` at their base offsets plus `index` times the
/// entry stride. Unlike the auto path, an out-of-range index, an empty
/// slot, and a zero first LBA are reported distinctly.
pub fn mbr_select_entry(buf: [*]const u8, index: u8, out_base: *u64) c.Ra8Err {
    if (index >= c.mbr_part_entry_count) {
        return c.ra8_err_out_of_range;
    }
    const slot: u32 = @as(u32, index) * c.mbr_part_entry_stride;
    if (buf[c.mbr_off_part0_type + slot] == 0) {
        return c.ra8_err_not_found;
    }
    const base = std.mem.readInt(u32, buf[c.mbr_off_part0_lba + slot ..][0..4], .little);
    if (base == 0) {
        return c.ra8_err_validation_failed;
    }
    out_base.* = base;
    return c.ra8_ok;
}

/// Resolve an explicit partition index to its first LBA.
///
/// Dispatches on the sector-0 partition table held in the module scratch:
/// a GPT disk (protective MBR type 0xEE) selects GPT entry `index`, any
/// other 0xAA55 MBR selects primary entry `index`. A sector 0 with no boot
/// signature is not a partition table at all, so an explicit index has
/// nothing to select and the superfloppy request is refused. The signature
/// bytes are tested separately, mirroring `mbr_part0_lba`.
pub fn locate_indexed(m: *const c.FsMount, index: u8, out_base: *u64) c.Ra8Err {
    const st = @import("ra8_fs_fat_state.zig");
    if (st.fs_scratch[c.bpb_off_signature_lo] != c.bpb_sig_lo) {
        return c.ra8_err_not_found;
    }
    if (st.fs_scratch[c.bpb_off_signature_hi] != c.bpb_sig_hi) {
        return c.ra8_err_not_found;
    }
    if (st.fs_scratch[c.mbr_off_part0_type] == c.gpt_part_type_protective) {
        return fs_gpt.gpt_locate_partition(m, index, out_base);
    }
    return mbr_select_entry(st.fs_scratch[0..], index, out_base);
}

/// Read the volume's boot sector into the module scratch, resolving the
/// partition base first when `index` selects a partition explicitly.
///
/// The auto path (`ra8_fs_partition_auto`) tries a superfloppy parse at
/// LBA 0; when that fails it falls back to partition 0's start LBA from the
/// MBR, re-locating through the GPT when the disk is GPT-partitioned, and
/// re-reads the boot sector from the resolved base. The indexed path
/// resolves the requested partition up front. Both paths end in a BPB
/// parse of the sector now in scratch.
pub fn read_boot_sector(m: *c.FsMount, index: u8) c.Ra8Err {
    const st = @import("ra8_fs_fat_state.zig");
    var err = fs_prim.read_sector(m, 0, &st.fs_scratch);
    if (err != c.ra8_ok) {
        return err;
    }
    var base: u64 = 0;
    if (index != c.ra8_fs_partition_auto) {
        const lerr = locate_indexed(m, index, &base);
        if (lerr != c.ra8_ok) {
            return lerr;
        }
    } else {
        err = fs_exfat_read.parse_volume(m);
        if (err == c.ra8_ok) {
            return c.ra8_ok;
        }
        base = mbr_part0_lba(&st.fs_scratch);
        if (base == 0) {
            return err;
        }
        if (st.fs_scratch[c.mbr_off_part0_type] == c.gpt_part_type_protective) {
            const gpt_err = fs_gpt.gpt_locate_volume(m, &base);
            if (gpt_err != c.ra8_ok) {
                return gpt_err;
            }
        }
    }
    m.*.partition_base_lba = base;
    err = fs_prim.read_sector(m, 0, &st.fs_scratch);
    if (err != c.ra8_ok) {
        return err;
    }
    return fs_exfat_read.parse_volume(m);
}

/// Probe the backend's block size into a claimed mount slot.
///
/// The sector size is the DEVICE's block size, probed before the
/// boot-sector parse so the parse can hold the volume to it. The capacity
/// callback must answer, and the block size it reports must pass
/// `bps_valid`; anything else is refused before a buffer is
/// sized from it.
pub fn mount_probe_bps(backend: *const c.FsBackend, m: *c.FsMount) c.Ra8Err {
    var dev_blocks: u64 = 0;
    var dev_bps: u32 = 0;
    const cap_fn = backend.*.get_capacity orelse return c.ra8_err_null_ptr;
    const cerr = cap_fn(backend.*.ctx, &dev_blocks, &dev_bps);
    if (cerr != c.ra8_ok) {
        return cerr;
    }
    if (!bps_valid(dev_bps)) {
        return c.ra8_err_invalid_arg;
    }
    m.*.bytes_per_sector = dev_bps;
    return c.ra8_ok;
}

/// Parse a backend into temporary state and return only its format type.
///
/// Runs the full mount path against a throwaway mount: probe the device
/// block size, read and parse the boot sector (auto partition), and derive
/// the geometry for FAT volumes. No mount slot is claimed and the medium
/// is never written; the caller holds the library lock.
pub fn probe_locked(backend_opt: ?*const c.FsBackend, out_type_opt: ?*c.FsType) c.Ra8Err {
    const backend = backend_opt orelse return c.ra8_err_null_ptr;
    const out_type = out_type_opt orelse return c.ra8_err_null_ptr;
    if (backend.*.read_block == null) {
        return c.ra8_err_invalid_arg;
    }
    if (backend.*.get_capacity == null) {
        return c.ra8_err_invalid_arg;
    }
    var probe: c.FsMount = .{};
    probe.backend = backend.*;
    var err = mount_probe_bps(backend, &probe);
    if (err != c.ra8_ok) {
        return err;
    }
    err = read_boot_sector(&probe, c.ra8_fs_partition_auto);
    if (err != c.ra8_ok) {
        return err;
    }
    if (probe.type != c.ra8_fs_type_exfat) {
        err = compute_geometry(&probe);
        if (err != c.ra8_ok) {
            return err;
        }
    }
    out_type.* = probe.type;
    return c.ra8_ok;
}

/// Parse the boot sector in the module scratch into a mount.
///
/// Runs the mount-side validation first: the 0x55/0xAA boot signature, then
/// the BPB-vs-device agreement -- `m.bytes_per_sector` was seeded from the
/// backend's reported block size before this parse ran, and a volume
/// formatted for a different sector size than the medium presents (a 512e
/// image on a 4Kn device, or vice versa) is unmountable, not
/// reinterpretable. Every supported size passes `bps_valid` at
/// mount, so the comparison also enforces 512..4096. Zero sectors-per-
/// cluster or zero FAT count refuse the volume before any derived field is
/// written.
///
/// Field order follows the MS FAT spec BPB layout; FAT size and total
/// sectors pick the 16-bit field when non-zero, else the 32-bit one, chosen
/// in 32 bits first so the composite pick is never narrowed then widened.
pub fn parse_bpb_into_mount(m: *c.FsMount) c.Ra8Err {
    const st = @import("ra8_fs_fat_state.zig");
    if (st.fs_scratch[c.bpb_off_signature_lo] != c.bpb_sig_lo or
        st.fs_scratch[c.bpb_off_signature_hi] != c.bpb_sig_hi)
    {
        return c.ra8_err_validation_failed;
    }
    const bpb_bps: u32 = fs_prim.rd16(st.fs_scratch[c.bpb_off_bytes_per_sec..].ptr);
    m.*.sectors_per_cluster = st.fs_scratch[c.bpb_off_sec_per_clus];
    m.*.reserved_sectors = fs_prim.rd16(st.fs_scratch[c.bpb_off_rsvd_sec_cnt..].ptr);
    m.*.num_fats = st.fs_scratch[c.bpb_off_num_fats];
    m.*.root_entries = fs_prim.rd16(st.fs_scratch[c.bpb_off_root_ent_cnt..].ptr);
    if (bpb_bps != m.*.bytes_per_sector or
        m.*.sectors_per_cluster == 0 or
        m.*.sectors_per_cluster > 128 or
        (m.*.sectors_per_cluster & (m.*.sectors_per_cluster - 1)) != 0 or
        m.*.reserved_sectors == 0 or
        m.*.num_fats == 0)
    {
        return c.ra8_err_validation_failed;
    }
    const fat_sz_16: u32 = fs_prim.rd16(st.fs_scratch[c.bpb_off_fat_sz_16..].ptr);
    const fat_sz_32: u32 = fs_prim.rd32(st.fs_scratch[c.bpb_off_fat_sz_32..].ptr);
    const tot_sec_16: u32 = fs_prim.rd16(st.fs_scratch[c.bpb_off_tot_sec_16..].ptr);
    const tot_sec_32: u32 = fs_prim.rd32(st.fs_scratch[c.bpb_off_tot_sec_32..].ptr);
    m.*.fat_size_sectors = if (fat_sz_16 != 0) fat_sz_16 else fat_sz_32;
    if (m.*.fat_size_sectors == 0) {
        return c.ra8_err_validation_failed;
    }
    const tot_sec: u32 = if (tot_sec_16 != 0) tot_sec_16 else tot_sec_32;
    m.*.total_sectors = tot_sec;
    m.*.root_cluster = fs_prim.rd32(st.fs_scratch[c.bpb_off_root_clus..].ptr);
    return c.ra8_ok;
}

/// Mount a volume: the guarded body of `ra8_fs_mount` / `ra8_fs_mount_partition`.
///
/// Allocates a mount slot and zeroes the WHOLE slot on claim: the mount
/// table is a fixed array, so the slot has very likely served another
/// volume already, and the FAT and exFAT parse paths each populate a
/// different subset of the struct. Clearing every field makes
/// "repopulate everything" a structural invariant instead of something
/// each future field author must remember. Same reasoning resets
/// `exfat_upcase_ok`: a fresh mount vouches for nothing until it has
/// looked. The allocator slot is claimed and seeded AFTER the volume
/// parses, so a failed parse leaves no allocator state behind. `in_use`
/// is set last, on success.
pub fn mount_locked(backend_opt: ?*const c.FsBackend, index: u8, out_handle_opt: ?*?*c.FsMount) c.Ra8Err {
    const st = @import("ra8_fs_fat_state.zig");
    const backend = backend_opt orelse return c.ra8_err_null_ptr;
    const out_handle = out_handle_opt orelse return c.ra8_err_null_ptr;
    if (backend.*.read_block == null or
        backend.*.write_block == null or
        backend.*.get_capacity == null)
    {
        return c.ra8_err_invalid_arg;
    }
    const m = st.alloc_mount_slot() orelse return c.ra8_err_no_mem;
    m.* = .{};
    m.*.backend = backend.*;
    m.*.partition_base_lba = 0;
    const cerr = mount_probe_bps(backend, m);
    if (cerr != c.ra8_ok) {
        return cerr;
    }
    m.*.exfat_upcase_ok = 0;
    var err = read_boot_sector(m, index);
    if (err != c.ra8_ok) {
        return err;
    }
    // exFAT geometry is parsed directly in exfat_parse; the FAT-BPB
    // geometry computation applies only to FAT12/16/32.
    if (m.*.type != c.ra8_fs_type_exfat) {
        err = compute_geometry(m);
        if (err != c.ra8_ok) {
            return err;
        }
    }
    fs_alloc.alloc_state_bind(m);
    err = fs_alloc.fsinfo_seed(m);
    if (err != c.ra8_ok) {
        fs_alloc.alloc_state_release(m);
        return err;
    }
    m.*.in_use = 1;
    out_handle.* = m;
    return c.ra8_ok;
}

/// Release a mount slot: the guarded body of `ra8_fs_unmount`.
///
/// Last chance to make the on-disk free count true. The FSInfo flush is
/// reported, not swallowed: a card whose FSInfo could not be updated is a
/// card a desktop will report the wrong free space for, and the caller is
/// the only one who can decide whether that matters. The slot is released
/// either way, so a failed flush cannot strand the mount.
pub fn unmount_locked(handle_opt: ?*c.FsMount) c.Ra8Err {
    const handle = handle_opt orelse return c.ra8_err_null_ptr;
    if (handle.*.in_use == 0) {
        return c.ra8_err_invalid_state;
    }
    const ferr = fs_alloc.fsinfo_flush(handle);
    fs_alloc.alloc_state_release(handle);
    handle.*.in_use = 0;
    handle.*.type = c.ra8_fs_type_unknown;
    return ferr;
}

/// Lay down a fresh volume: the guarded body of `ra8_fs_format`.
///
/// Validates the request (type supported, sectors-per-cluster legal,
/// backend writable and readable for capacity), reads the device's block
/// count and size, and dispatches: exFAT goes to its own formatter, FAT
/// 12/16/32 go through the shared geometry builder -- root entries come
/// from the FAT12/16 constant (zero for FAT32, whose root lives in a
/// cluster chain), and the root-directory sector count is the entry table
/// rounded up to whole sectors. The final geometry choice and the volume
/// write stay with the fmt helpers.
pub fn format_locked(backend_opt: ?*const c.FsBackend, opts_opt: ?*const c.FsFormatOpts) c.Ra8Err {
    const backend = backend_opt orelse return c.ra8_err_null_ptr;
    const opts = opts_opt orelse return c.ra8_err_null_ptr;
    if (backend.*.write_block == null or
        backend.*.get_capacity == null)
    {
        return c.ra8_err_invalid_arg;
    }
    if (opts.*.type != c.ra8_fs_type_fat12 and
        opts.*.type != c.ra8_fs_type_fat16 and
        opts.*.type != c.ra8_fs_type_fat32 and
        opts.*.type != c.ra8_fs_type_exfat)
    {
        return c.ra8_err_not_supported;
    }
    if (!fs_fmt.fmt_spc_valid(opts.*.sectors_per_cluster)) {
        return c.ra8_err_invalid_arg;
    }
    var block_count: u64 = 0;
    var block_size: u32 = 0;
    const cap_fn = backend.*.get_capacity orelse return c.ra8_err_null_ptr;
    var err = cap_fn(backend.*.ctx, &block_count, &block_size);
    if (err != c.ra8_ok) {
        return err;
    }
    if (!bps_valid(block_size) or block_count == 0) {
        return c.ra8_err_invalid_arg;
    }
    if (opts.*.type == c.ra8_fs_type_exfat) {
        return fs_exfat_fmt.exfat_format(backend, block_count, block_size, opts.*.label);
    }
    var geom: c.FsFmtGeom = .{};
    geom.type = opts.*.type;
    geom.total_sectors = block_count;
    geom.bytes_per_sector = block_size;
    geom.reserved_sectors = fs_fmt.fmt_reserved_for(opts.*.type);
    geom.root_entries = if (opts.*.type == c.ra8_fs_type_fat32) 0 else @as(u32, c.fmt_root_ents_f16);
    geom.root_sectors =
        ((geom.root_entries * @as(u32, c.ra8_fs_dir_entry_bytes)) + (block_size - 1)) / block_size;
    err = fs_fmt.fmt_choose_geometry(&geom, opts.*.sectors_per_cluster);
    if (err != c.ra8_ok) {
        return err;
    }
    return fs_fmt.fmt_emit_volume(backend, &geom, opts.*.label);
}

// The five public entry points. Each takes the library lock, delegates to the
// ported internal body, and releases the lock on every return path: `defer`
// carries the guarantee the C side spelled with `RA8_OWNS_RESOURCE`.

/// Format a volume: partition, geometry, and FAT/exFAT structures, per `opts`.
pub fn ra8_fs_format(
    backend: ?*const c.FsBackend,
    opts: ?*const c.FsFormatOpts,
) c.Ra8Err {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return format_locked(backend, opts);
}

/// Detect the volume type on `backend` without mounting it.
pub fn ra8_fs_probe(
    backend: ?*const c.FsBackend,
    out_type: ?*c.FsType,
) c.Ra8Err {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return probe_locked(backend, out_type);
}

/// Mount the auto-selected partition of `backend`'s medium.
pub fn ra8_fs_mount(
    backend: ?*const c.FsBackend,
    out_handle: ?*?*c.FsMount,
) c.Ra8Err {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return mount_locked(
        backend,
        @as(u8, @intCast(c.ra8_fs_partition_auto)),
        out_handle,
    );
}

/// Mount partition `index` (zero-based) of `backend`'s medium.
pub fn ra8_fs_mount_partition(
    backend: ?*const c.FsBackend,
    index: u8,
    out_handle: ?*?*c.FsMount,
) c.Ra8Err {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return mount_locked(backend, index, out_handle);
}

/// Unmount the volume `handle` refers to and release its mount slot.
pub fn ra8_fs_unmount(handle: ?*c.FsMount) c.Ra8Err {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return unmount_locked(handle);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Direct tests for the FAT geometry and partition-selection port: BPB
    // sector-size validation, mount geometry derivation with the FAT-type
    // thresholds, and MBR primary-entry selection.

    const fs = @import("root.zig");
    const geo = fs.fat_mount;

    test "bps_valid accepts powers of two inside the range" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        try std.testing.expect(geo.bps_valid(512));
        try std.testing.expect(geo.bps_valid(1024));
        try std.testing.expect(geo.bps_valid(4096));
        try std.testing.expect(!geo.bps_valid(511));
        try std.testing.expect(!geo.bps_valid(1536));
        try std.testing.expect(!geo.bps_valid(8192));
        try std.testing.expect(!geo.bps_valid(0));
    }

    test "compute_geometry derives regions and the FAT type" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var m: c.FsMount = .{};
        m.bytes_per_sector = 512;
        m.reserved_sectors = 32;
        m.num_fats = 2;
        m.fat_size_sectors = 100;
        m.root_entries = 512; // 512 * 32 = 16384 bytes = 32 sectors.
        m.sectors_per_cluster = 4;
        m.total_sectors = 20000;
        try std.testing.expectEqual(c.ra8_ok, geo.compute_geometry(&m));
        try std.testing.expectEqual(@as(u64, 32), m.first_fat_lba);
        try std.testing.expectEqual(@as(u64, 32 + 2 * 100), m.first_root_lba);
        try std.testing.expectEqual(@as(u64, 32 + 2 * 100 + 32), m.first_data_lba);
        try std.testing.expectEqual(@as(u32, (20000 - 264) / 4), m.count_of_clusters);
        try std.testing.expectEqual(c.ra8_fs_type_fat16, m.type);
    }

    test "compute_geometry refuses a medium that ends too early" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var m: c.FsMount = .{};
        m.bytes_per_sector = 512;
        m.reserved_sectors = 32;
        m.num_fats = 2;
        m.fat_size_sectors = 100;
        m.sectors_per_cluster = 4;
        m.total_sectors = 200;
        try std.testing.expectEqual(c.ra8_err_validation_failed, geo.compute_geometry(&m));
    }

    test "mbr_select_entry reads primary entries" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var buf: [512]u8 = @splat(0);
        buf[510] = 0x55;
        buf[511] = 0xAA;
        buf[0x1C2] = 0x0B;
        buf[0x1C6] = 0x40;
        buf[0x1C2 + 16] = 0x0C;
        buf[0x1C6 + 16] = 0x02;
        var base: u64 = 0;
        try std.testing.expectEqual(c.ra8_ok, geo.mbr_select_entry(&buf, 0, &base));
        try std.testing.expectEqual(@as(u64, 64), base);
        try std.testing.expectEqual(c.ra8_ok, geo.mbr_select_entry(&buf, 1, &base));
        try std.testing.expectEqual(@as(u64, 2), base);
        try std.testing.expectEqual(c.ra8_err_out_of_range, geo.mbr_select_entry(&buf, 4, &base));
        buf[0x1C2 + 32] = 0;
        try std.testing.expectEqual(c.ra8_err_not_found, geo.mbr_select_entry(&buf, 2, &base));
    }

    test "locate_indexed dispatches on sector 0" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var m: c.FsMount = .{};
        const scratch = &fs.fat_state.fs_scratch;
        @memset(scratch, 0);
        var base: u64 = 0;
        try std.testing.expectEqual(c.ra8_err_not_found, geo.locate_indexed(&m, 0, &base));
        scratch[510] = 0x55;
        scratch[511] = 0xAA;
        scratch[0x1C2] = 0x0B;
        scratch[0x1C6] = 0x80;
        try std.testing.expectEqual(c.ra8_ok, geo.locate_indexed(&m, 0, &base));
        try std.testing.expectEqual(@as(u64, 0x80), base);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
