//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed sandboxed file persistence helper for `.ra8app` SDK apps (`RA8FW-1807`).
//! Wraps `fileOpen`/`fileRead`/`fileWrite`/`fileClose` with CRC32C-checked
//! fixed-size record framing, zero heap allocation.

const std = @import("std");
const sys = @import("syscall.zig");

const Crc32c = std.hash.crc.@"CRC-32/ISCSI";

/// Sandboxed storage helper parameterized by `syscall.Client`.
pub fn Store(comptime Host: type) type {
    return struct {
        /// Write `data` to `path` (creating or truncating).
        pub fn writeAll(path: []const u8, data: []const u8) sys.Error!usize {
            const handle = try Host.fileOpen(path, sys.OpenFlag.write | sys.OpenFlag.create);
            defer Host.fileClose(handle) catch {};
            var written: usize = 0;
            while (written < data.len) {
                const n = try Host.fileWrite(handle, data[written..]);
                if (n == 0) break;
                written += n;
            }
            return written;
        }

        /// Read up to `out.len` bytes from `path`.
        pub fn readAll(path: []const u8, out: []u8) sys.Error![]u8 {
            const handle = try Host.fileOpen(path, sys.OpenFlag.read);
            defer Host.fileClose(handle) catch {};
            var total: usize = 0;
            while (total < out.len) {
                const n = try Host.fileRead(handle, out[total..]);
                if (n == 0) break;
                total += n;
            }
            return out[0..total];
        }

        /// Save an `extern struct` `value` with magic + Castagnoli CRC32C.
        pub fn saveRecord(comptime T: type, path: []const u8, magic: u32, value: T) sys.Error!void {
            const Frame = extern struct {
                magic: u32,
                crc32c: u32,
                payload: T,
            };
            const payload_bytes = std.mem.asBytes(&value);
            const frame: Frame = .{
                .magic = magic,
                .crc32c = Crc32c.hash(payload_bytes),
                .payload = value,
            };
            const written = try writeAll(path, std.mem.asBytes(&frame));
            if (written != @sizeOf(Frame)) return sys.Error.IoError;
        }

        /// Load and verify a CRC32C-framed `extern struct`; returns `null` if missing or corrupt.
        pub fn loadRecord(comptime T: type, path: []const u8, magic: u32) ?T {
            const Frame = extern struct {
                magic: u32,
                crc32c: u32,
                payload: T,
            };
            var raw: [@sizeOf(Frame)]u8 = undefined;
            const got = readAll(path, &raw) catch return null;
            if (got.len != @sizeOf(Frame)) return null;
            var frame: Frame = undefined;
            @memcpy(std.mem.asBytes(&frame), &raw);
            if (frame.magic != magic) return null;
            if (frame.crc32c != Crc32c.hash(std.mem.asBytes(&frame.payload))) return null;
            return frame.payload;
        }
    };
}
