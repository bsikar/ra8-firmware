//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Stream every requested `.rabook` into the mounted FAT32 image and prove the copy.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const fw_imgdec = @import("fw_imgdec");
const host = @import("mkbookimg.zig");

const err = fw_core.err;

const FormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_fs_format(backend: ?*const fw_fs.Backend, opts: ?*const FormatOpts) callconv(.c) err.ra8_err_t;

const InputIdentity = struct {
    device: u64,
    inode: u64,
    size: u64,
    modified_sec: i64,
    modified_nsec: c_long,
    changed_sec: i64,
    changed_nsec: c_long,
};

fn statFd(fd: c_int, identity: *InputIdentity, out_mode: *u32) bool {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .INO = true, .SIZE = true, .MTIME = true, .CTIME = true };
        if (std.c.statx(fd, "", std.os.linux.AT.EMPTY_PATH, mask, &stx) != 0) return false;
        out_mode.* = stx.mode;
        identity.* = .{
            .device = (@as(u64, stx.dev_major) << 32) | @as(u64, stx.dev_minor),
            .inode = stx.ino,
            .size = stx.size,
            .modified_sec = stx.mtime.sec,
            .modified_nsec = @intCast(stx.mtime.nsec),
            .changed_sec = stx.ctime.sec,
            .changed_nsec = @intCast(stx.ctime.nsec),
        };
        return true;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var meta: std.c.Stat = std.mem.zeroes(std.c.Stat);
        if (std.c.fstat(fd, &meta) != 0 or meta.size < 0) return false;
        const mod_ts = meta.mtime();
        const chg_ts = meta.ctime();
        out_mode.* = meta.mode;
        identity.* = .{
            .device = @bitCast(@as(i64, meta.dev)),
            .inode = meta.ino,
            .size = @intCast(meta.size),
            .modified_sec = mod_ts.sec,
            .modified_nsec = mod_ts.nsec,
            .changed_sec = chg_ts.sec,
            .changed_nsec = chg_ts.nsec,
        };
        return true;
    } else {
        return false;
    }
}

fn identityEqual(a: *const InputIdentity, b: *const InputIdentity) bool {
    return a.device == b.device and a.inode == b.inode and a.size == b.size and
        a.modified_sec == b.modified_sec and a.modified_nsec == b.modified_nsec and
        a.changed_sec == b.changed_sec and a.changed_nsec == b.changed_nsec;
}

fn inputSame(expected: *const InputIdentity, fd: c_int) bool {
    var observed: InputIdentity = undefined;
    var mode: u32 = 0;
    return statFd(fd, &observed, &mode) and identityEqual(expected, &observed);
}

fn inputOpen(path: [*:0]const u8, out_fd: *c_int, identity: *InputIdentity) bool {
    const open_flags: std.c.O = .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true };
    const fd = std.c.open(path, open_flags);
    if (fd < 0) return false;
    var mode: u32 = 0;
    if (!statFd(fd, identity, &mode) or (mode & std.c.S.IFMT) != std.c.S.IFREG or
        identity.size == 0 or identity.size > std.math.maxInt(u32))
    {
        _ = std.c.close(fd);
        return false;
    }
    out_fd.* = fd;
    return true;
}

fn noteContainer(fd: c_int, path: [:0]const u8) void {
    var head: [fw_imgdec.Limits.sniff_bytes]u8 = undefined;
    if (!host.preadExact(fd, 0, &head, head.len)) return;
    const named = fw_imgdec.name.identify(&head) catch return;
    host.diag("mkbookimg: note: ");
    host.diag(path);
    host.diag(" holds a ");
    host.diag(named.ext);
    host.diag(" container (");
    host.diag(named.mime);
    host.diag("), not a compiled book\n");
}

fn streamBook(mount: *fw_fs.Mount, name: [*:0]const u8, path: [:0]const u8, identity: *InputIdentity) bool {
    var input_fd: c_int = -1;
    if (!inputOpen(path.ptr, &input_fd, identity)) return false;
    noteContainer(input_fd, path);
    var card: ?*fw_fs.File = null;
    if (fw_fs.abi.ra8_fs_open(mount, name, fw_fs.mode_write, &card) != err.k_ra8_ok) {
        _ = std.c.close(input_fd);
        return false;
    }
    const card_file = card orelse {
        _ = std.c.close(input_fd);
        return false;
    };
    var chunk: [host.k_stream_chunk_bytes]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: usize = @intCast(@min(identity.size - offset, chunk.len));
        ok = host.preadExact(input_fd, offset, &chunk, take) and
            fw_fs.abi.ra8_fs_write(card_file, &chunk, @intCast(take)) == err.k_ra8_ok;
        offset += take;
    }
    if (!inputSame(identity, input_fd)) ok = false;
    if (std.c.close(input_fd) != 0) ok = false;
    if (fw_fs.abi.ra8_fs_close(card_file) != err.k_ra8_ok) ok = false;
    return ok;
}

