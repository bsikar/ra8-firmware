//! Portable filesystem interface core: the pure guard, path, workspace and
//! coherence arithmetic of `libs/core/if`, with no external symbols at all.
//!
//! Every function here is a total function of its arguments. The ABI file
//! owns pointer nullability, the backend vtables and the handle mutation;
//! this file owns the decisions, so the host tests can drive each one
//! directly without linking a backend.

const std = @import("std");

// Interface error codes returned across the compatibility ABI.

pub const Err = u16;
pub const ok: Err = 0;
pub const err_fail: Err = 0x101;
pub const err_no_mem: Err = 0x102;
pub const err_invalid_arg: Err = 0x103;
pub const err_invalid_state: Err = 0x104;
pub const err_invalid_size: Err = 0x105;
pub const err_not_found: Err = 0x106;
pub const err_not_supported: Err = 0x107;
pub const err_timeout: Err = 0x108;
pub const err_busy: Err = 0x109;
pub const err_no_data: Err = 0x10A;
pub const err_would_block: Err = 0x10B;
pub const err_exists: Err = 0x10C;
pub const err_not_initialized: Err = 0x10F;
pub const err_not_empty: Err = 0x111;
pub const err_access_denied: Err = 0x112;
pub const err_hw_init_failed: Err = 0x201;
pub const err_hw_error: Err = 0x204;
pub const err_out_of_range: Err = 0x208;
pub const err_comm_error: Err = 0x401;
pub const err_protocol_error: Err = 0x406;
pub const err_validation_failed: Err = 0x501;
pub const err_null_ptr: Err = 0x504;

/// Maximum portable path length including NUL: largest portable path including its NUL.
pub const path_cap: u16 = 512;

/// ABI type `ascii_space`.
pub const ascii_space: u8 = 0x20;
pub const ascii_delete: u8 = 0x7F;

/// ABI type `node_none`.
pub const node_none: u8 = 0;
pub const node_file: u8 = 1;
pub const node_directory: u8 = 2;
pub const node_symlink: u8 = 3;
pub const node_other: u8 = 4;

/// ABI type `open_read`.
pub const open_read: u8 = 0;
pub const open_write_truncate: u8 = 1;
pub const open_append: u8 = 2;
pub const open_create_new: u8 = 3;

/// ABI type `txn_create_new`.
pub const txn_create_new: u8 = 0;
pub const txn_replace_atomic: u8 = 1;

/// ABI type `cap_namespace`.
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

// Caller-owned value types of the public ABI.

/// ABI type `Caps`.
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

/// ABI type `Datetime`.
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

/// ABI type `Timestamp`.
pub const Timestamp = extern struct {
    value: Datetime = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

/// ABI type `Stat`.
pub const Stat = extern struct {
    size_bytes: u64 = 0,
    created: Timestamp = .{},
    modified: Timestamp = .{},
    accessed: Timestamp = .{},
    node_type: u8 = node_none,
    exists: bool = false,
};

/// ABI type `Dirent`.
pub const Dirent = extern struct {
    name: ?[*:0]const u8 = null,
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    node_type: u8 = node_none,
};

/// ABI type `DirentValue`.
pub const DirentValue = extern struct {
    name: [path_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    node_type: u8 = node_none,
};

/// ABI type `Space`.
pub const Space = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
};

/// ABI type `ListFn`.
pub const ListFn = ?*const fn (?*anyopaque, *const Dirent, *bool) Err;

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@sizeOf(Caps) == 40);
    std.debug.assert(@offsetOf(Caps, "path_max_bytes") == 24);
    std.debug.assert(@offsetOf(Caps, "file_workspace_align") == 32);
    std.debug.assert(@sizeOf(Datetime) == 16);
    std.debug.assert(@sizeOf(Timestamp) == 20);
    std.debug.assert(@offsetOf(Timestamp, "valid") == 16);
    std.debug.assert(@sizeOf(Stat) == 72);
    std.debug.assert(@offsetOf(Stat, "created") == 8);
    std.debug.assert(@offsetOf(Stat, "node_type") == 68);
    const dirent_size_offset = std.mem.alignForward(usize, ptr, 8);
    std.debug.assert(@offsetOf(Dirent, "size_bytes") == dirent_size_offset);
    std.debug.assert(@sizeOf(Dirent) == std.mem.alignForward(usize, dirent_size_offset + 11, 8));
    std.debug.assert(@offsetOf(DirentValue, "size_bytes") == 512);
    std.debug.assert(@sizeOf(DirentValue) == 528);
    std.debug.assert(@sizeOf(Space) == 24);
}

