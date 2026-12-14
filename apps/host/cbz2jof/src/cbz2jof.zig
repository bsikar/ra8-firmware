//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive policy and conversion driver for `cbz2jof`: argument grammar,
//! worker resolution, entry selection and ordering, resource limits, and atomic
//! page publication. Pixel conversion is delegated to `jof-worker`.

const builtin = @import("builtin");
const std = @import("std");

pub const max_cbz_bytes: u64 = 256 << 20;
pub const max_entries: usize = 65536;
pub const max_name_bytes: usize = 1024;
pub const max_selected: usize = 65536;
pub const max_image_bytes: u64 = 256 << 20;

pub const ExitCode = enum(u8) {
    ok = 0,
    failure = 1,
    usage = 2,
};

pub const worker_binary = if (builtin.os.tag == .windows) "jof-worker.exe" else "jof-worker";
pub const worker_env = "CBZ2JOF_WORKER";

pub const usage_line = "usage: cbz2jof [--worker PATH] input.cbz output-directory\n";

pub const CommandRunner = struct {
    ctx: ?*anyopaque = null,
    run_fn: *const fn (
        ctx: ?*anyopaque,
        allocator: std.mem.Allocator,
        io: std.Io,
        worker: []const u8,
        input: []const u8,
        output: []const u8,
        err_detail: *std.ArrayList(u8),
    ) anyerror!void,

    pub fn call(
        self: CommandRunner,
        allocator: std.mem.Allocator,
        io: std.Io,
        worker: []const u8,
        input: []const u8,
        output: []const u8,
        err_detail: *std.ArrayList(u8),
    ) anyerror!void {
        return self.run_fn(self.ctx, allocator, io, worker, input, output, err_detail);
    }
};

pub const ArchiveEntry = struct {
    name: []const u8,
    index: usize,
    size: u64,
    is_dir: bool,
    zip_entry: ?std.zip.Iterator.Entry = null,
};

pub const ParsedArgs = struct {
    worker: ?[]const u8 = null,
    positional: [2][]const u8 = undefined,
};

pub const ParseError = error{
    Help,
    DuplicateWorkerFlag,
    MissingWorkerValue,
    UnknownFlag,
    WrongPositionalCount,
};

pub const ResolveError = error{
    WorkerMissingSeparator,
    SiblingNotExecutable,
    OutOfMemory,
};

pub fn productionCommandRunner() CommandRunner {
    return .{ .ctx = null, .run_fn = productionRunFn };
}

fn productionRunFn(
    _: ?*anyopaque,
    allocator: std.mem.Allocator,
    io: std.Io,
    worker: []const u8,
    input: []const u8,
    output: []const u8,
    err_detail: *std.ArrayList(u8),
) anyerror!void {
    const res = std.process.run(allocator, io, .{
        .argv = &.{ worker, input, output },
        .stdout_limit = .limited(64 * 1024),
        .stderr_limit = .limited(64 * 1024),
    }) catch |err| {
        try err_detail.print(allocator, "cbz2jof: worker failed on {s}: {s}", .{ input, @errorName(err) });
        return error.WorkerFailed;
    };
    defer allocator.free(res.stdout);
    defer allocator.free(res.stderr);

    const exited_ok = switch (res.term) {
        .exited => |code| code == 0,
        else => false,
    };
    if (!exited_ok) {
        const clipped = std.mem.trim(u8, res.stderr, " \t\r\n");
        if (clipped.len > 0) {
            try err_detail.print(allocator, "cbz2jof: worker failed on {s}: {s}", .{ input, clipped });
        } else {
            try err_detail.print(allocator, "cbz2jof: worker failed on {s}", .{input});
        }
        return error.WorkerFailed;
    }
}

pub fn hasSeparator(path: []const u8) bool {
    for (path) |ch| {
        if (ch == '/') return true;
        if (builtin.os.tag == .windows and ch == '\\') return true;
    }
    return false;
}

/// Match Go's `filepath.Ext` semantics (including dotfiles like `.png`).
fn pathExtension(name: []const u8) []const u8 {
    var i: usize = name.len;
    while (i > 0) {
        i -= 1;
        const ch = name[i];
        if (ch == '/' or ch == '\\') break;
        if (ch == '.') return name[i..];
    }
    return "";
}

pub fn isImageExtension(name: []const u8) bool {
    const ext = pathExtension(name);
    return std.ascii.eqlIgnoreCase(ext, ".jpg") or
        std.ascii.eqlIgnoreCase(ext, ".jpeg") or
        std.ascii.eqlIgnoreCase(ext, ".png") or
        std.ascii.eqlIgnoreCase(ext, ".webp");
}

