//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig `fw_fs` hook stand-ins for `ra8_io` format registry and VFS tests.

/// Build typed `fw_fs` hook stand-ins bound to the caller's `FsDir` and
/// `FsDirent` types without pulling test stubs into production `src/`.
pub fn Make(comptime FsDir: type, comptime FsDirent: type, comptime not_supported: u16) type {
    return struct {
        /// The type `ra8_fs_probe` reports, or null for a failing probe.
        pub var probe_type: ?i32 = null;
        /// Entries `ra8_fs_dir_next` hands out before reporting the end.
        pub var dir_entries: u32 = 0;
        /// `ra8_fs_dir_close` calls since the last reset.
        pub var dir_closes: u32 = 0;

        fn stubProbe(_: *const anyopaque, out: *i32) u16 {
            out.* = probe_type orelse return not_supported;
            return 0;
        }

        fn stubDirOpen(_: ?*anyopaque, _: [*:0]const u8, raw_dir: *anyopaque) u16 {
            const dir: *FsDir = @ptrCast(@alignCast(raw_dir));
            dir.is_open = true;
            return 0;
        }

        fn stubDirNext(_: *anyopaque, raw_out: *anyopaque, present: *bool) u16 {
            const out: *FsDirent = @ptrCast(@alignCast(raw_out));
            present.* = dir_entries > 0;
            if (dir_entries == 0) return 0;
            dir_entries -= 1;
            out.name[0] = 'a';
            out.attr = 0x20;
            out.size_bytes = 7;
            return 0;
        }

        fn stubDirClose(raw_dir: *anyopaque) u16 {
            const dir: *FsDir = @ptrCast(@alignCast(raw_dir));
            dir.is_open = false;
            dir_closes += 1;
            return 0;
        }

        pub fn reset(fs_hooks: anytype) void {
            probe_type = null;
            dir_entries = 0;
            dir_closes = 0;
            fs_hooks.* = .{
                .probe = stubProbe,
                .dir_open = stubDirOpen,
                .dir_next = stubDirNext,
                .dir_close = stubDirClose,
            };
        }
    };
}