// Workspace and alignment arithmetic.

/// internal_power_of_two: zero is NOT a power of two here.
pub fn powerOfTwo(value: u32) bool {
    if (value == 0) return false;
    return (value & (value - 1)) == 0;
}

/// internal_workspace / internal_cursor_workspace. The two C helpers are
/// textually different (the cursor copy spells the `align == 0` case out
/// instead of leaning on internal_power_of_two) but decide identically, so
/// one function serves both call sites.
///
/// `address` is 0 for a NULL workspace.
pub fn workspace(address: usize, bytes: u32, need: u32, alignment: u8) Err {
    if (address == 0) return err_null_ptr;
    if (bytes < need) return err_no_mem;
    if (!powerOfTwo(@as(u32, alignment))) return err_invalid_state;
    if ((address % @as(usize, alignment)) != 0) return err_invalid_arg;
    return ok;
}

// Portable path syntax.

/// internal_component: reject an empty, `.` or `..` component.
pub fn componentStatus(path: [*]const u8, start: u16, length: u16) Err {
    if (length == 0) return err_invalid_arg;
    if (length == 1) {
        if (path[start] == '.') return err_access_denied;
    }
    if (length == 2) {
        if (path[start] == '.') {
            if (path[start +% 1] == '.') return err_access_denied;
        }
    }
    return ok;
}

/// internal_fw_fs_scan_components: walk the bytes after the leading '/'.
pub fn scanComponents(caps: *const Caps, path: [*]const u8) Err {
    var component_start: u16 = 1;
    var component_len: u16 = 0;
    var i: u16 = 1;
    while (i < caps.path_max_bytes) : (i +%= 1) {
        const value = path[i];
        if (value == 0) return componentStatus(path, component_start, component_len);
        if (value == '/') {
            const component = componentStatus(path, component_start, component_len);
            if (component != ok) return component;
            component_start = i +% 1;
            component_len = 0;
            continue;
        }
        if (value == ':') return err_access_denied;
        if (value == '\\') return err_access_denied;
        if (value < ascii_space) return err_invalid_arg;
        if (value == ascii_delete) return err_invalid_arg;
        component_len +%= 1;
        if (component_len > caps.name_max_bytes) return err_invalid_size;
    }
    return err_invalid_size;
}

/// fw_fs_path_validate with both pointers already known non-NULL.
pub fn pathValidate(caps: *const Caps, path: [*]const u8) Err {
    if (caps.path_max_bytes < 2) return err_invalid_state;
    if (caps.path_max_bytes > path_cap) return err_invalid_state;
    if (caps.name_max_bytes == 0) return err_invalid_state;
    if (path[0] != '/') return err_invalid_arg;
    if (path[1] == 0) return ok;
    return scanComponents(caps, path);
}

/// True when the path names the root, i.e. `path[1] == '\0'`.
pub fn isRoot(path: [*]const u8) bool {
    return path[1] == 0;
}

// Backend answer coherence at the trust boundary.

/// The four fw_fs_stat coherence predicates, kept separate so each one is
/// reachable on its own from the tests.
pub fn statTypeInvalid(value: *const Stat) bool {
    return @as(u32, value.node_type) > @as(u32, node_other);
}

pub fn statMissingInvalid(value: *const Stat) bool {
    return !value.exists and ((value.node_type != node_none) or (value.size_bytes != 0));
}

pub fn statPresentInvalid(value: *const Stat) bool {
    return value.exists and (value.node_type == node_none);
}

pub fn statDirectoryInvalid(value: *const Stat) bool {
    return (value.node_type == node_directory) and (value.size_bytes != 0);
}

/// True when a backend stat answer must be scrubbed and refused.
pub fn statIncoherent(value: *const Stat) bool {
    return statTypeInvalid(value) or statMissingInvalid(value) or
        statPresentInvalid(value) or statDirectoryInvalid(value);
}

/// True when a backend space answer must be scrubbed and refused.
pub fn spaceIncoherent(value: *const Space) bool {
    return (value.free_bytes > value.total_bytes) or (value.used_bytes > value.total_bytes);
}

