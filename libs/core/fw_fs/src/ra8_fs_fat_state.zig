//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared FAT/exFAT module state: the one scratch buffer, the read-only
//! zero sector, and the mount/file tables with their slot allocators.
//! (RA8FW-1143); nothing consumes
//! these from C any more. The four-role sector arena and its `sec_*`
//! accessors moved to `ra8_fs_fat_bytes.zig` (RA8FW-1137), and the
//! test suites bind their role buffers onto its rows.

const std = @import("std");
const c = @import("standalone_fs_types.zig");

/// Single max-sector scratch buffer reused across all I/O. Shared by every
/// FAT/exFAT translation unit; sized to `ra8_fs_sector_max` so a 4Kn
/// medium fits without allocation.
pub export var fs_scratch: [c.ra8_fs_sector_max]u8 = @splat(0);

/// One whole sector of zero bytes, in read-only storage. The shared source
/// for every zero-fill write (fresh directory clusters, cluster tails).
pub const zero_sector: [c.ra8_fs_sector_max]u8 = @splat(0);

/// Mount table -- max `ra8_fs_max_mounts` simultaneous volumes.
/// Static because firmware does not allocate; the adapter is
/// single-threaded by contract and callers serialise mount/unmount.
var mount_slots: [c.ra8_fs_max_mounts]c.FsMount = @splat(.{});

/// File handle table -- max `ra8_fs_max_files` open at once.
pub var file_slots: [c.ra8_fs_max_files]c.FsFile = @splat(.{});

/// Allocate a free entry from the mount table; returns NULL if full.
///
/// Linear scan of `mount_slots` for an entry with `in_use == 0`. The caller
/// serialises mount/unmount operations; not thread-safe. The returned
/// pointer remains valid for the program lifetime.
pub fn alloc_mount_slot() ?*c.FsMount {
    for (&mount_slots) |*m| {
        if (m.in_use == 0) return m;
    }
    return null;
}

/// Allocate a free entry from the file handle table; returns NULL if full.
/// Linear scan of `file_slots` for an entry with `in_use == 0`. The caller
/// sets `in_use` on the slot it takes; not thread-safe.
pub fn alloc_file_slot() ?*c.FsFile {
    for (&file_slots) |*f| {
        if (f.in_use == 0) return f;
    }
    return null;
}

/// Test surface: clear every file slot, as the zero-initialised table
/// starts out.
pub fn filesReset() void {
    for (&file_slots) |*f| f.* = .{};
}

/// Test surface: mark every file slot busy, standing in for a full table.
pub fn filesFill() void {
    for (&file_slots) |*f| f.in_use = 1;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Host tests for the shared FAT/exFAT module state: the scratch and zero
    // sectors, and the mount/file slot allocators moved out of
    // sibling modules (RA8FW-1143).

    const fs = @import("root.zig");
    const st = fs.fat_state;

    test "fs_scratch is full sector size and starts zeroed" {
        try std.testing.expectEqual(@as(usize, c.ra8_fs_sector_max), st.fs_scratch.len);
        for (st.fs_scratch) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    test "zero_sector is a full sector of zeros" {
        try std.testing.expectEqual(@as(usize, c.ra8_fs_sector_max), st.zero_sector.len);
        for (st.zero_sector) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    test "file allocator hands out distinct slots, then exhausts" {
        st.filesReset();
        var first: usize = c.ra8_fs_max_files;
        var taken: usize = 0;
        while (taken < c.ra8_fs_max_files) : (taken += 1) {
            const f = st.alloc_file_slot();
            try std.testing.expect(f != null);
            const idx = (@intFromPtr(f.?) - @intFromPtr(&st.file_slots)) / @sizeOf(c.FsFile);
            if (taken == 0) first = idx;
            try std.testing.expectEqual(first + taken, idx);
            f.?.in_use = 1;
        }
        try std.testing.expect(st.alloc_file_slot() == null);
        st.filesReset();
        try std.testing.expect(st.alloc_file_slot() != null);
    }

    test "filesFill stands in for a full table" {
        defer st.filesReset();
        st.filesReset();
        st.filesFill();
        try std.testing.expect(st.alloc_file_slot() == null);
    }

    test "mount allocator mirrors the file allocator" {
        defer for (&mount_slots) |*m| {
            m.* = .{};
        };
        var i: usize = 0;
        while (i < c.ra8_fs_max_mounts) : (i += 1) {
            const m = st.alloc_mount_slot();
            try std.testing.expect(m != null);
            m.?.in_use = 1;
        }
        try std.testing.expect(st.alloc_mount_slot() == null);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