fn entryLessThan(_: void, a: ArchiveEntry, b: ArchiveEntry) bool {
    return switch (std.mem.order(u8, a.name, b.name)) {
        .lt => true,
        .gt => false,
        .eq => a.index < b.index,
    };
}

pub fn selectEntries(allocator: std.mem.Allocator, all: []const ArchiveEntry) ![]ArchiveEntry {
    var selected: std.ArrayList(ArchiveEntry) = .empty;
    errdefer selected.deinit(allocator);

    for (all) |entry| {
        if (entry.is_dir) continue;
        if (!isImageExtension(entry.name)) continue;
        try selected.append(allocator, entry);
    }
    std.mem.sort(ArchiveEntry, selected.items, {}, entryLessThan);
    return selected.toOwnedSlice(allocator);
}

pub fn parseArgs(args: []const []const u8) ParseError!ParsedArgs {
    var worker: ?[]const u8 = null;
    var pos: [2][]const u8 = undefined;
    var pos_count: usize = 0;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--")) {
            i += 1;
            while (i < args.len) : (i += 1) {
                if (pos_count >= 2) return error.WrongPositionalCount;
                pos[pos_count] = args[i];
                pos_count += 1;
            }
            break;
        } else if (std.mem.eql(u8, arg, "--worker")) {
            if (worker != null) return error.DuplicateWorkerFlag;
            if (i + 1 >= args.len) return error.MissingWorkerValue;
            i += 1;
            worker = args[i];
        } else if (std.mem.startsWith(u8, arg, "--worker=")) {
            if (worker != null) return error.DuplicateWorkerFlag;
            const val = arg["--worker=".len..];
            if (val.len == 0) return error.MissingWorkerValue;
            worker = val;
        } else if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            return error.Help;
        } else if (arg.len > 1 and arg[0] == '-') {
            return error.UnknownFlag;
        } else {
            if (pos_count >= 2) return error.WrongPositionalCount;
            pos[pos_count] = arg;
            pos_count += 1;
        }
    }
    if (pos_count != 2) return error.WrongPositionalCount;
    return .{ .worker = worker, .positional = pos };
}

pub fn resolveWorker(
    allocator: std.mem.Allocator,
    io: std.Io,
    worker_flag: ?[]const u8,
    env_worker: ?[]const u8,
    self_exe: []const u8,
) ResolveError![]u8 {
    if (worker_flag) |flag| {
        if (!hasSeparator(flag)) return error.WorkerMissingSeparator;
        return allocator.dupe(u8, flag);
    }
    if (env_worker) |env_val| {
        if (env_val.len > 0) {
            if (!hasSeparator(env_val)) return error.WorkerMissingSeparator;
            return allocator.dupe(u8, env_val);
        }
    }
    const self_dir = std.fs.path.dirname(self_exe) orelse ".";
    const sibling = try std.fs.path.join(allocator, &.{ self_dir, worker_binary });
    errdefer allocator.free(sibling);

    const st = std.Io.Dir.cwd().statFile(io, sibling, .{}) catch {
        return error.SiblingNotExecutable;
    };
    if (st.kind == .directory) return error.SiblingNotExecutable;
    if (builtin.os.tag != .windows and (st.permissions.toMode() & 0o111) == 0) {
        return error.SiblingNotExecutable;
    }
    return sibling;
}

const BoundedFileWriter = struct {
    io: std.Io,
    file: std.Io.File,
    written: u64 = 0,
    limit: u64,
    exceeded: bool = false,
    write_err: ?anyerror = null,
    interface: std.Io.Writer,

    fn init(io: std.Io, file: std.Io.File, limit: u64, buf: []u8) BoundedFileWriter {
        return .{
            .io = io,
            .file = file,
            .limit = limit,
            .interface = .{
                .vtable = &.{ .drain = drain },
                .buffer = buf,
            },
        };
    }

    fn writeChunk(self: *BoundedFileWriter, chunk: []const u8) std.Io.Writer.Error!usize {
        if (chunk.len == 0) return 0;
        const remaining = self.limit -| self.written;
        if (remaining == 0) {
            self.exceeded = true;
            return error.WriteFailed;
        }
        const to_write: usize = @intCast(@min(@as(u64, chunk.len), remaining));
        self.file.writeStreamingAll(self.io, chunk[0..to_write]) catch |err| {
            self.write_err = err;
            return error.WriteFailed;
        };
        self.written += to_write;
        if (to_write < chunk.len) {
            self.exceeded = true;
            return error.WriteFailed;
        }
        return to_write;
    }

    fn drain(w: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
        const self: *BoundedFileWriter = @fieldParentPtr("interface", w);
        if (w.end > 0) {
            _ = try self.writeChunk(w.buffer[0..w.end]);
            w.end = 0;
        }
        var total: usize = 0;
        if (data.len > 1) {
            for (data[0 .. data.len - 1]) |slice| {
                total += try self.writeChunk(slice);
            }
        }
        const last = data[data.len - 1];
        for (0..splat) |_| {
            total += try self.writeChunk(last);
        }
        return total;
    }
};