/// internal_cursor_entry: bounded NUL termination, portable leaf syntax,
/// node type and the directory-size invariant.
pub fn entryStatus(caps: *const Caps, entry: *const DirentValue) Err {
    if ((entry.name_bytes == 0) or (entry.name_bytes > caps.name_max_bytes) or
        (entry.name_bytes >= path_cap))
    {
        return err_invalid_state;
    }
    if (entry.name[entry.name_bytes] != 0) return err_invalid_state;
    if (nulBoundedLen(&entry.name) != entry.name_bytes) return err_invalid_state;
    if ((entry.node_type == node_none) or
        (@as(u32, entry.node_type) > @as(u32, node_other)) or
        ((entry.node_type == node_directory) and (entry.size_bytes != 0)))
    {
        return err_invalid_state;
    }
    var path: [path_cap]u8 = @splat(0);
    path[0] = '/';
    // The C copies name_bytes + 1 bytes to &path[1]; with name_bytes == 511
    // that runs one byte past the buffer, so the copy is bounded here. Every
    // entry the guards above admit with a validatable leaf copies identically.
    const copy = @min(@as(usize, entry.name_bytes) + 1, path.len - 1);
    @memcpy(path[1 .. 1 + copy], entry.name[0..copy]);
    return if (pathValidate(caps, &path) == ok) ok else err_invalid_state;
}

/// Bounded NUL-terminated string length up to `path_cap`.
pub fn nulBoundedLen(name: *const [path_cap]u8) u16 {
    var i: u16 = 0;
    while (i < path_cap) : (i += 1) {
        if (name[i] == 0) return i;
    }
    return path_cap;
}

// Bind-time validation, expressed over vtable presence rather than pointers.

/// Which namespace operations a candidate vtable actually carries.
pub const NamespacePresence = struct {
    stat: bool = false,
    listdir: bool = false,
    dir_open: bool = false,
    dir_next: bool = false,
    dir_close: bool = false,
    mkdir: bool = false,
    unlink: bool = false,
    rmdir: bool = false,
    rename: bool = false,
    space: bool = false,
};

/// Which stream operations a candidate vtable actually carries.
pub const StreamPresence = struct {
    open: bool = false,
    read: bool = false,
    write: bool = false,
    seek: bool = false,
    tell: bool = false,
    size: bool = false,
    sync: bool = false,
    close: bool = false,
};

/// Which transaction operations a candidate vtable actually carries.
pub const TransactionPresence = struct {
    begin: bool = false,
    write: bool = false,
    seek: bool = false,
    validate: bool = false,
    commit: bool = false,
    abort: bool = false,
};

/// internal_interfaces, in the C's exact grouping order. A null transaction
/// vtable is allowed and ends the check early.
pub fn interfacesStatus(
    names: NamespacePresence,
    streams: StreamPresence,
    transactions: ?TransactionPresence,
) Err {
    if (!names.stat or !names.listdir) return err_invalid_arg;
    if (!names.dir_open or !names.dir_next or !names.dir_close) return err_invalid_arg;
    if (!names.mkdir or !names.unlink) return err_invalid_arg;
    if (!names.rmdir or !names.rename) return err_invalid_arg;
    if (!streams.open or !streams.read) return err_invalid_arg;
    if (!streams.write or !streams.close) return err_invalid_arg;
    if (!streams.seek or !streams.tell or !streams.size) return err_invalid_arg;
    const txn = transactions orelse return ok;
    if (!txn.begin or !txn.write) return err_invalid_arg;
    if (!txn.seek or !txn.validate) return err_invalid_arg;
    return if (!txn.commit or !txn.abort) err_invalid_arg else ok;
}

/// internal_fw_fs_caps_validate.
pub fn capsStatus(
    caps: *const Caps,
    has_space: bool,
    has_sync: bool,
    has_transaction_iface: bool,
) Err {
    const required: u32 = cap_namespace | cap_stream;
    if ((caps.flags & required) != required) return err_invalid_arg;
    if (((caps.flags & cap_space_query) != 0) and !has_space) return err_invalid_arg;
    if (((caps.flags & cap_file_sync) != 0) and !has_sync) return err_invalid_arg;
    if (((caps.flags & cap_durable_file_sync) != 0) and
        ((caps.flags & cap_file_sync) == 0)) return err_invalid_arg;
    if (((caps.flags & cap_transactions) != 0) and !has_transaction_iface) return err_invalid_arg;
    if (!powerOfTwo(caps.file_workspace_align)) return err_invalid_arg;
    if ((caps.directory_workspace_bytes == 0) or (caps.max_open_directories == 0) or
        !powerOfTwo(caps.directory_workspace_align)) return err_invalid_arg;
    if (!powerOfTwo(caps.transaction_workspace_align)) return err_invalid_arg;
    return ok;
}

// Mode, policy and transaction preamble arithmetic.

