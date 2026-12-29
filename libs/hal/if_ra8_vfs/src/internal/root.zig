//! Pure adapter logic for the `fw_if_fs` binding over one `ra8_io_vfs` mount.
//!
//! Everything here is free of externs so it can be exercised without linking
//! the VFS, the filesystem, or the portable facade. The ABI layer owns every
//! call that leaves this library.

const std = @import("std");

// ra8_err_t values used by this adapter, verbatim from ra8_err.

pub const Err = u16;
pub const ok: Err = 0;
pub const err_no_mem: Err = 0x102;
pub const err_invalid_arg: Err = 0x103;
pub const err_invalid_state: Err = 0x104;
pub const err_invalid_size: Err = 0x105;
pub const err_not_supported: Err = 0x107;
pub const err_exists: Err = 0x10C;
pub const err_not_initialized: Err = 0x10F;
pub const err_null_ptr: Err = 0x504;

// Fixed limits. `full_path_cap` is the header's fw_fs_ra8_vfs_full_path_cap.

/// Mount name length including NUL (ra8_io_vfs_name_max).
pub const io_vfs_name_max: u16 = 16;
/// Largest portable path including NUL (fw_fs_path_cap).
pub const fw_path_cap: u16 = 512;
/// `name:` + path + NUL.
pub const full_path_cap: u16 = fw_path_cap + io_vfs_name_max + 2;

pub const hex_nibble_bits: u8 = 4;
pub const stage_hex_digits: u8 = 6;
pub const hex_last_digit: u8 = stage_hex_digits - 1;
pub const hex_nibble_mask: u8 = 0x0F;
/// Bounded collision search for an unused stage name.
pub const stage_attempts: u8 = 64;

/// `TX` + six hex digits + `.TMP`.
pub const stage_leaf_bytes: u16 = 12;
pub const exfat_name_max_bytes: u16 = 192;
pub const fat_name_max_bytes: u16 = 510;

pub const nanoseconds_per_centisecond: u32 = 10_000_000;
pub const transaction_id_mask: u32 = 0x00FF_FFFF;

/// ra8_fs_max_files.
pub const fs_max_files: u16 = 4;
/// ra8_fs_fat_max_file_bytes: 4 GiB - 1, the largest DIR_FileSize.
pub const fs_fat_max_file_bytes: u64 = 0xFFFF_FFFF;
/// ra8_fs_type_exfat.
pub const fs_type_exfat: u8 = 64;
/// ra8_fs_attr_directory.
pub const fs_attr_directory: u8 = 0x10;
/// Longest listed native name plus NUL (ra8_fs_dir_name_cap).
pub const fs_dir_name_cap: u16 = 742;

// fw_fs_node_type_t
pub const node_none: u8 = 0;
pub const node_file: u8 = 1;
pub const node_directory: u8 = 2;

// fw_fs_open_mode_t
pub const open_read: u8 = 0;
pub const open_write_truncate: u8 = 1;
pub const open_append: u8 = 2;
pub const open_create_new: u8 = 3;

// ra8_fs_mode_t
pub const fs_mode_read: u8 = 0;
pub const fs_mode_write: u8 = 1;
pub const fs_mode_append: u8 = 2;

// fw_fs_transaction_policy_t
pub const txn_create_new: u8 = 0;
pub const txn_replace_atomic: u8 = 1;

// fw_fs_capability_t
pub const cap_namespace: u32 = 1 << 0;
pub const cap_stream: u32 = 1 << 1;
pub const cap_space_query: u32 = 1 << 2;
pub const cap_same_volume_rename: u32 = 1 << 3;
pub const cap_atomic_replace: u32 = 1 << 4;
pub const cap_atomic_noreplace: u32 = 1 << 5;
pub const cap_create_exclusive: u32 = 1 << 6;
pub const cap_file_sync: u32 = 1 << 7;
pub const cap_durable_file_sync: u32 = 1 << 8;
pub const cap_durable_directory_sync: u32 = 1 << 9;
pub const cap_transactions: u32 = 1 << 10;
pub const cap_symlinks: u32 = 1 << 11;
pub const cap_rejects_symlink_walk: u32 = 1 << 12;
pub const cap_case_sensitive: u32 = 1 << 13;
pub const cap_removable_media: u32 = 1 << 14;
pub const cap_thread_safe: u32 = 1 << 15;
pub const cap_created_time: u32 = 1 << 16;
pub const cap_modified_time: u32 = 1 << 17;
pub const cap_accessed_time: u32 = 1 << 18;

// Portable value types (fw_if_fs_types) mirrored for layout.