fn verifyBook(mount: *fw_fs.Mount, name: [*:0]const u8, path: [*:0]const u8, identity: *const InputIdentity) bool {
    var input_fd: c_int = -1;
    var again: InputIdentity = undefined;
    if (!inputOpen(path, &input_fd, &again) or !identityEqual(identity, &again)) {
        if (input_fd >= 0) _ = std.c.close(input_fd);
        return false;
    }
    var card: ?*fw_fs.File = null;
    var card_size: u64 = 0;
    if (fw_fs.abi.ra8_fs_open(mount, name, fw_fs.mode_read, &card) != err.k_ra8_ok) {
        _ = std.c.close(input_fd);
        return false;
    }
    const card_file = card orelse {
        _ = std.c.close(input_fd);
        return false;
    };
    if (fw_fs.abi.ra8_fs_size(card_file, &card_size) != err.k_ra8_ok or card_size != identity.size) {
        _ = fw_fs.abi.ra8_fs_close(card_file);
        _ = std.c.close(input_fd);
        return false;
    }
    const ok = compareCardBytes(input_fd, card_file, identity);
    if (std.c.close(input_fd) != 0 or fw_fs.abi.ra8_fs_close(card_file) != err.k_ra8_ok) return false;
    return ok;
}

fn compareCardBytes(input_fd: c_int, card: *fw_fs.File, identity: *const InputIdentity) bool {
    var source: [host.k_stream_chunk_bytes]u8 = undefined;
    var copied: [host.k_stream_chunk_bytes]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: u32 = @intCast(@min(identity.size - offset, source.len));
        var got: u32 = 0;
        ok = host.preadExact(input_fd, offset, &source, take) and
            fw_fs.abi.ra8_fs_read(card, &copied, take, &got) == err.k_ra8_ok and
            got == take and
            std.mem.eql(u8, source[0..take], copied[0..take]);
        offset += take;
    }
    if (!inputSame(identity, input_fd)) ok = false;
    return ok;
}

fn basenameSlice(path: []const u8) []const u8 {
    return if (std.mem.lastIndexOfScalar(u8, path, '/')) |idx| path[idx + 1 ..] else path;
}

fn destName(path: []const u8, out: *[host.k_host_name_cap]u8) ?[*:0]const u8 {
    const base = basenameSlice(path);
    if (base.len == 0 or base.len >= out.len) return null;
    @memcpy(out[0..base.len], base);
    out[base.len] = 0;
    return @ptrCast(out);
}

fn duplicateName(book_paths: []const [:0]const u8, index: usize) bool {
    const name = basenameSlice(book_paths[index]);
    for (0..index) |prior| {
        if (std.mem.eql(u8, name, basenameSlice(book_paths[prior]))) return true;
    }
    return false;
}

pub fn buildImage(backend: *const fw_fs.Backend, book_paths: []const [:0]const u8, disk: *const host.Disk) bool {
    var mount: ?*fw_fs.Mount = null;
    const options = FormatOpts{ .type = fw_fs.fs_type_fat32, .label = "RABOOKS" };
    if (ra8_fs_format(backend, &options) != err.k_ra8_ok) {
        host.diag("mkbookimg: ra8_fs_format failed\n");
        return false;
    }
    if (fw_fs.abi.ra8_fs_mount(backend, &mount) != err.k_ra8_ok) {
        host.diag("mkbookimg: ra8_fs_mount failed\n");
        return false;
    }
    const mounted = mount orelse return false;
    const ok = packAllBooks(mounted, book_paths);
    if (fw_fs.abi.ra8_fs_unmount(mounted) != err.k_ra8_ok) return false;
    return ok and !disk.io_failed;
}

fn packAllBooks(mount: *fw_fs.Mount, book_paths: []const [:0]const u8) bool {
    for (book_paths, 0..) |book_path, idx| {
        var name_buf: [host.k_host_name_cap]u8 = undefined;
        const name_z = destName(book_path, &name_buf) orelse {
            host.diag("mkbookimg: unusable card name for ");
            host.diag(book_path);
            host.diag("\n");
            return false;
        };
        if (duplicateName(book_paths, idx)) {
            host.diag("mkbookimg: duplicate card name ");
            host.diag(std.mem.span(name_z));
            host.diag("\n");
            return false;
        }
        var identity: InputIdentity = undefined;
        if (!streamBook(mount, name_z, book_path, &identity) or
            !verifyBook(mount, name_z, book_path.ptr, &identity))
        {
            host.diag("mkbookimg: input changed or could not be copied exactly: ");
            host.diag(book_path);
            host.diag("\n");
            return false;
        }
        host.diag("mkbookimg: + ");
        host.diag(std.mem.span(name_z));
        host.diag("  (");
        host.diagU64(identity.size);
        host.diag(" bytes)  <- ");
        host.diag(book_path);
        host.diag("\n");
    }
    return true;
}