fn createUniqueTempFile(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    dir_path: []const u8,
    prefix: []const u8,
    suffix: []const u8,
) !struct { name: []u8, full_path: []u8, file: std.Io.File } {
    var attempts: usize = 0;
    while (attempts < 64) : (attempts += 1) {
        var rand_bytes: [8]u8 = undefined;
        io.random(&rand_bytes);
        const hex = std.fmt.bytesToHex(rand_bytes, .lower);
        const name = try std.fmt.allocPrint(allocator, "{s}{s}{s}", .{ prefix, &hex, suffix });
        errdefer allocator.free(name);
        const file = dir.createFile(io, name, .{ .exclusive = true }) catch |err| switch (err) {
            error.PathAlreadyExists => {
                allocator.free(name);
                continue;
            },
            else => return err,
        };
        errdefer {
            file.close(io);
            dir.deleteFile(io, name) catch {};
        }
        const full_path = try std.fs.path.join(allocator, &.{ dir_path, name });
        return .{ .name = name, .full_path = full_path, .file = file };
    }
    return error.TempFileCollision;
}

fn convertEntry(
    allocator: std.mem.Allocator,
    io: std.Io,
    file_reader: *std.Io.File.Reader,
    entry: ArchiveEntry,
    tmp_dir: std.Io.Dir,
    tmp_dir_path: []const u8,
    out_dir: std.Io.Dir,
    out_dir_path: []const u8,
    page_num: usize,
    worker: []const u8,
    runner: CommandRunner,
    err_detail: *std.ArrayList(u8),
) !void {
    const ze = entry.zip_entry orelse return error.MissingZipEntry;
    if (ze.uncompressed_size > max_image_bytes) {
        return error.ImageTooLarge;
    }

    const input_tmp = try createUniqueTempFile(allocator, io, tmp_dir, tmp_dir_path, "cbz2jof-in-", ".img");
    defer {
        allocator.free(input_tmp.name);
        allocator.free(input_tmp.full_path);
    }

    var input_deleted = false;
    defer if (!input_deleted) tmp_dir.deleteFile(io, input_tmp.name) catch {};

    {
        var write_buf: [8192]u8 = undefined;
        var bw = BoundedFileWriter.init(io, input_tmp.file, max_image_bytes, &write_buf);
        const extract_res = ze.extractTo(file_reader, &bw.interface);
        const flush_res = bw.interface.flush();
        input_tmp.file.close(io);

        extract_res catch |err| {
            if (bw.exceeded) return error.ImageTooLarge;
            if (bw.write_err) |werr| return werr;
            return err;
        };
        flush_res catch |err| {
            if (bw.exceeded) return error.ImageTooLarge;
            if (bw.write_err) |werr| return werr;
            return err;
        };
    }

    const staged_tmp = try createUniqueTempFile(allocator, io, out_dir, out_dir_path, ".page-", ".jof.tmp");
    defer {
        allocator.free(staged_tmp.name);
        allocator.free(staged_tmp.full_path);
    }
    staged_tmp.file.close(io);

    var staged_published = false;
    defer if (!staged_published) out_dir.deleteFile(io, staged_tmp.name) catch {};

    runner.call(allocator, io, worker, input_tmp.full_path, staged_tmp.full_path, err_detail) catch |err| {
        tmp_dir.deleteFile(io, input_tmp.name) catch {};
        input_deleted = true;
        return err;
    };
    tmp_dir.deleteFile(io, input_tmp.name) catch {};
    input_deleted = true;

    const final_name = try std.fmt.allocPrint(allocator, "page-{d:0>4}.jof", .{page_num});
    defer allocator.free(final_name);

    try out_dir.rename(staged_tmp.name, out_dir, final_name, io);
    staged_published = true;
}

