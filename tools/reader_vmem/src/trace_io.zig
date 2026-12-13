//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Atomic same-directory trace publisher and raw-descriptor stderr diagnostics.

const std = @import("std");

const max_temp_attempts: u32 = 128;
const buf_cap: usize = 16 * 1024;

pub fn diag(text: []const u8) void {
    var offset: usize = 0;
    while (offset < text.len) {
        const written = std.c.write(std.posix.STDERR_FILENO, text.ptr + offset, text.len - offset);
        if (written < 0) {
            if (std.c._errno().* == @intFromEnum(std.posix.E.INTR)) continue;
            return;
        }
        if (written == 0) return;
        offset += @intCast(written);
    }
}

pub fn diagZ(text: [*:0]const u8) void {
    diag(std.mem.span(text));
}

pub fn diagU64(value: u64) void {
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "{d}", .{value}) catch return;
    diag(s);
}

pub const Trace = struct {
    io: std.Io,
    parent_dir: std.Io.Dir,
    file: ?std.Io.File,
    final_name: []const u8,
    temp_name: [256]u8 = undefined,
    temp_name_len: usize = 0,
    buf: [buf_cap]u8 = undefined,
    buf_len: usize = 0,
    dir_open: bool = true,
    failed: bool = false,

    pub fn begin(io: std.Io, path: []const u8) ?Trace {
        if (path.len == 0 or path.len >= 4096) return null;
        const leaf = std.fs.path.basename(path);
        if (leaf.len == 0 or leaf.len >= 256) return null;
        if (std.mem.eql(u8, leaf, ".") or std.mem.eql(u8, leaf, "..")) return null;
        const parent_path = std.fs.path.dirname(path) orelse ".";

        var parent_dir = std.Io.Dir.cwd().openDir(io, parent_path, .{}) catch return null;
        var trace = Trace{
            .io = io,
            .parent_dir = parent_dir,
            .file = null,
            .final_name = leaf,
        };

        const pid: u64 = @intCast(std.c.getpid());
        var attempt: u32 = 0;
        while (attempt < max_temp_attempts) : (attempt += 1) {
            const name_slice = std.fmt.bufPrint(&trace.temp_name, ".reader_vmem.tmp.{d}.{d}", .{ pid, attempt }) catch {
                parent_dir.close(io);
                return null;
            };
            const created = parent_dir.createFile(io, name_slice, .{ .exclusive = true }) catch |err| switch (err) {
                error.PathAlreadyExists => continue,
                else => {
                    parent_dir.close(io);
                    return null;
                },
            };
            trace.file = created;
            trace.temp_name_len = name_slice.len;
            return trace;
        }
        parent_dir.close(io);
        return null;
    }

    fn flush(self: *Trace) bool {
        if (self.failed) return false;
        const f = self.file orelse {
            self.failed = true;
            return false;
        };
        if (self.buf_len > 0) {
            f.writeStreamingAll(self.io, self.buf[0..self.buf_len]) catch {
                self.failed = true;
                return false;
            };
            self.buf_len = 0;
        }
        return true;
    }

    pub fn reference(self: *Trace, object_id: u32, frame: u32) bool {
        if (self.failed or self.file == null) {
            self.failed = true;
            return false;
        }
        var line: [48]u8 = undefined;
        const slice = std.fmt.bufPrint(&line, "{d} {d}\n", .{ object_id, frame }) catch {
            self.failed = true;
            return false;
        };
        if (self.buf_len + slice.len > buf_cap) {
            if (!self.flush()) return false;
        }
        @memcpy(self.buf[self.buf_len .. self.buf_len + slice.len], slice);
        self.buf_len += slice.len;
        return true;
    }

    pub fn commit(self: *Trace) bool {
        if (self.failed or self.file == null) {
            self.abort();
            return false;
        }
        if (!self.flush()) {
            self.abort();
            return false;
        }
        const f = self.file.?;
        f.sync(self.io) catch {
            self.abort();
            return false;
        };
        f.close(self.io);
        self.file = null;

        const tmp = self.temp_name[0..self.temp_name_len];
        std.Io.Dir.rename(self.parent_dir, tmp, self.parent_dir, self.final_name, self.io) catch {
            self.abort();
            return false;
        };
        self.temp_name_len = 0;
        if (self.dir_open) {
            self.parent_dir.close(self.io);
            self.dir_open = false;
        }
        return true;
    }

    pub fn abort(self: *Trace) void {
        if (self.file) |f| {
            f.close(self.io);
            self.file = null;
        }
        if (self.temp_name_len > 0) {
            self.parent_dir.deleteFile(self.io, self.temp_name[0..self.temp_name_len]) catch {};
            self.temp_name_len = 0;
        }
        if (self.dir_open) {
            self.parent_dir.close(self.io);
            self.dir_open = false;
        }
    }
};