/// fw_fs_open's mode range and exclusive-create capability rule.
pub fn openModeStatus(mode: u8, flags: u32) Err {
    if (@as(u32, mode) > @as(u32, open_create_new)) return err_invalid_arg;
    if (mode == open_create_new) {
        if ((flags & cap_create_exclusive) == 0) return err_not_supported;
    }
    return ok;
}

/// fw_fs_rename's replace / no-replace capability rule.
pub fn renameCapabilityStatus(flags: u32, replace: bool) Err {
    if (replace) {
        if ((flags & cap_atomic_replace) == 0) return err_not_supported;
    } else if ((flags & cap_atomic_noreplace) == 0) {
        return err_not_supported;
    }
    return ok;
}

/// internal_fw_fs_transaction_preamble. A missing vtable answers
/// not_supported when the port never claimed transactions at all, and
/// not_initialized when it did.
pub fn transactionPreamble(flags: u32, has_iface: bool, active: bool, policy: u8) Err {
    if (!has_iface) {
        return if ((flags & cap_transactions) == 0) err_not_supported else err_not_initialized;
    }
    if ((flags & cap_transactions) == 0) return err_not_supported;
    if (active) return err_busy;
    if (@as(u32, policy) > @as(u32, txn_replace_atomic)) return err_invalid_arg;
    if (policy == txn_replace_atomic) {
        if ((flags & cap_atomic_replace) == 0) return err_not_supported;
    } else if ((flags & cap_atomic_noreplace) == 0) {
        return err_not_supported;
    }
    return ok;
}

test "power of two rejects zero and non powers" {
    try std.testing.expect(!core.powerOfTwo(0));
    try std.testing.expect(core.powerOfTwo(1));
    try std.testing.expect(core.powerOfTwo(2));
    try std.testing.expect(!core.powerOfTwo(3));
    try std.testing.expect(core.powerOfTwo(256));
    try std.testing.expect(!core.powerOfTwo(0x8000_0001));
    try std.testing.expect(core.powerOfTwo(0x8000_0000));
}

test "workspace guard order is null, size, alignment metadata, address" {
    try std.testing.expectEqual(core.err_null_ptr, core.workspace(0, 64, 32, 4));
    try std.testing.expectEqual(core.err_no_mem, core.workspace(0x1000, 16, 32, 4));
    try std.testing.expectEqual(core.err_invalid_state, core.workspace(0x1000, 64, 32, 0));
    try std.testing.expectEqual(core.err_invalid_state, core.workspace(0x1000, 64, 32, 6));
    try std.testing.expectEqual(core.err_invalid_arg, core.workspace(0x1002, 64, 32, 4));
    try std.testing.expectEqual(core.ok, core.workspace(0x1000, 64, 32, 4));
}

test "workspace accepts an exactly sized region" {
    try std.testing.expectEqual(core.ok, core.workspace(0x2000, 32, 32, 8));
    try std.testing.expectEqual(core.err_no_mem, core.workspace(0x2000, 31, 32, 8));
}

test "component guard rejects empty, dot and dotdot" {
    const path = "/a/./../ab";
    try std.testing.expectEqual(core.err_invalid_arg, core.componentStatus(path, 1, 0));
    try std.testing.expectEqual(core.err_access_denied, core.componentStatus(path, 3, 1));
    try std.testing.expectEqual(core.err_access_denied, core.componentStatus(path, 5, 2));
    try std.testing.expectEqual(core.ok, core.componentStatus(path, 1, 1));
    try std.testing.expectEqual(core.ok, core.componentStatus(path, 8, 2));
}

test "a single dot only trips at length one" {
    const path = "/.x";
    try std.testing.expectEqual(core.ok, core.componentStatus(path, 1, 2));
}

test "caps sanity is judged before the path itself" {
    var caps = baseCaps();
    caps.path_max_bytes = 1;
    try std.testing.expectEqual(core.err_invalid_state, validate(&caps, "/a"));
    caps.path_max_bytes = core.path_cap + 1;
    try std.testing.expectEqual(core.err_invalid_state, validate(&caps, "/a"));
    caps = baseCaps();
    caps.name_max_bytes = 0;
    try std.testing.expectEqual(core.err_invalid_state, validate(&caps, "/a"));
}

test "root and ordinary paths validate" {
    const caps = baseCaps();
    try std.testing.expectEqual(core.ok, validate(&caps, "/"));
    try std.testing.expectEqual(core.ok, validate(&caps, "/a"));
    try std.testing.expectEqual(core.ok, validate(&caps, "/dir/file.bin"));
    try std.testing.expectEqual(core.err_invalid_arg, validate(&caps, "relative"));
}