/// fw_fs_datetime_t.
pub const Datetime = extern struct {
    nanosecond: u32 = 0,
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

/// fw_fs_timestamp_t.
pub const Timestamp = extern struct {
    value: Datetime = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

/// fw_fs_stat_t. `kind` is the C member named `type`.
pub const Stat = extern struct {
    size_bytes: u64 = 0,
    created: Timestamp = .{},
    modified: Timestamp = .{},
    accessed: Timestamp = .{},
    kind: u8 = node_none,
    exists: bool = false,
};

/// fw_fs_dirent_t, valid only for one callback invocation.
pub const Dirent = extern struct {
    name: ?[*:0]const u8 = null,
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    kind: u8 = node_none,
};

/// fw_fs_dirent_value_t, the stable caller-owned copy.
pub const DirentValue = extern struct {
    name: [fw_path_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    kind: u8 = 0,
};

/// fw_fs_space_t.
pub const Space = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
};

/// fw_fs_caps_t.
pub const Caps = extern struct {
    max_file_bytes: u64 = 0,
    flags: u32 = 0,
    file_workspace_bytes: u32 = 0,
    directory_workspace_bytes: u32 = 0,
    transaction_workspace_bytes: u32 = 0,
    path_max_bytes: u16 = 0,
    name_max_bytes: u16 = 0,
    max_open_files: u16 = 0,
    max_open_directories: u16 = 0,
    file_workspace_align: u8 = 0,
    directory_workspace_align: u8 = 0,
    transaction_workspace_align: u8 = 0,
};

// Native value types (ra8_fs_types / ra8_io_vfs) mirrored for layout.

/// ra8_fs_datetime_t.
pub const NativeDatetime = extern struct {
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    centisecond: u8 = 0,
};

/// ra8_fs_timestamp_t.
pub const NativeTimestamp = extern struct {
    value: NativeDatetime = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

/// ra8_io_vfs_stat_t.
pub const NativeStat = extern struct {
    size_bytes: u64 = 0,
    created: NativeTimestamp = .{},
    modified: NativeTimestamp = .{},
    accessed: NativeTimestamp = .{},
    attr: u8 = 0,
    is_directory: bool = false,
    exists: bool = false,
};

/// ra8_fs_dirent_t.
pub const NativeDirent = extern struct {
    name: [fs_dir_name_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    attr: u8 = 0,
};

/// ra8_fs_space_t. Only the first three fields reach the portable shape.
pub const NativeSpace = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
    bytes_per_cluster: u32 = 0,
    total_clusters: u32 = 0,
    free_clusters: u32 = 0,
    used_clusters: u32 = 0,
};

/// ra8_io_vfs_dir_t, the format-neutral cursor.
pub const NativeDir = extern struct {
    format: ?*const anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

// Backend state stored in caller-owned workspaces.

/// Backend state in a caller's file workspace (vfs_file_state_t).
pub const FileState = extern struct {
    native: ?*anyopaque = null,
};

/// Backend state in a caller's directory workspace (vfs_directory_state_t).
pub const DirectoryState = extern struct {
    native: NativeDir = .{},
};

/// Backend state in a caller's transaction workspace (vfs_transaction_state_t).
pub const TransactionState = extern struct {
    destination: [fw_path_cap]u8 = @splat(0),
    stage: [fw_path_cap]u8 = @splat(0),
    file_state: FileState = .{},
    policy: u8 = 0,
    writer_open: bool = false,
    stage_exists: bool = false,
};

// Pure helpers.

/// Translate one decoded FAT/exFAT civil timestamp without an epoch.
///
/// An invalid native timestamp stays a fully zeroed portable value; a valid one
/// keeps UTC-offset validity independently of overall validity.
pub fn timestamp(native: *const NativeTimestamp) Timestamp {
    var portable: Timestamp = .{};
    if (native.valid) {
        portable.value.nanosecond =
            @as(u32, native.value.centisecond) * nanoseconds_per_centisecond;
        portable.value.year = native.value.year;
        portable.value.utc_offset_min = native.value.utc_offset_min;
        portable.value.month = native.value.month;
        portable.value.day = native.value.day;
        portable.value.hour = native.value.hour;
        portable.value.minute = native.value.minute;
        portable.value.second = native.value.second;
        portable.valid = true;
        portable.utc_offset_valid = native.utc_offset_valid;
    }
    return portable;
}

/// Measure a string without reading past `cap`; returns `cap` when unterminated.
pub fn len(text: [*]const u8, cap: u16) u16 {
    var length: u16 = 0;
    while (length < cap) {
        if (text[length] == 0) break;
        length += 1;
    }
    return length;
}

/// Prefix one portable path with the bound mount name, writing `mount:/path`.
pub fn fullPath(mount_name: *const [io_vfs_name_max]u8, path: [*]const u8, out: [*]u8) Err {
    const mount_len = len(mount_name, io_vfs_name_max);
    const path_len = len(path, fw_path_cap);
    if (mount_len >= io_vfs_name_max) return err_invalid_state;
    if (path_len >= fw_path_cap) return err_invalid_size;
    var cursor: u16 = 0;
    var i: u16 = 0;
    while (i < mount_len) : (i += 1) {
        out[cursor] = mount_name[i];
        cursor += 1;
    }
    out[cursor] = ':';
    cursor += 1;
    i = 0;
    while (i <= path_len) : (i += 1) {
        out[cursor] = path[i];
        cursor += 1;
    }
    return ok;
}

/// Where the cursor and the format workspace sit inside a caller span.
pub const DirLayout = struct {
    /// First `alignOf(DirectoryState)` base in the span.
    cursor: usize = 0,
    /// First `native_align` base past the cursor.
    workspace: usize = 0,
    /// Span bytes up to one past the cursor.
    cursor_end: usize = 0,
    /// Span bytes ahead of `workspace`.
    consumed: usize = 0,
};

/// Derive both aligned bases inside a caller directory-state span.
///
/// The arithmetic is deliberately wrapping so a degenerate `native_align` of
/// zero produces exactly the unsigned wraparound the C did, which the capacity
/// guards in `dir_open` then reject as `ra8_err_no_mem`.
pub fn dirLayout(base: usize, native_align: u8) DirLayout {
    const cursor_align: usize = @alignOf(DirectoryState);
    const cursor = (base +% (cursor_align -% 1)) & ~(cursor_align -% 1);
    const cursor_end = cursor +% @sizeOf(DirectoryState);
    const alignment: usize = native_align;
    const native = (cursor_end +% (alignment -% 1)) & ~(alignment -% 1);
    return .{
        .cursor = cursor,
        .workspace = native,
        .cursor_end = cursor_end -% base,
        .consumed = native -% base,
    };
}

/// Round a caller span up to the cursor's own alignment.
pub fn dirCursorBase(base: usize) usize {
    return dirLayout(base, @intCast(@alignOf(DirectoryState))).cursor;
}

/// Render a fixed-width six-digit uppercase hexadecimal field, no NUL.
pub fn hex6(out: *[stage_hex_digits]u8, value: u32) void {
    const digits = "0123456789ABCDEF";
    var i: u8 = 0;
    while (i < stage_hex_digits) : (i += 1) {
        const shift: u5 = @intCast((hex_last_digit - i) * hex_nibble_bits);
        out[i] = digits[(value >> shift) & hex_nibble_mask];
    }
}

/// Build an 8.3-compatible sibling stage path `<dir>/TXxxxxxx.TMP`.
pub fn stagePath(destination: [*]const u8, id: u32, out: [*]u8) Err {
    var last_slash: u16 = 0;
    var saw_slash = false;
    var length: u16 = 0;
    while (length < fw_path_cap) {
        const value = destination[length];
        if (value == 0) break;
        if (value == '/') {
            last_slash = length;
            saw_slash = true;
        }
        length += 1;
    }
    if (length >= fw_path_cap) return err_invalid_size;
    if (!saw_slash) return err_invalid_arg;
    const stage_length: u16 = last_slash + 1 + stage_leaf_bytes;
    if (stage_length >= fw_path_cap) return err_invalid_size;
    var i: u16 = 0;
    while (i <= last_slash) : (i += 1) out[i] = destination[i];
    var cursor: u16 = last_slash + 1;
    out[cursor] = 'T';
    cursor += 1;
    out[cursor] = 'X';
    cursor += 1;
    hex6(@ptrCast(out + cursor), id & transaction_id_mask);
    cursor += stage_hex_digits;
    out[cursor] = '.';
    cursor += 1;
    out[cursor] = 'T';
    cursor += 1;
    out[cursor] = 'M';
    cursor += 1;
    out[cursor] = 'P';
    cursor += 1;
    out[cursor] = 0;
    return ok;
}

/// Copy a portable path through its first NUL within the fixed path cap.
pub fn copyPath(out: [*]u8, path: [*]const u8) Err {
    var i: u16 = 0;
    while (i < fw_path_cap) : (i += 1) {
        out[i] = path[i];
        if (path[i] == 0) return ok;
    }
    return err_invalid_size;
}

/// Validate and copy a VFS mount name: non-empty, bounded, no `:` and no `/`.
pub fn mountName(out: *[io_vfs_name_max]u8, name: [*]const u8) Err {
    var length: u16 = 0;
    while (length < io_vfs_name_max) {
        const value = name[length];
        if (value == 0) break;
        if (value == ':') return err_invalid_arg;
        if (value == '/') return err_invalid_arg;
        length += 1;
    }
    if (length == 0) return err_invalid_arg;
    if (length >= io_vfs_name_max) return err_invalid_arg;
    var i: u16 = 0;
    while (i <= length) : (i += 1) out[i] = name[i];
    return ok;
}

/// Map a portable open mode to the native VFS mode set.
///
/// Only read, write-truncate and append have a native equivalent. The stream
/// open path implements create-new itself (leaf-existence probe, then the
/// truncate mode), so a create-new request never reaches this mapper.
pub fn modeNative(mode: u8, out: *u8) Err {
    if (mode == open_read) {
        out.* = fs_mode_read;
        return ok;
    }
    if (mode == open_write_truncate) {
        out.* = fs_mode_write;
        return ok;
    }
    if (mode == open_append) {
        out.* = fs_mode_append;
        return ok;
    }
    return err_not_supported;
}

/// Outer directory workspace requirement composed from the format's own.
pub const Requirements = struct {
    bytes: u32 = 0,
    alignment: u8 = 0,
};

/// Add checked space for the adapter wrapper around the format cursor.
///
/// Returns null when the checked total cannot be represented in 32 bits, which
/// the caller reports as `ra8_err_invalid_size`.
pub fn requirements(native_bytes: u32, native_align: u8) ?Requirements {
    const cursor_align: u8 = @intCast(@alignOf(DirectoryState));
    const outer_align: u8 = if (native_align > cursor_align) native_align else cursor_align;
    const total: u64 = @as(u64, @sizeOf(DirectoryState)) +%
        @as(u64, native_align) -% 1 +% @as(u64, native_bytes);
    if (total > std.math.maxInt(u32)) return null;
    return .{ .bytes = @intCast(total), .alignment = outer_align };
}

/// Compose the portable capability record for one mounted VFS format.
pub fn capabilities(
    exfat: bool,
    removable: bool,
    directory_bytes: u32,
    directory_alignment: u8,
    max_directories: u16,
) Caps {
    var caps: Caps = .{
        .max_file_bytes = if (exfat) std.math.maxInt(u64) else fs_fat_max_file_bytes,
        .flags = cap_namespace | cap_stream | cap_create_exclusive | cap_space_query | cap_same_volume_rename |
            cap_atomic_noreplace | cap_transactions | cap_rejects_symlink_walk,
        .file_workspace_bytes = @sizeOf(FileState),
        .directory_workspace_bytes = directory_bytes,
        .transaction_workspace_bytes = @sizeOf(TransactionState),
        .path_max_bytes = fw_path_cap,
        .name_max_bytes = if (exfat) exfat_name_max_bytes else fat_name_max_bytes,
        .max_open_files = fs_max_files,
        .max_open_directories = max_directories,
        .file_workspace_align = @intCast(@alignOf(FileState)),
        .directory_workspace_align = directory_alignment,
        .transaction_workspace_align = @intCast(@alignOf(TransactionState)),
    };
    caps.flags |= cap_created_time | cap_modified_time | cap_accessed_time;
    if (removable) caps.flags |= cap_removable_media;
    return caps;
}

/// fw_fs_list_fn_t.
pub const ListFn = *const fn (?*anyopaque, *const Dirent, *bool) Err;

/// Callback-list bridge over a format-owned enumeration.
///
/// The native listdir seam has no budget and no stop signal, so the bridge
/// carries both, plus the first callback error, and distinguishes a budget stop
/// from a callback stop from a bounded-name failure.
pub const ListState = struct {
    callback: ListFn,
    callback_ctx: ?*anyopaque = null,
    max_entries: u32 = 0,
    count: u32 = 0,
    callback_error: Err = ok,
    stopped: bool = false,

    /// Bound and classify one native entry, then forward it at most once.
    pub fn entry(self: *ListState, name: [*:0]const u8, attr: u8, size: u64) void {
        if (self.stopped) return;
        if (self.count >= self.max_entries) {
            self.stopped = true;
            return;
        }
        const length = len(name, fw_path_cap);
        if (length >= fw_path_cap) {
            self.callback_error = err_invalid_size;
            self.stopped = true;
            return;
        }
        const item = Dirent{
            .name = name,
            .size_bytes = size,
            .name_bytes = length,
            .kind = if ((attr & fs_attr_directory) != 0) node_directory else node_file,
        };
        var keep_going: bool = true;
        self.callback_error = self.callback(self.callback_ctx, &item, &keep_going);
        self.count += 1;
        self.stopped = self.callback_error != ok;
        if (!keep_going) self.stopped = true;
    }
};

// Layout assertions. These are the ABI, not implementation detail.

comptime {
    std.debug.assert(full_path_cap == 530);
    std.debug.assert(@sizeOf(Datetime) == 16);
    std.debug.assert(@offsetOf(Datetime, "year") == 4);
    std.debug.assert(@offsetOf(Datetime, "utc_offset_min") == 6);
    std.debug.assert(@offsetOf(Datetime, "second") == 12);
    std.debug.assert(@sizeOf(Timestamp) == 20);
    std.debug.assert(@offsetOf(Timestamp, "valid") == 16);
    std.debug.assert(@sizeOf(Stat) == 72);
    std.debug.assert(@offsetOf(Stat, "created") == 8);
    std.debug.assert(@offsetOf(Stat, "modified") == 28);
    std.debug.assert(@offsetOf(Stat, "accessed") == 48);
    std.debug.assert(@offsetOf(Stat, "kind") == 68);
    std.debug.assert(@offsetOf(Stat, "exists") == 69);
    std.debug.assert(@sizeOf(DirentValue) == 528);
    std.debug.assert(@offsetOf(DirentValue, "size_bytes") == 512);
    std.debug.assert(@offsetOf(DirentValue, "name_bytes") == 520);
    std.debug.assert(@sizeOf(Space) == 24);
    std.debug.assert(@sizeOf(Caps) == 40);
    std.debug.assert(@offsetOf(Caps, "flags") == 8);
    std.debug.assert(@offsetOf(Caps, "path_max_bytes") == 24);
    std.debug.assert(@offsetOf(Caps, "file_workspace_align") == 32);
    std.debug.assert(@sizeOf(NativeTimestamp) == 12);
    std.debug.assert(@sizeOf(NativeStat) == 48);
    std.debug.assert(@offsetOf(NativeStat, "attr") == 44);
    std.debug.assert(@sizeOf(NativeDirent) == 760);
    std.debug.assert(@offsetOf(NativeDirent, "size_bytes") == 744);
    std.debug.assert(@offsetOf(NativeDir, "state") == @sizeOf(usize));
    std.debug.assert(@offsetOf(NativeDir, "state_bytes") == @sizeOf(usize) * 2);
    std.debug.assert(@offsetOf(NativeDir, "is_open") == @sizeOf(usize) * 2 + 4);
    std.debug.assert(@sizeOf(NativeDir) == @sizeOf(usize) * 2 + 8);
    std.debug.assert(@sizeOf(FileState) == @sizeOf(usize));
    std.debug.assert(@sizeOf(DirectoryState) == @sizeOf(NativeDir));
    std.debug.assert(@offsetOf(TransactionState, "stage") == 512);
    std.debug.assert(@offsetOf(TransactionState, "file_state") == 1024);
}

test "capabilities sets exFAT vs FAT limits and removable flag accurately" {
    const fat_caps = capabilities(false, false, 64, 8, 4);
    try std.testing.expectEqual(fs_fat_max_file_bytes, fat_caps.max_file_bytes);
    try std.testing.expectEqual(fat_name_max_bytes, fat_caps.name_max_bytes);
    try std.testing.expectEqual(@as(u64, 0), fat_caps.flags & cap_removable_media);

    const exfat_caps = capabilities(true, true, 128, 8, 8);
    try std.testing.expectEqual(std.math.maxInt(u64), exfat_caps.max_file_bytes);
    try std.testing.expectEqual(exfat_name_max_bytes, exfat_caps.name_max_bytes);
    try std.testing.expect((exfat_caps.flags & cap_removable_media) != 0);
}

test "ListState enforces max_entries budget and stops on callback halt" {
    const Cb = struct {
        fn onEntry(ctx: ?*anyopaque, _: *const Dirent, keep_going: *bool) Err {
            const seen: *u32 = @ptrCast(@alignCast(ctx.?));
            seen.* += 1;
            if (seen.* >= 2) keep_going.* = false;
            return ok;
        }
    };
    var seen: u32 = 0;
    var st = ListState{ .callback = Cb.onEntry, .callback_ctx = &seen, .max_entries = 10 };
    st.entry("a.txt", 0, 1);
    st.entry("b.txt", fs_attr_directory, 0);
    st.entry("c.txt", 0, 3);
    try std.testing.expect(st.stopped);
    try std.testing.expectEqual(@as(u32, 2), seen);
    try std.testing.expectEqual(@as(u32, 2), st.count);
    try std.testing.expectEqual(ok, st.callback_error);
}

const core = @This();

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn mountBuffer(name: []const u8) [core.io_vfs_name_max]u8 {
    var buf: [core.io_vfs_name_max]u8 = @splat(0);
    @memcpy(buf[0..name.len], name);
    return buf;
}

// --- timestamp -------------------------------------------------------------

test "timestamp: invalid native stays fully zeroed" {
    const native = core.NativeTimestamp{
        .value = .{ .year = 2026, .month = 9, .day = 17, .centisecond = 50 },
        .valid = false,
        .utc_offset_valid = true,
    };
    const portable = core.timestamp(&native);
    try expect(!portable.valid);
    try expect(!portable.utc_offset_valid);
    try expectEqual(@as(u16, 0), portable.value.year);
    try expectEqual(@as(u32, 0), portable.value.nanosecond);
}

test "timestamp: valid native converts centiseconds to nanoseconds" {
    const native = core.NativeTimestamp{
        .value = .{
            .year = 2026,
            .utc_offset_min = -300,
            .month = 9,
            .day = 17,
            .hour = 4,
            .minute = 5,
            .second = 6,
            .centisecond = 99,
        },
        .valid = true,
        .utc_offset_valid = true,
    };
    const portable = core.timestamp(&native);
    try expect(portable.valid);
    try expect(portable.utc_offset_valid);
    try expectEqual(@as(u32, 990_000_000), portable.value.nanosecond);
    try expectEqual(@as(u16, 2026), portable.value.year);
    try expectEqual(@as(i16, -300), portable.value.utc_offset_min);
    try expectEqual(@as(u8, 9), portable.value.month);
    try expectEqual(@as(u8, 17), portable.value.day);
    try expectEqual(@as(u8, 4), portable.value.hour);
    try expectEqual(@as(u8, 5), portable.value.minute);
    try expectEqual(@as(u8, 6), portable.value.second);
}

test "timestamp: UTC-offset validity is independent of overall validity" {
    const native = core.NativeTimestamp{
        .value = .{ .year = 1980, .utc_offset_min = 0 },
        .valid = true,
        .utc_offset_valid = false,
    };
    const portable = core.timestamp(&native);
    try expect(portable.valid);
    try expect(!portable.utc_offset_valid);
}

test "timestamp: zero centiseconds yields zero nanoseconds" {
    const native = core.NativeTimestamp{ .value = .{ .year = 2000 }, .valid = true };
    try expectEqual(@as(u32, 0), core.timestamp(&native).value.nanosecond);
}

// --- len -------------------------------------------------------------------

test "len: stops at the first NUL" {
    try expectEqual(@as(u16, 3), core.len("abc", 64));
}

test "len: empty string is zero" {
    try expectEqual(@as(u16, 0), core.len("", 64));
}

test "len: unterminated input returns the cap" {
    const raw: [8]u8 = @splat('x');
    try expectEqual(@as(u16, 8), core.len(&raw, 8));
}

test "len: a zero cap never reads" {
    try expectEqual(@as(u16, 0), core.len("abc", 0));
}

// --- fullPath --------------------------------------------------------------

test "fullPath: prefixes the mount name and a colon" {
    const mount = mountBuffer("ram");
    var out: [core.full_path_cap]u8 = @splat(0xAA);
    try expectEqual(core.ok, core.fullPath(&mount, "/books/a.cbz", &out));
    try expect(std.mem.eql(u8, out[0..16], "ram:/books/a.cbz"));
    try expectEqual(@as(u8, 0), out[16]);
}

test "fullPath: root path becomes name:/" {
    const mount = mountBuffer("sd0");
    var out: [core.full_path_cap]u8 = @splat(0);
    try expectEqual(core.ok, core.fullPath(&mount, "/", &out));
    try expect(std.mem.eql(u8, out[0..5], "sd0:/"));
    try expectEqual(@as(u8, 0), out[5]);
}

test "fullPath: an unterminated mount name is invalid_state" {
    const mount: [core.io_vfs_name_max]u8 = @splat('m');
    var out: [core.full_path_cap]u8 = @splat(0);
    try expectEqual(core.err_invalid_state, core.fullPath(&mount, "/a", &out));
}

test "fullPath: an unterminated path is invalid_size" {
    const mount = mountBuffer("ram");
    var path: [core.fw_path_cap]u8 = @splat('p');
    var out: [core.full_path_cap]u8 = @splat(0);
    try expectEqual(core.err_invalid_size, core.fullPath(&mount, &path, &out));
}

test "fullPath: the longest legal path still fits the scratch" {
    const mount = mountBuffer("mountnamefifte");
    var path: [core.fw_path_cap]u8 = @splat('a');
    path[0] = '/';
    path[core.fw_path_cap - 2] = 0;
    var out: [core.full_path_cap]u8 = @splat(0);
    try expectEqual(core.ok, core.fullPath(&mount, &path, &out));
    try expectEqual(@as(u16, 14 + 1 + core.fw_path_cap - 2), core.len(&out, core.full_path_cap));
}

// --- dirLayout -------------------------------------------------------------

test "dirLayout: an already aligned base consumes exactly the cursor" {
    const cursor_align = @alignOf(core.DirectoryState);
    const layout = core.dirLayout(0x1000, @intCast(cursor_align));
    try expectEqual(@as(usize, 0x1000), layout.cursor);
    try expectEqual(@as(usize, @sizeOf(core.DirectoryState)), layout.cursor_end);
    try expectEqual(@as(usize, @sizeOf(core.DirectoryState)), layout.consumed);
}

test "dirLayout: an unaligned base rounds the cursor up" {
    const layout = core.dirLayout(0x1001, 1);
    try expectEqual(@as(usize, 0), layout.cursor % @alignOf(core.DirectoryState));
    try expect(layout.cursor > 0x1001);
    try expectEqual(layout.cursor + @sizeOf(core.DirectoryState) - 0x1001, layout.consumed);
}

test "dirLayout: a wide native alignment pushes the workspace out" {
    const layout = core.dirLayout(0x2000, 64);
    try expectEqual(@as(usize, 0), layout.workspace % 64);
    try expect(layout.workspace >= layout.cursor + @sizeOf(core.DirectoryState));
    try expectEqual(layout.workspace - 0x2000, layout.consumed);
}

test "dirLayout: a zero native alignment wraps exactly as the C did" {
    const layout = core.dirLayout(0x3000, 0);
    try expectEqual(@as(usize, 0), layout.workspace);
    try expect(layout.consumed > 0x3000);
}

test "dirCursorBase: matches the cursor under the cursor's own alignment" {
    try expectEqual(core.dirLayout(0x4007, 1).cursor, core.dirCursorBase(0x4007));
}

// --- hex6 / stagePath ------------------------------------------------------

test "hex6: renders six uppercase digits, most significant first" {
    var out: [core.stage_hex_digits]u8 = @splat(0);
    core.hex6(&out, 0xABCDEF);
    try expect(std.mem.eql(u8, &out, "ABCDEF"));
}

test "hex6: pads a small value with leading zeroes" {
    var out: [core.stage_hex_digits]u8 = @splat(0);
    core.hex6(&out, 1);
    try expect(std.mem.eql(u8, &out, "000001"));
}

test "stagePath: replaces the leaf with an 8.3 sibling" {
    var out: [core.fw_path_cap]u8 = @splat(0);
    try expectEqual(core.ok, core.stagePath("/books/a.cbz", 0x2A, &out));
    try expect(std.mem.eql(u8, out[0..19], "/books/TX00002A.TMP"));
    try expectEqual(@as(u8, 0), out[19]);
}

test "stagePath: a root-level destination stages beside it" {
    var out: [core.fw_path_cap]u8 = @splat(0);
    try expectEqual(core.ok, core.stagePath("/a.bin", 1, &out));
    try expect(std.mem.eql(u8, out[0..13], "/TX000001.TMP"));
}

test "stagePath: the identifier is masked to six hex digits" {
    var out: [core.fw_path_cap]u8 = @splat(0);
    try expectEqual(core.ok, core.stagePath("/a", 0xFF123456, &out));
    try expect(std.mem.eql(u8, out[0..13], "/TX123456.TMP"));
}

test "stagePath: an unterminated destination is invalid_size" {
    const destination: [core.fw_path_cap]u8 = @splat('d');
    var out: [core.fw_path_cap]u8 = @splat(0);
    try expectEqual(core.err_invalid_size, core.stagePath(&destination, 0, &out));
}

test "stagePath: a leaf too deep for the stage name is invalid_size" {
    var destination: [core.fw_path_cap]u8 = @splat('d');
    destination[0] = '/';
    destination[core.fw_path_cap - 12] = '/';
    destination[core.fw_path_cap - 2] = 0;
    var out: [core.fw_path_cap]u8 = @splat(0);
    try expectEqual(core.err_invalid_size, core.stagePath(&destination, 0, &out));
}

test "stagePath: the deepest directory that still fits is accepted" {
    var destination: [core.fw_path_cap]u8 = @splat('d');
    destination[0] = '/';
    destination[core.fw_path_cap - 14] = '/';
    destination[core.fw_path_cap - 2] = 0;
    var out: [core.fw_path_cap]u8 = @splat(0);
    try expectEqual(core.ok, core.stagePath(&destination, 0, &out));
    try expectEqual(@as(u16, core.fw_path_cap - 1), core.len(&out, core.fw_path_cap));
}

test "stagePath: destination without any directory slash is invalid_arg" {
    var out: [core.fw_path_cap]u8 = @splat(0xAA);
    try expectEqual(core.err_invalid_arg, core.stagePath("", 1, &out));
    try expectEqual(core.err_invalid_arg, core.stagePath("relative.bin", 1, &out));
}

// --- copyPath / mountName --------------------------------------------------

test "copyPath: copies through the terminator" {
    var out: [core.fw_path_cap]u8 = @splat(0xFF);
    try expectEqual(core.ok, core.copyPath(&out, "/x/y"));
    try expect(std.mem.eql(u8, out[0..5], "/x/y\x00"));
}

test "copyPath: an unterminated path is invalid_size" {
    const path: [core.fw_path_cap]u8 = @splat('p');
    var out: [core.fw_path_cap]u8 = @splat(0);
    try expectEqual(core.err_invalid_size, core.copyPath(&out, &path));
}

test "mountName: accepts a bounded separator-free name" {
    var out: [core.io_vfs_name_max]u8 = @splat(0xFF);
    try expectEqual(core.ok, core.mountName(&out, "ram"));
    try expect(std.mem.eql(u8, out[0..4], "ram\x00"));
}

test "mountName: rejects an empty name" {
    var out: [core.io_vfs_name_max]u8 = @splat(0);
    try expectEqual(core.err_invalid_arg, core.mountName(&out, ""));
}

test "mountName: rejects a colon" {
    var out: [core.io_vfs_name_max]u8 = @splat(0);
    try expectEqual(core.err_invalid_arg, core.mountName(&out, "ra:m"));
}

test "mountName: rejects a slash" {
    var out: [core.io_vfs_name_max]u8 = @splat(0);
    try expectEqual(core.err_invalid_arg, core.mountName(&out, "ra/m"));
}

test "mountName: rejects an unterminated name" {
    const name: [core.io_vfs_name_max]u8 = @splat('n');
    var out: [core.io_vfs_name_max]u8 = @splat(0);
    try expectEqual(core.err_invalid_arg, core.mountName(&out, &name));
}

test "mountName: the longest legal name is fifteen bytes plus NUL" {
    var out: [core.io_vfs_name_max]u8 = @splat(0);
    try expectEqual(core.ok, core.mountName(&out, "mountnamefiftee"));
    try expectEqual(@as(u8, 0), out[15]);
}

// --- modeNative ------------------------------------------------------------

test "modeNative: read, write-truncate and append have native equivalents" {
    var native: u8 = 0xFF;
    try expectEqual(core.ok, core.modeNative(core.open_read, &native));
    try expectEqual(core.fs_mode_read, native);
    try expectEqual(core.ok, core.modeNative(core.open_write_truncate, &native));
    try expectEqual(core.fs_mode_write, native);
    try expectEqual(core.ok, core.modeNative(core.open_append, &native));
    try expectEqual(core.fs_mode_append, native);
}

test "modeNative: create-new has no faithful equivalent and leaves the output" {
    var native: u8 = 0x7F;
    try expectEqual(core.err_not_supported, core.modeNative(core.open_create_new, &native));
    try expectEqual(@as(u8, 0x7F), native);
}

// --- requirements ----------------------------------------------------------

test "requirements: adds the wrapper and the alignment slack" {
    const got = core.requirements(640, 8).?;
    try expectEqual(@as(u32, @sizeOf(core.DirectoryState) + 8 - 1 + 640), got.bytes);
}

test "requirements: the outer alignment is the wider of the two" {
    const cursor_align: u8 = @intCast(@alignOf(core.DirectoryState));
    try expectEqual(@as(u8, 64), core.requirements(16, 64).?.alignment);
    try expectEqual(cursor_align, core.requirements(16, 1).?.alignment);
}

test "requirements: an unrepresentable total is refused" {
    try expect(core.requirements(0xFFFF_FFFF, 8) == null);
}

test "requirements: a degenerate zero alignment keeps the C arithmetic" {
    // The C computed sizeof + align - 1 + bytes in uint64_t, so a zero
    // alignment simply loses one byte of slack rather than overflowing. The
    // capacity guards in dir_open are what actually refuse such a format.
    const got = core.requirements(0, 0).?;
    try expectEqual(@as(u32, @sizeOf(core.DirectoryState) - 1), got.bytes);
    try expectEqual(@as(u8, @intCast(@alignOf(core.DirectoryState))), got.alignment);
}

// --- capabilities ----------------------------------------------------------

test "capabilities: FAT caps the file size and the component name" {
    const caps = core.capabilities(false, false, 700, 8, 3);
    try expectEqual(core.fs_fat_max_file_bytes, caps.max_file_bytes);
    try expectEqual(core.fat_name_max_bytes, caps.name_max_bytes);
    try expectEqual(@as(u16, 3), caps.max_open_directories);
    try expectEqual(@as(u32, 700), caps.directory_workspace_bytes);
    try expectEqual(@as(u8, 8), caps.directory_workspace_align);
    try expectEqual(core.fw_path_cap, caps.path_max_bytes);
    try expectEqual(core.fs_max_files, caps.max_open_files);
}

test "capabilities: exFAT lifts the file size and tightens the name" {
    const caps = core.capabilities(true, false, 0, 1, 1);
    try expectEqual(std.math.maxInt(u64), caps.max_file_bytes);
    try expectEqual(core.exfat_name_max_bytes, caps.name_max_bytes);
}

test "capabilities: the advertised flags match the services actually bound" {
    const caps = core.capabilities(false, false, 0, 1, 1);
    const expected = core.cap_namespace | core.cap_stream | core.cap_create_exclusive |
        core.cap_space_query | core.cap_same_volume_rename | core.cap_atomic_noreplace |
        core.cap_transactions | core.cap_rejects_symlink_walk | core.cap_created_time |
        core.cap_modified_time | core.cap_accessed_time;
    try expectEqual(expected, caps.flags);
    try expectEqual(@as(u32, 0), caps.flags & core.cap_atomic_replace);
    try expectEqual(@as(u32, 0), caps.flags & core.cap_file_sync);
    try expectEqual(@as(u32, 0), caps.flags & core.cap_symlinks);
    try expectEqual(@as(u32, 0), caps.flags & core.cap_removable_media);
}

test "capabilities: removable media follows the caller configuration" {
    const caps = core.capabilities(false, true, 0, 1, 1);
    try expect((caps.flags & core.cap_removable_media) != 0);
}

test "capabilities: the workspace sizes are the backend state sizes" {
    const caps = core.capabilities(false, false, 0, 1, 1);
    try expectEqual(@as(u32, @sizeOf(core.FileState)), caps.file_workspace_bytes);
    try expectEqual(@as(u32, @sizeOf(core.TransactionState)), caps.transaction_workspace_bytes);
    try expectEqual(@as(u8, @alignOf(core.FileState)), caps.file_workspace_align);
    try expectEqual(@as(u8, @alignOf(core.TransactionState)), caps.transaction_workspace_align);
}

// --- ListState -------------------------------------------------------------

const Collector = struct {
    seen: u32 = 0,
    stop_after: u32 = 0xFFFF_FFFF,
    fail_at: u32 = 0xFFFF_FFFF,
    last_kind: u8 = 0,
    last_size: u64 = 0,
    last_name_bytes: u16 = 0,

    fn callback(ctx: ?*anyopaque, entry: *const core.Dirent, out_continue: *bool) u16 {
        const self: *Collector = @ptrCast(@alignCast(ctx.?));
        self.seen += 1;
        self.last_kind = entry.kind;
        self.last_size = entry.size_bytes;
        self.last_name_bytes = entry.name_bytes;
        if (self.seen == self.fail_at) return core.err_invalid_state;
        if (self.seen >= self.stop_after) out_continue.* = false;
        return core.ok;
    }
};

fn bridgeFor(collector: *Collector, max_entries: u32) core.ListState {
    return .{
        .callback = &Collector.callback,
        .callback_ctx = collector,
        .max_entries = max_entries,
    };
}

test "ListState: classifies a file and a directory from the attribute byte" {
    var collector = Collector{};
    var bridge = bridgeFor(&collector, 8);
    bridge.entry("a.cbz", 0x20, 1234);
    try expectEqual(core.node_file, collector.last_kind);
    try expectEqual(@as(u64, 1234), collector.last_size);
    try expectEqual(@as(u16, 5), collector.last_name_bytes);
    bridge.entry("books", core.fs_attr_directory, 0);
    try expectEqual(core.node_directory, collector.last_kind);
    try expectEqual(@as(u32, 2), bridge.count);
    try expect(!bridge.stopped);
}

test "ListState: the budget stops delivery without an error" {
    var collector = Collector{};
    var bridge = bridgeFor(&collector, 2);
    bridge.entry("a", 0, 0);
    bridge.entry("b", 0, 0);
    bridge.entry("c", 0, 0);
    try expectEqual(@as(u32, 2), bridge.count);
    try expectEqual(@as(u32, 2), collector.seen);
    try expect(bridge.stopped);
    try expectEqual(core.ok, bridge.callback_error);
}

test "ListState: a callback stop halts further delivery" {
    var collector = Collector{ .stop_after = 1 };
    var bridge = bridgeFor(&collector, 8);
    bridge.entry("a", 0, 0);
    bridge.entry("b", 0, 0);
    try expectEqual(@as(u32, 1), collector.seen);
    try expect(bridge.stopped);
    try expectEqual(core.ok, bridge.callback_error);
}

test "ListState: a callback error is recorded and stops delivery" {
    var collector = Collector{ .fail_at = 1 };
    var bridge = bridgeFor(&collector, 8);
    bridge.entry("a", 0, 0);
    bridge.entry("b", 0, 0);
    try expectEqual(core.err_invalid_state, bridge.callback_error);
    try expect(bridge.stopped);
    try expectEqual(@as(u32, 1), bridge.count);
}

test "ListState: an overlong native name fails closed without a callback" {
    var collector = Collector{};
    var bridge = bridgeFor(&collector, 8);
    const long: [core.fw_path_cap + 4]u8 = @splat('n');
    bridge.entry(@ptrCast(&long), 0, 0);
    try expectEqual(core.err_invalid_size, bridge.callback_error);
    try expect(bridge.stopped);
    try expectEqual(@as(u32, 0), collector.seen);
}

test "ListState: a zero budget delivers nothing" {
    var collector = Collector{};
    var bridge = bridgeFor(&collector, 0);
    bridge.entry("a", 0, 0);
    try expectEqual(@as(u32, 0), collector.seen);
    try expect(bridge.stopped);
}