pub fn convertArchive(
    allocator: std.mem.Allocator,
    io: std.Io,
    cbz_path: []const u8,
    out_dir_path: []const u8,
    worker: []const u8,
    runner: CommandRunner,
    tmp_dir_override: ?[]const u8,
    err_detail: ?*std.ArrayList(u8),
) !void {
    var local_err: std.ArrayList(u8) = .empty;
    defer local_err.deinit(allocator);
    const detail = err_detail orelse &local_err;

    const cwd = std.Io.Dir.cwd();
    const cbz_file = try cwd.openFile(io, cbz_path, .{});
    defer cbz_file.close(io);

    const st = try cbz_file.stat(io);
    if (st.kind == .directory or st.size > max_cbz_bytes) {
        return error.InputTooLarge;
    }

    var read_buf: [8192]u8 = undefined;
    var file_reader = cbz_file.reader(io, &read_buf);
    var zip_iter = try std.zip.Iterator.init(&file_reader);

    if (zip_iter.cd_record_count > max_entries) {
        return error.TooManyEntries;
    }

    var names_arena = std.heap.ArenaAllocator.init(allocator);
    defer names_arena.deinit();
    const names_alloc = names_arena.allocator();

    var all: std.ArrayList(ArchiveEntry) = .empty;
    defer all.deinit(allocator);

    var idx: usize = 0;
    while (try zip_iter.next()) |ze| : (idx += 1) {
        if (idx >= max_entries) return error.TooManyEntries;
        if (ze.filename_len > max_name_bytes) return error.NameTooLong;
        const name = try names_alloc.alloc(u8, ze.filename_len);
        if (ze.filename_len > 0) {
            try file_reader.seekTo(ze.header_zip_offset + @sizeOf(std.zip.CentralDirectoryFileHeader));
            try file_reader.interface.readSliceAll(name);
        }
        const is_dir = std.mem.endsWith(u8, name, "/");
        try all.append(allocator, .{
            .name = name,
            .index = idx,
            .size = ze.uncompressed_size,
            .is_dir = is_dir,
            .zip_entry = ze,
        });
    }

    const selected = try selectEntries(allocator, all.items);
    defer allocator.free(selected);

    if (selected.len > max_selected) {
        return error.TooManySelected;
    }

    try cwd.createDirPath(io, out_dir_path);
    var out_dir = try cwd.openDir(io, out_dir_path, .{});
    defer out_dir.close(io);

    const tmp_dir_path = tmp_dir_override orelse "/tmp";
    var tmp_dir = try cwd.openDir(io, tmp_dir_path, .{});
    defer tmp_dir.close(io);

    for (selected, 0..) |entry, n| {
        try convertEntry(
            allocator,
            io,
            &file_reader,
            entry,
            tmp_dir,
            tmp_dir_path,
            out_dir,
            out_dir_path,
            n + 1,
            worker,
            runner,
            detail,
        );
    }
}

pub fn run(
    allocator: std.mem.Allocator,
    io: std.Io,
    args: []const []const u8,
    env_worker: ?[]const u8,
    self_exe: []const u8,
    runner: CommandRunner,
    tmp_dir_override: ?[]const u8,
    stderr: *std.Io.Writer,
) u8 {
    const parsed = parseArgs(args) catch |err| switch (err) {
        error.Help => {
            stderr.writeAll(usage_line) catch {};
            return @backingInt(ExitCode.ok);
        },
        else => {
            stderr.print("cbz2jof: {s}\n", .{@errorName(err)}) catch {};
            stderr.writeAll(usage_line) catch {};
            return @backingInt(ExitCode.usage);
        },
    };

    const worker = resolveWorker(allocator, io, parsed.worker, env_worker, self_exe) catch |err| {
        stderr.print("cbz2jof: {s}\n", .{@errorName(err)}) catch {};
        stderr.writeAll(usage_line) catch {};
        return @backingInt(ExitCode.usage);
    };
    defer allocator.free(worker);

    var err_detail: std.ArrayList(u8) = .empty;
    defer err_detail.deinit(allocator);

    convertArchive(
        allocator,
        io,
        parsed.positional[0],
        parsed.positional[1],
        worker,
        runner,
        tmp_dir_override,
        &err_detail,
    ) catch |err| {
        if (err_detail.items.len > 0) {
            stderr.print("{s}\n", .{err_detail.items}) catch {};
        } else {
            stderr.print("cbz2jof: {s}\n", .{@errorName(err)}) catch {};
        }
        return @backingInt(ExitCode.failure);
    };
    return @backingInt(ExitCode.ok);
}