test "path syntax rejects the portable hazards" {
    const caps = baseCaps();
    try std.testing.expectEqual(core.err_access_denied, validate(&caps, "/a/../b"));
    try std.testing.expectEqual(core.err_access_denied, validate(&caps, "/a/./b"));
    try std.testing.expectEqual(core.err_access_denied, validate(&caps, "/c:/b"));
    try std.testing.expectEqual(core.err_access_denied, validate(&caps, "/a\\b"));
    try std.testing.expectEqual(core.err_invalid_arg, validate(&caps, "/a\tb"));
    try std.testing.expectEqual(core.err_invalid_arg, validate(&caps, "/a\x7fb"));
    try std.testing.expectEqual(core.err_invalid_arg, validate(&caps, "/a//b"));
    try std.testing.expectEqual(core.err_invalid_arg, validate(&caps, "/a/"));
}

test "a trailing dot component is rejected at the NUL" {
    const caps = baseCaps();
    try std.testing.expectEqual(core.err_access_denied, validate(&caps, "/a/."));
    try std.testing.expectEqual(core.err_access_denied, validate(&caps, "/a/.."));
}

test "component length is capped by name_max_bytes" {
    var caps = baseCaps();
    caps.name_max_bytes = 3;
    try std.testing.expectEqual(core.ok, validate(&caps, "/abc"));
    try std.testing.expectEqual(core.err_invalid_size, validate(&caps, "/abcd"));
    try std.testing.expectEqual(core.ok, validate(&caps, "/abc/abc"));
    try std.testing.expectEqual(core.err_invalid_size, validate(&caps, "/abc/abcd"));
}

test "an unterminated path runs out at path_max_bytes" {
    var caps = baseCaps();
    caps.path_max_bytes = 8;
    caps.name_max_bytes = 64;
    try std.testing.expectEqual(core.err_invalid_size, validate(&caps, "/abcdefghij"));
    try std.testing.expectEqual(core.ok, validate(&caps, "/abcdef"));
}

// Baseline is the coherent missing stat `{exists=false, type=none, size=0}`.
// Each predicate is then made true alone: invalid type, missing with non-none
// type, missing with nonzero size, present with none type, and directory with
// nonzero size. For `statMissingInvalid`, compare the baseline against each
// missing mutation; for `statDirectoryInvalid`, compare directory size 0/1.
test "stat coherence predicates are individually reachable" {
    var value: core.Stat = .{ .exists = true, .node_type = 9 };
    try std.testing.expect(core.statTypeInvalid(&value));

    value = .{ .exists = false, .node_type = core.node_none, .size_bytes = 0 };
    try std.testing.expect(!core.statMissingInvalid(&value));
    value = .{ .exists = true, .node_type = core.node_file };
    try std.testing.expect(!core.statMissingInvalid(&value));
    value = .{ .exists = false, .node_type = core.node_file };
    try std.testing.expect(core.statMissingInvalid(&value));
    value = .{ .exists = false, .node_type = core.node_none, .size_bytes = 7 };
    try std.testing.expect(core.statMissingInvalid(&value));

    value = .{ .exists = false, .node_type = core.node_none };
    try std.testing.expect(!core.statPresentInvalid(&value));
    value = .{ .exists = true, .node_type = core.node_file };
    try std.testing.expect(!core.statPresentInvalid(&value));
    value = .{ .exists = true, .node_type = core.node_none };
    try std.testing.expect(core.statPresentInvalid(&value));

    value = .{ .exists = true, .node_type = core.node_file, .size_bytes = 1 };
    try std.testing.expect(!core.statDirectoryInvalid(&value));
    value = .{ .exists = true, .node_type = core.node_directory };
    try std.testing.expect(!core.statDirectoryInvalid(&value));
    value = .{ .exists = true, .node_type = core.node_directory, .size_bytes = 1 };
    try std.testing.expect(core.statDirectoryInvalid(&value));
}

// A present file, missing none/zero, and present directory/zero each keep all
// four `statIncoherent` disjuncts false. The following individually-invalid
// vectors each make exactly one disjunct true.
test "a coherent stat answer survives" {
    var value: core.Stat = .{ .exists = true, .node_type = core.node_file, .size_bytes = 12 };
    try std.testing.expect(!core.statIncoherent(&value));
    value = .{ .exists = true, .node_type = 9 };
    try std.testing.expect(core.statIncoherent(&value));
    value = .{ .exists = false, .node_type = core.node_file };
    try std.testing.expect(core.statIncoherent(&value));
    value = .{ .exists = true, .node_type = core.node_none };
    try std.testing.expect(core.statIncoherent(&value));
    value = .{ .exists = true, .node_type = core.node_directory, .size_bytes = 1 };
    try std.testing.expect(core.statIncoherent(&value));
    value = .{ .exists = false, .node_type = core.node_none, .size_bytes = 0 };
    try std.testing.expect(!core.statIncoherent(&value));
    value = .{ .exists = true, .node_type = core.node_directory, .size_bytes = 0 };
    try std.testing.expect(!core.statIncoherent(&value));
}

