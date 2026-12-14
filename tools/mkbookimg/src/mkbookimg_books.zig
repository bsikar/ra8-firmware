//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Stream every requested `.rabook` into the mounted FAT32 image and prove the copy.

const builtin = @import("builtin");
const std = @import("std");
const c = @import("c");
const host = @import("mkbookimg.zig");

const InputIdentity = struct {
    device: c.dev_t,
    inode: c.ino_t,
    size: u64,
    modified_sec: c.time_t,
    modified_nsec: c_long,
    changed_sec: c.time_t,
    changed_nsec: c_long,
};

fn inputIdentity(meta: *const c.struct_stat) InputIdentity {
    const mod_ts = if (comptime builtin.os.tag.isDarwin()) meta.st_mtimespec else meta.st_mtim;
    const chg_ts = if (comptime builtin.os.tag.isDarwin()) meta.st_ctimespec else meta.st_ctim;
    return .{
        .device = meta.st_dev,
        .inode = meta.st_ino,
        .size = @intCast(meta.st_size),
        .modified_sec = mod_ts.tv_sec,
        .modified_nsec = mod_ts.tv_nsec,
        .changed_sec = chg_ts.tv_sec,
        .changed_nsec = chg_ts.tv_nsec,
    };
}

fn identityEqual(a: *const InputIdentity, b: *const InputIdentity) bool {
    return a.device == b.device and a.inode == b.inode and a.size == b.size and
        a.modified_sec == b.modified_sec and a.modified_nsec == b.modified_nsec and
        a.changed_sec == b.changed_sec and a.changed_nsec == b.changed_nsec;
}

fn inputSame(expected: *const InputIdentity, actual: *const c.struct_stat) bool {
    if (actual.st_size < 0) return false;
    const observed = inputIdentity(actual);
    return identityEqual(expected, &observed);
}

fn inputOpen(path: [*:0]const u8, out_fd: *c_int, identity: *InputIdentity) bool {
    const fd = c.open(path, c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (fd < 0) return false;
    var meta: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(fd, &meta) != 0 or (meta.st_mode & c.S_IFMT) != c.S_IFREG or
        meta.st_size <= 0 or @as(u64, @intCast(meta.st_size)) > std.math.maxInt(u32))
    {
        _ = c.close(fd);
        return false;
    }
    identity.* = inputIdentity(&meta);
    out_fd.* = fd;
    return true;
}

fn noteContainer(fd: c_int, path: [*:0]const u8) void {
    var head: [c.k_ra8_imgdec_sniff_bytes]u8 = undefined;
    if (!host.preadExact(fd, 0, &head, head.len)) return;
    var named: c.ra8_imgdec_name_t = std.mem.zeroes(c.ra8_imgdec_name_t);
    if (c.ra8_imgdec_identify(&head, head.len, &named) != c.k_ra8_ok) return;
    host.diag("mkbookimg: note: ");
    host.diag(std.mem.span(path));
    host.diag(" holds a ");
    host.diag(std.mem.span(@as([*:0]const u8, @ptrCast(&named.ext))));
    host.diag(" container (");
    host.diag(std.mem.span(@as([*:0]const u8, @ptrCast(&named.mime))));
    host.diag("), not a compiled book\n");
}

fn streamBook(mount: *c.ra8_fs_mount_t, name: [*:0]const u8, path: [*:0]const u8, identity: *InputIdentity) bool {
    var input_fd: c_int = -1;
    if (!inputOpen(path, &input_fd, identity)) return false;
    noteContainer(input_fd, path);
    var card: ?*c.ra8_fs_file_t = null;
    if (c.ra8_fs_open(mount, name, c.k_ra8_fs_mode_write, &card) != c.k_ra8_ok) {
        _ = c.close(input_fd);
        return false;
    }
    var chunk: [c.k_stream_chunk_bytes]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: usize = @intCast(@min(identity.size - offset, chunk.len));
        ok = host.preadExact(input_fd, offset, &chunk, take) and
            c.ra8_fs_write(card.?, &chunk, @intCast(take)) == c.k_ra8_ok;
        offset += take;
    }
    var after: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(input_fd, &after) != 0 or !inputSame(identity, &after)) ok = false;
    if (c.close(input_fd) != 0) ok = false;
    if (c.ra8_fs_close(card.?) != c.k_ra8_ok) ok = false;
    return ok;
}

