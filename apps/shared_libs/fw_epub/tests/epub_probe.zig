//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host EPUB-probe harness over a bounded raw-descriptor source (`epub_probe.c`).

const std = @import("std");
const c = @import("epub_test_compat");

const k_probe_exit_ok: u8 = 0;
const k_probe_exit_usage: u8 = 2;
const k_probe_min_argc: usize = 2;
const k_probe_arg_path: usize = 1;
const k_probe_first_chapter: u16 = 0;
const k_probe_bytes_per_kib: u64 = 1024;
const k_probe_chapter_buf_bytes: usize = 262144;

const EpubProbeSource = struct {
    file: std.Io.File,
    io: std.Io,
};

var s_chapter: [k_probe_chapter_buf_bytes]u8 = undefined;

fn probeRead(
    context: ?*anyopaque,
    offset: u64,
    destination: ?*anyopaque,
    length: u32,
    out_read: [*c]u32,
) callconv(.c) c.ra8_err_t {
    if (out_read == null) return c.k_ra8_err_null_ptr;
    out_read.* = 0;
    if (context == null or (destination == null and length != 0) or offset > @as(u64, std.math.maxInt(i64))) {
        return c.k_ra8_err_null_ptr;
    }
    const source: *const EpubProbeSource = @ptrCast(@alignCast(context.?));
    if (length == 0) return c.k_ra8_ok;
    const dst: [*]u8 = @ptrCast(destination.?);
    var used: usize = 0;
    while (used < length) {
        if (offset > (std.math.maxInt(u64) - used) or (offset + used) > @as(u64, std.math.maxInt(i64))) {
            break;
        }
        const got = source.file.readPositional(source.io, &.{dst[used..length]}, offset + used) catch {
            return c.k_ra8_err_hw_error;
        };
        if (got == 0) break;
        used += got;
    }
    out_read.* = @intCast(used);
    return c.k_ra8_ok;
}

fn probeBook(
    io: std.Io,
    path: [:0]const u8,
    file: std.Io.File,
    size: u64,
    writer: *std.Io.Writer,
) !c.ra8_err_t {
    var source: EpubProbeSource = .{ .file = file, .io = io };
    var media: c.epub_stream_media_t = .{
        .read = probeRead,
        .ctx = &source,
        .size = size,
    };
    var book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);
    const err = c.epub_open_streamed(&media, path.ptr, &book);

    try writer.print(
        "file={s}\nparse_error={d}\nsize_kib={d}\nchapter_count={d}\ntoc_kind={d}\ntoc_count={d}\ncover_path={s}\nopf_dir={s}\ntoc_path={s}\n",
        .{
            path,
            @as(i64, err),
            size / k_probe_bytes_per_kib,
            book.chapter_count,
            book.toc_kind,
            book.toc_count,
            std.mem.sliceTo(&book.cover_path, 0),
            std.mem.sliceTo(&book.opf_dir, 0),
            std.mem.sliceTo(&book.toc_path, 0),
        },
    );

    if (err == c.k_ra8_ok and book.chapter_count > 0) {
        var chapter_length: usize = 0;
        const chapter_error = c.epub_load_chapter(
            &book,
            k_probe_first_chapter,
            &s_chapter,
            s_chapter.len,
            &chapter_length,
        );
        try writer.print("chapter_error={d}\nchapter_bytes={d}\n", .{
            @as(i64, chapter_error),
            chapter_length,
        });
        _ = c.epub_close(&book);
    }
    return err;
}

fn writeStderr(io: std.Io, msg: []const u8) void {
    var buf: [128]u8 = undefined;
    var err_writer = std.Io.File.stderr().writer(io, &buf);
    err_writer.interface.writeAll(msg) catch return;
    err_writer.interface.flush() catch return;
}

pub fn main(init: std.process.Init) !u8 {
    const args = init.minimal.args.toSlice(init.arena.allocator()) catch return k_probe_exit_usage;
    if (args.len < k_probe_min_argc) {
        writeStderr(init.io, "usage: epub_probe <file.epub>\n");
        return k_probe_exit_usage;
    }
    const path = args[k_probe_arg_path];
    const file = std.Io.Dir.cwd().openFile(init.io, path, .{}) catch {
        writeStderr(init.io, "cannot open EPUB\n");
        return k_probe_exit_usage;
    };
    defer file.close(init.io);

    const st = file.stat(init.io) catch {
        writeStderr(init.io, "cannot open EPUB\n");
        return k_probe_exit_usage;
    };
    if (st.size == 0) {
        writeStderr(init.io, "cannot open EPUB\n");
        return k_probe_exit_usage;
    }

    var out_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &out_buf);
    _ = probeBook(init.io, path, file, st.size, &stdout.interface) catch return k_probe_exit_usage;
    stdout.interface.flush() catch return k_probe_exit_usage;
    return k_probe_exit_ok;
}