// Baseline `{total=100, free=40, used=60}` is coherent. Holding used at 60,
// free 101 independently makes the first disjunct true; holding free at 0,
// used 101 independently makes the second true.
test "space coherence compares both halves against the total" {
    var value: core.Space = .{ .total_bytes = 100, .free_bytes = 40, .used_bytes = 60 };
    try std.testing.expect(!core.spaceIncoherent(&value));
    value.free_bytes = 101;
    try std.testing.expect(core.spaceIncoherent(&value));
    value = .{ .total_bytes = 100, .used_bytes = 101 };
    try std.testing.expect(core.spaceIncoherent(&value));
}

fn entryNamed(name: []const u8, node_type: u8, size: u64) core.DirentValue {
    var entry: core.DirentValue = .{ .node_type = node_type, .size_bytes = size };
    @memcpy(entry.name[0..name.len], name);
    entry.name_bytes = @intCast(name.len);
    return entry;
}

test "a well formed directory entry is accepted" {
    const caps = baseCaps();
    const entry = entryNamed("report.txt", core.node_file, 42);
    try std.testing.expectEqual(core.ok, core.entryStatus(&caps, &entry));
}

// Accepted `name_bytes=2` is the baseline. Zero, greater than the configured
// name limit, and equal to `path_cap` independently make each name-length
// disjunct true (the last uses a cap equal to `path_cap`). For the type group,
// a valid file is the baseline; none, an out-of-range type, and directory
// with nonzero size independently make each disjunct true. Directory/zero
// size is also checked as the false outcome of the final conjunction.
test "entry guards catch every cursor contract break" {
    const caps = baseCaps();
    var entry = entryNamed("ok", core.node_file, 1);
    try std.testing.expectEqual(core.ok, core.entryStatus(&caps, &entry));
    entry.name_bytes = 0;
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));

    entry = entryNamed("ok", core.node_file, 1);
    entry.name_bytes = caps.name_max_bytes + 1;
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));

    entry = entryNamed("ok", core.node_file, 1);
    entry.name_bytes = 3;
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));

    entry = entryNamed("ok", core.node_none, 0);
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));

    entry = entryNamed("ok", 5, 0);
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));

    var path_cap_caps = caps;
    path_cap_caps.name_max_bytes = core.path_cap;
    entry = entryNamed("", core.node_file, 0);
    entry.name_bytes = core.path_cap;
    try std.testing.expectEqual(
        core.err_invalid_state,
        core.entryStatus(&path_cap_caps, &entry),
    );

    entry = entryNamed("sub", core.node_directory, 8);
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));

    entry = entryNamed("sub", core.node_directory, 0);
    try std.testing.expectEqual(core.ok, core.entryStatus(&caps, &entry));
}

test "an embedded NUL makes the copied name incoherent" {
    const caps = baseCaps();
    var entry = entryNamed("ab", core.node_file, 1);
    entry.name[1] = 0;
    entry.name_bytes = 2;
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));
}

test "a leaf that fails path syntax is refused" {
    const caps = baseCaps();
    var entry = entryNamed("..", core.node_directory, 0);
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));
    // A separator inside a leaf is NOT caught: the C composes "/" + name and
    // validates that, so "a/b" becomes the perfectly legal path "/a/b". Pinned
    // deliberately, because it is the C's behaviour.
    entry = entryNamed("a/b", core.node_file, 1);
    try std.testing.expectEqual(core.ok, core.entryStatus(&caps, &entry));
    entry = entryNamed("c:x", core.node_file, 1);
    try std.testing.expectEqual(core.err_invalid_state, core.entryStatus(&caps, &entry));
}

test "bounded name length matches strnlen" {
    var buffer: [core.path_cap]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), core.nulBoundedLen(&buffer));
    @memcpy(buffer[0..3], "abc");
    try std.testing.expectEqual(@as(u16, 3), core.nulBoundedLen(&buffer));
    buffer = @splat('x');
    try std.testing.expectEqual(core.path_cap, core.nulBoundedLen(&buffer));
}