fn verifyBook(mount: *c.ra8_fs_mount_t, name: [*:0]const u8, path: [*:0]const u8, identity: *const InputIdentity) bool {
    var input_fd: c_int = -1;
    var again: InputIdentity = undefined;
    if (!inputOpen(path, &input_fd, &again)) {
        if (input_fd >= 0) _ = c.close(input_fd);
        return false;
    }
    if (!identityEqual(identity, &again)) {
        _ = c.close(input_fd);
        return false;
    }
    var card: ?*c.ra8_fs_file_t = null;
    var card_size: u64 = 0;
    if (c.ra8_fs_open(mount, name, c.k_ra8_fs_mode_read, &card) != c.k_ra8_ok or
        c.ra8_fs_size(card.?, &card_size) != c.k_ra8_ok or card_size != identity.size)
    {
        if (card != null) _ = c.ra8_fs_close(card.?);
        _ = c.close(input_fd);
        return false;
    }

    var source: [c.k_stream_chunk_bytes]u8 = undefined;
    var copied: [c.k_stream_chunk_bytes]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: u32 = @intCast(@min(identity.size - offset, source.len));
        var got: u32 = 0;
        ok = host.preadExact(input_fd, offset, &source, take) and
            c.ra8_fs_read(card.?, &copied, take, &got) == c.k_ra8_ok and
            got == take and
            std.mem.eql(u8, source[0..take], copied[0..take]);
        offset += take;
    }
    var after: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(input_fd, &after) != 0 or !inputSame(identity, &after)) ok = false;
    if (c.close(input_fd) != 0 or c.ra8_fs_close(card.?) != c.k_ra8_ok) ok = false;
    return ok;
}

fn duplicateName(book_paths: []const [:0]const u8, index: usize) bool {
    const name = std.mem.span(c.mkbookimg_basename(book_paths[index].ptr));
    for (0..index) |prior| {
        const prior_name = std.mem.span(c.mkbookimg_basename(book_paths[prior].ptr));
        if (std.mem.eql(u8, name, prior_name)) return true;
    }
    return false;
}

pub fn buildImage(backend: *const c.ra8_fs_backend_t, book_paths: []const [:0]const u8, disk: *const host.Disk) bool {
    var mount: ?*c.ra8_fs_mount_t = null;
    const options = c.ra8_fs_format_opts_t{
        .type = c.k_ra8_fs_type_fat32,
        .label = "RABOOKS",
    };
    if (c.ra8_fs_format(backend, &options) != c.k_ra8_ok) {
        host.diag("mkbookimg: ra8_fs_format failed\n");
        return false;
    }
    if (c.ra8_fs_mount(backend, &mount) != c.k_ra8_ok) {
        host.diag("mkbookimg: ra8_fs_mount failed\n");
        return false;
    }

    var ok = true;
    for (book_paths, 0..) |book_path, idx| {
        var name_buf: [c.k_mkbookimg_name_cap]u8 = undefined;
        if (!c.mkbookimg_dest_name(book_path.ptr, &name_buf, name_buf.len)) {
            host.diag("mkbookimg: unusable card name for ");
            host.diag(book_path);
            host.diag("\n");
            ok = false;
            break;
        }
        const name_z: [*:0]const u8 = @ptrCast(&name_buf);
        if (duplicateName(book_paths, idx)) {
            host.diag("mkbookimg: duplicate card name ");
            host.diag(std.mem.span(name_z));
            host.diag("\n");
            ok = false;
            break;
        }
        var identity: InputIdentity = undefined;
        if (!streamBook(mount.?, name_z, book_path.ptr, &identity) or
            !verifyBook(mount.?, name_z, book_path.ptr, &identity))
        {
            host.diag("mkbookimg: input changed or could not be copied exactly: ");
            host.diag(book_path);
            host.diag("\n");
            ok = false;
            break;
        }
        host.diag("mkbookimg: + ");
        host.diag(std.mem.span(name_z));
        host.diag("  (");
        host.diagU64(identity.size);
        host.diag(" bytes)  <- ");
        host.diag(book_path);
        host.diag("\n");
    }

    if (c.ra8_fs_unmount(mount.?) != c.k_ra8_ok) ok = false;
    if (disk.io_failed) ok = false;
    return ok;
}