fn fullNames() core.NamespacePresence {
    return .{
        .stat = true,
        .listdir = true,
        .dir_open = true,
        .dir_next = true,
        .dir_close = true,
        .mkdir = true,
        .unlink = true,
        .rmdir = true,
        .rename = true,
        .space = true,
    };
}

fn fullStreams() core.StreamPresence {
    return .{
        .open = true,
        .read = true,
        .write = true,
        .seek = true,
        .tell = true,
        .size = true,
        .sync = true,
        .close = true,
    };
}

fn fullTransactions() core.TransactionPresence {
    return .{
        .begin = true,
        .write = true,
        .seek = true,
        .validate = true,
        .commit = true,
        .abort = true,
    };
}

test "a complete vtable set binds" {
    try std.testing.expectEqual(
        core.ok,
        core.interfacesStatus(fullNames(), fullStreams(), fullTransactions()),
    );
    try std.testing.expectEqual(core.ok, core.interfacesStatus(fullNames(), fullStreams(), null));
}

test "space and sync stay optional for binding" {
    var names = fullNames();
    names.space = false;
    var streams = fullStreams();
    streams.sync = false;
    try std.testing.expectEqual(core.ok, core.interfacesStatus(names, streams, null));
}

// `fullNames()` returns success. Clearing each required namespace slot in
// turn independently changes the result to invalid-argument, covering both
// operands in each grouped `or` decision (including dir_open/next/close,
// mkdir/unlink, and rmdir/rename). The optional `space` slot is tested above.
test "every required namespace slot is checked" {
    const required = [_][]const u8{
        "stat",      "listdir", "dir_open", "dir_next",
        "mkdir",     "unlink",  "rmdir",    "rename",
        "dir_close",
    };
    inline for (required) |field| {
        var names = fullNames();
        @field(names, field) = false;
        try std.testing.expectEqual(
            core.err_invalid_arg,
            core.interfacesStatus(names, fullStreams(), null),
        );
    }
}

// `fullStreams()` returns success. Clearing each required stream slot in
// turn independently changes the result to invalid-argument, covering both
// operands in open/read, write/close, and all three seek/tell/size checks.
test "every required stream slot is checked" {
    const required = [_][]const u8{ "open", "read", "write", "close", "seek", "tell", "size" };
    inline for (required) |field| {
        var streams = fullStreams();
        @field(streams, field) = false;
        try std.testing.expectEqual(
            core.err_invalid_arg,
            core.interfacesStatus(fullNames(), streams, null),
        );
    }
}

// A complete transaction table returns success. Clearing each field in turn
// independently changes the result to invalid-argument, covering both
// operands in begin/write, seek/validate, and commit/abort. Null is the
// separate allowed-table outcome covered by the complete-vtable test.
test "every transaction slot is checked once a table is offered" {
    try std.testing.expectEqual(
        core.ok,
        core.interfacesStatus(fullNames(), fullStreams(), fullTransactions()),
    );
    const required = [_][]const u8{ "begin", "write", "seek", "validate", "commit", "abort" };
    inline for (required) |field| {
        var transactions = fullTransactions();
        @field(transactions, field) = false;
        try std.testing.expectEqual(
            core.err_invalid_arg,
            core.interfacesStatus(fullNames(), fullStreams(), transactions),
        );
    }
}

// With all other flags unchanged, namespace-only and stream-only each fail,
// proving each required capability bit is independently necessary; both set
// is the passing baseline.
test "caps validation demands the two mandatory capabilities" {
    var caps = baseCaps();
    caps.flags = core.cap_namespace;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));
    caps.flags = core.cap_stream;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));
    caps = baseCaps();
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, false, false, false));
}

// Each pair has an unclaimed/operation-absent passing baseline, a claimed
// capability with the operation absent that fails, and (for the operation
// condition) the same claimed capability with the operation present that
// passes. Durable-file-sync has durable absent/file-sync absent (pass),
// durable present/file-sync absent (fail), and durable present/file-sync
// present (pass), independently toggling both conditions.
test "a claimed capability must have its operation behind it" {
    var caps = baseCaps();
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, false, true, true));
    caps.flags |= core.cap_space_query;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, false, true, true));
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, true, true, true));

    caps = baseCaps();
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, true, false, true));
    caps.flags |= core.cap_file_sync;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, false, true));
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, true, true, true));

    caps = baseCaps();
    caps.flags |= core.cap_durable_file_sync;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));
    caps.flags |= core.cap_file_sync;
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, true, true, true));

    caps = baseCaps();
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, true, true, false));
    caps.flags |= core.cap_transactions;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, false));
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, true, true, true));
}

// Starting from valid workspace metadata, each directory validity term is
// independently falsified: nonzero bytes to zero, nonzero open-directory
// limit to zero, and power-of-two alignment to non-power-of-two. File and
// transaction alignment are separately covered as single-condition guards.
test "workspace metadata must be coherent to bind" {
    var caps = baseCaps();
    try std.testing.expectEqual(core.ok, core.capsStatus(&caps, true, true, true));
    caps.file_workspace_align = 0;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));

    caps = baseCaps();
    caps.directory_workspace_bytes = 0;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));

    caps = baseCaps();
    caps.max_open_directories = 0;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));

    caps = baseCaps();
    caps.directory_workspace_align = 3;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));

    caps = baseCaps();
    caps.transaction_workspace_align = 0;
    try std.testing.expectEqual(core.err_invalid_arg, core.capsStatus(&caps, true, true, true));
}

test "open mode range and the exclusive create capability" {
    const plain = core.cap_namespace | core.cap_stream;
    try std.testing.expectEqual(core.ok, core.openModeStatus(core.open_read, plain));
    try std.testing.expectEqual(core.ok, core.openModeStatus(core.open_append, plain));
    try std.testing.expectEqual(core.err_invalid_arg, core.openModeStatus(4, plain));
    try std.testing.expectEqual(
        core.err_not_supported,
        core.openModeStatus(core.open_create_new, plain),
    );
    try std.testing.expectEqual(
        core.ok,
        core.openModeStatus(core.open_create_new, plain | core.cap_create_exclusive),
    );
}

test "rename picks the capability matching the replace flag" {
    try std.testing.expectEqual(
        core.err_not_supported,
        core.renameCapabilityStatus(0, true),
    );
    try std.testing.expectEqual(
        core.ok,
        core.renameCapabilityStatus(core.cap_atomic_replace, true),
    );
    try std.testing.expectEqual(
        core.err_not_supported,
        core.renameCapabilityStatus(core.cap_atomic_replace, false),
    );
    try std.testing.expectEqual(
        core.ok,
        core.renameCapabilityStatus(core.cap_atomic_noreplace, false),
    );
}

test "a missing transaction vtable answers by whether the port claimed one" {
    try std.testing.expectEqual(
        core.err_not_supported,
        core.transactionPreamble(0, false, false, core.txn_create_new),
    );
    try std.testing.expectEqual(
        core.err_not_initialized,
        core.transactionPreamble(core.cap_transactions, false, false, core.txn_create_new),
    );
}

test "transaction preamble order is capability, busy, policy range, policy support" {
    const noreplace = core.cap_transactions | core.cap_atomic_noreplace;
    try std.testing.expectEqual(
        core.err_not_supported,
        core.transactionPreamble(core.cap_atomic_noreplace, true, false, core.txn_create_new),
    );
    try std.testing.expectEqual(
        core.err_busy,
        core.transactionPreamble(noreplace, true, true, core.txn_create_new),
    );
    try std.testing.expectEqual(
        core.err_invalid_arg,
        core.transactionPreamble(noreplace, true, false, 2),
    );
    try std.testing.expectEqual(
        core.err_not_supported,
        core.transactionPreamble(noreplace, true, false, core.txn_replace_atomic),
    );
    try std.testing.expectEqual(
        core.ok,
        core.transactionPreamble(noreplace, true, false, core.txn_create_new),
    );
    try std.testing.expectEqual(
        core.ok,
        core.transactionPreamble(
            core.cap_transactions | core.cap_atomic_replace,
            true,
            false,
            core.txn_replace_atomic,
        ),
    );
}

test "root detection reads the second byte" {
    try std.testing.expect(core.isRoot("/"));
    try std.testing.expect(!core.isRoot("/a"));
}

const core = @This();

fn baseCaps() core.Caps {
    return .{
        .max_file_bytes = 1 << 30,
        .flags = core.cap_namespace | core.cap_stream,
        .file_workspace_bytes = 32,
        .directory_workspace_bytes = 64,
        .transaction_workspace_bytes = 48,
        .path_max_bytes = 256,
        .name_max_bytes = 64,
        .max_open_files = 4,
        .max_open_directories = 2,
        .file_workspace_align = 4,
        .directory_workspace_align = 4,
        .transaction_workspace_align = 4,
    };
}

fn validate(caps: *const core.Caps, path: []const u8) core.Err {
    return core.pathValidate(caps, path.ptr);
}
