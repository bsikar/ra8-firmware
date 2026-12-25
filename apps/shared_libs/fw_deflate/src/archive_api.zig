//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party C ABI implementation of the miniz ZIP archive reader/writer
//! API (`mz_zip_reader_*`, `mz_zip_writer_*`) backed by `fw_deflate` with
//! caller-provided allocator hooks (`m_pAlloc`/`m_pFree`, zero heap on
//! firmware) and host heap writer support for test fixtures (RA8FW-1605).

const std = @import("std");
const builtin = @import("builtin");
const mz_enum_t = if (builtin.target.cpu.arch.isArm() and builtin.os.tag == .freestanding) u8 else i32;
const fw_deflate = @import("fw_deflate");
const core = @import("deflate_api.zig");

comptime {
    _ = core;
}

const Crc32 = fw_deflate.crc32.Crc32;
const Inflater = fw_deflate.inflate.Inflater;
const Deflater = fw_deflate.deflate.Deflater;
const zf = fw_deflate.zip_format;
const ZipReader = fw_deflate.zip_reader.ZipReader;

const MZ_FALSE = core.MZ_FALSE;
const MZ_TRUE = core.MZ_TRUE;

const MZ_ZIP_MODE_INVALID: mz_enum_t = 0;
const MZ_ZIP_MODE_READING: mz_enum_t = 1;
const MZ_ZIP_MODE_WRITING: mz_enum_t = 2;
const MZ_ZIP_MODE_WRITING_HAS_BEEN_FINALIZED: mz_enum_t = 3;

const MZ_ZIP_TYPE_USER: mz_enum_t = 1;
const MZ_ZIP_TYPE_MEMORY: mz_enum_t = 2;
const MZ_ZIP_TYPE_HEAP: mz_enum_t = 3;

const MZ_ZIP_NO_ERROR: mz_enum_t = 0;
const MZ_ZIP_TOO_MANY_FILES: mz_enum_t = 2;
const MZ_ZIP_UNSUPPORTED_METHOD: mz_enum_t = 4;
const MZ_ZIP_UNSUPPORTED_ENCRYPTION: mz_enum_t = 5;
const MZ_ZIP_FAILED_FINDING_CENTRAL_DIR: mz_enum_t = 7;
const MZ_ZIP_NOT_AN_ARCHIVE: mz_enum_t = 8;
const MZ_ZIP_INVALID_HEADER_OR_CORRUPTED: mz_enum_t = 9;
const MZ_ZIP_DECOMPRESSION_FAILED: mz_enum_t = 11;
const MZ_ZIP_CRC_CHECK_FAILED: mz_enum_t = 14;
const MZ_ZIP_ALLOC_FAILED: mz_enum_t = 16;
const MZ_ZIP_INVALID_PARAMETER: mz_enum_t = 24;
const MZ_ZIP_BUF_TOO_SMALL: mz_enum_t = 26;
const MZ_ZIP_FILE_NOT_FOUND: mz_enum_t = 28;
const MZ_ZIP_WRITE_CALLBACK_FAILED: mz_enum_t = 31;

pub const mz_alloc_func = *const fn (?*anyopaque, usize, usize) callconv(.c) ?*anyopaque;
pub const mz_free_func = *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void;
pub const mz_realloc_func = *const fn (?*anyopaque, ?*anyopaque, usize, usize) callconv(.c) ?*anyopaque;
pub const mz_file_read_func = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;
pub const mz_file_write_func = *const fn (?*anyopaque, u64, ?*const anyopaque, usize) callconv(.c) usize;
pub const mz_file_needs_keepalive = *const fn (?*anyopaque) callconv(.c) i32;

pub const MzZipArchive = extern struct {
    m_archive_size: u64 = 0,
    m_central_directory_file_ofs: u64 = 0,
    m_total_files: u32 = 0,
    m_zip_mode: mz_enum_t = 0,
    m_zip_type: mz_enum_t = 0,
    m_last_error: mz_enum_t = 0,
    m_file_offset_alignment: u64 = 0,
    m_pAlloc: ?mz_alloc_func = null,
    m_pFree: ?mz_free_func = null,
    m_pRealloc: ?mz_realloc_func = null,
    m_pAlloc_opaque: ?*anyopaque = null,
    m_pRead: ?mz_file_read_func = null,
    m_pWrite: ?mz_file_write_func = null,
    m_pNeeds_keepalive: ?mz_file_needs_keepalive = null,
    m_pIO_opaque: ?*anyopaque = null,
    m_pState: ?*anyopaque = null,
};

pub const MzZipArchiveFileStat = extern struct {
    m_file_index: u32 = 0,
    m_central_dir_ofs: u64 = 0,
    m_version_made_by: u16 = 0,
    m_version_needed: u16 = 0,
    m_bit_flag: u16 = 0,
    m_method: u16 = 0,
    m_crc32: u32 = 0,
    m_comp_size: u64 = 0,
    m_uncomp_size: u64 = 0,
    m_internal_attr: u16 = 0,
    m_external_attr: u32 = 0,
    m_local_header_ofs: u64 = 0,
    m_comment_size: u32 = 0,
    m_is_directory: i32 = 0,
    m_is_encrypted: i32 = 0,
    m_is_supported: i32 = 0,
    m_filename: [512]u8 = @splat(0),
    m_comment: [512]u8 = @splat(0),
    m_time: c_long = 0,
};

fn zipAlloc(zip: *MzZipArchive, count: usize, size: usize) ?*anyopaque {
    if (zip.m_pAlloc) |f| return f(zip.m_pAlloc_opaque, count, size);
    const total = std.math.mul(usize, count, size) catch return null;
    return core.hostMalloc(total);
}

fn zipFree(zip: *MzZipArchive, ptr: ?*anyopaque) void {
    const p = ptr orelse return;
    if (zip.m_pFree) |f| {
        f(zip.m_pAlloc_opaque, p);
    } else {
        core.hostFree(p);
    }
}

fn alignedMut(comptime T: type, raw: ?*anyopaque) ?*T {
    const p = raw orelse return null;
    if (!std.mem.isAligned(@intFromPtr(p), @alignOf(T))) return null;
    return @ptrCast(@alignCast(p));
}

fn alignedConst(comptime T: type, raw: ?*const anyopaque) ?*const T {
    const p = raw orelse return null;
    if (!std.mem.isAligned(@intFromPtr(p), @alignOf(T))) return null;
    return @ptrCast(@alignCast(p));
}

const ReaderState = struct {
    reader: ZipReader,
    mem_bytes: ?[*]const u8 = null,
    mem_size: usize = 0,
    tail_buf: [1024]u8 = undefined,
    name_buf: [512]u8 = undefined,
    io_buf: [2048]u8 = undefined,
    chunk_buf: [1024]u8 = undefined,
};

fn memReadCallback(opaque_ctx: ?*anyopaque, offset: u64, dst_ptr: ?*anyopaque, n: usize) callconv(.c) usize {
    const st = alignedConst(ReaderState, opaque_ctx) orelse return 0;
    const mem = st.mem_bytes orelse return 0;
    const dst: [*]u8 = @ptrCast(dst_ptr orelse return 0);
    if (offset >= st.mem_size) return 0;
    const off: usize = @intCast(offset);
    const take = @min(st.mem_size - off, n);
    @memcpy(dst[0..take], mem[off .. off + take]);
    return take;
}

fn zipReadCallback(ctx: ?*anyopaque, offset: u64, dst: []u8) zf.IoError!usize {
    const zip = alignedMut(MzZipArchive, ctx) orelse return error.IoFailed;
    const rf = zip.m_pRead orelse return error.IoFailed;
    return rf(zip.m_pIO_opaque, offset, dst.ptr, dst.len);
}

const EntryLookup = struct {
    entry: zf.EntryInfo,
    cd_rec_rel_ofs: u64,
};

fn findEntryAndCdOfs(st: *ReaderState, target_index: u32) zf.ZipError!EntryLookup {
    if (target_index >= st.reader.total_entries) return error.EntryNotFound;
    var it = st.reader.iterate();
    while (true) {
        const cur_ofs = it.offset;
        const maybe = try it.next(&st.name_buf);
        const entry = maybe orelse break;
        if (entry.index == target_index) {
            return .{
                .entry = entry,
                .cd_rec_rel_ofs = cur_ofs - st.reader.cd_offset,
            };
        }
    }
    return error.EntryNotFound;
}

pub export fn fw_zip_reader_init(pZip: ?*MzZipArchive, size: u64, flags: u32) callconv(.c) i32 {
    _ = flags;
    const zip = pZip orelse return MZ_FALSE;
    if (zip.m_pRead == null or size < zf.eocd_min_size) {
        zip.m_last_error = MZ_ZIP_INVALID_PARAMETER;
        return MZ_FALSE;
    }

    const raw = zipAlloc(zip, 1, @sizeOf(ReaderState)) orelse {
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    const st = alignedMut(ReaderState, raw) orelse {
        zipFree(zip, raw);
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    st.mem_bytes = null;
    st.mem_size = 0;

    const media = fw_deflate.zip_reader.Media{
        .ctx = zip,
        .read_fn = zipReadCallback,
        .size = size,
    };
    st.reader = ZipReader.open(media, &st.tail_buf) catch {
        zipFree(zip, raw);
        zip.m_last_error = MZ_ZIP_FAILED_FINDING_CENTRAL_DIR;
        return MZ_FALSE;
    };

    zip.m_archive_size = size;
    zip.m_central_directory_file_ofs = st.reader.cd_offset;
    zip.m_total_files = st.reader.total_entries;
    if (zip.m_zip_type == 0) zip.m_zip_type = MZ_ZIP_TYPE_USER;
    zip.m_zip_mode = MZ_ZIP_MODE_READING;
    zip.m_last_error = MZ_ZIP_NO_ERROR;
    zip.m_pState = raw;
    return MZ_TRUE;
}

pub export fn fw_zip_reader_init_mem(pZip: ?*MzZipArchive, pMem: ?*const anyopaque, size: usize, flags: u32) callconv(.c) i32 {
    _ = flags;
    const zip = pZip orelse return MZ_FALSE;
    const mem = pMem orelse {
        zip.m_last_error = MZ_ZIP_INVALID_PARAMETER;
        return MZ_FALSE;
    };
    if (size < zf.eocd_min_size) {
        zip.m_last_error = MZ_ZIP_NOT_AN_ARCHIVE;
        return MZ_FALSE;
    }

    const raw = zipAlloc(zip, 1, @sizeOf(ReaderState)) orelse {
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    const st = alignedMut(ReaderState, raw) orelse {
        zipFree(zip, raw);
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    st.mem_bytes = @ptrCast(mem);
    st.mem_size = size;

    zip.m_pRead = memReadCallback;
    zip.m_pIO_opaque = raw;
    zip.m_zip_type = MZ_ZIP_TYPE_MEMORY;

    const media = fw_deflate.zip_reader.Media{
        .ctx = zip,
        .read_fn = zipReadCallback,
        .size = size,
    };
    st.reader = ZipReader.open(media, &st.tail_buf) catch {
        zipFree(zip, raw);
        zip.m_last_error = MZ_ZIP_FAILED_FINDING_CENTRAL_DIR;
        return MZ_FALSE;
    };

    zip.m_archive_size = size;
    zip.m_central_directory_file_ofs = st.reader.cd_offset;
    zip.m_total_files = st.reader.total_entries;
    zip.m_zip_mode = MZ_ZIP_MODE_READING;
    zip.m_last_error = MZ_ZIP_NO_ERROR;
    zip.m_pState = raw;
    return MZ_TRUE;
}

pub export fn fw_zip_reader_end(pZip: ?*MzZipArchive) callconv(.c) i32 {
    const zip = pZip orelse return MZ_FALSE;
    if (zip.m_pState) |raw| {
        zipFree(zip, raw);
        zip.m_pState = null;
    }
    zip.m_zip_mode = MZ_ZIP_MODE_INVALID;
    return MZ_TRUE;
}

pub export fn fw_zip_reader_get_num_files(pZip: ?*MzZipArchive) callconv(.c) u32 {
    const zip = pZip orelse return 0;
    if (zip.m_zip_mode != MZ_ZIP_MODE_READING) return 0;
    return zip.m_total_files;
}

pub export fn fw_zip_reader_is_file_a_directory(pZip: ?*MzZipArchive, file_index: u32) callconv(.c) i32 {
    const zip = pZip orelse return MZ_FALSE;
    if (zip.m_zip_mode != MZ_ZIP_MODE_READING) return MZ_FALSE;
    const st = alignedMut(ReaderState, zip.m_pState) orelse return MZ_FALSE;
    const entry = st.reader.entryAt(@intCast(file_index), &st.name_buf) catch return MZ_FALSE;
    return if (entry.isDirectory()) MZ_TRUE else MZ_FALSE;
}

pub export fn fw_zip_reader_get_filename(
    pZip: ?*MzZipArchive,
    file_index: u32,
    pFilename: ?[*]u8,
    filename_buf_size: u32,
) callconv(.c) u32 {
    const zip = pZip orelse return 0;
    if (zip.m_zip_mode != MZ_ZIP_MODE_READING) return 0;
    const st = alignedMut(ReaderState, zip.m_pState) orelse return 0;
    const entry = st.reader.entryAt(@intCast(file_index), &st.name_buf) catch return 0;
    const req: u32 = @intCast(entry.name.len + 1);
    const dst = pFilename orelse return req;
    if (filename_buf_size == 0) return req;
    const copy_len = @min(entry.name.len, filename_buf_size - 1);
    if (copy_len > 0) @memcpy(dst[0..copy_len], entry.name[0..copy_len]);
    dst[copy_len] = 0;
    return @intCast(copy_len + 1);
}

pub export fn fw_zip_reader_locate_file(
    pZip: ?*MzZipArchive,
    pName: ?[*:0]const u8,
    pComment: ?[*:0]const u8,
    flags: u32,
) callconv(.c) i32 {
    _ = pComment;
    _ = flags;
    const zip = pZip orelse return -1;
    const name_c = pName orelse return -1;
    if (zip.m_zip_mode != MZ_ZIP_MODE_READING) return -1;
    const st = alignedMut(ReaderState, zip.m_pState) orelse return -1;
    const target = std.mem.span(name_c);
    const found = st.reader.findEntry(target, &st.name_buf) catch return -1;
    if (found) |e| return @intCast(e.index);
    zip.m_last_error = MZ_ZIP_FILE_NOT_FOUND;
    return -1;
}

pub export fn fw_zip_reader_file_stat(
    pZip: ?*MzZipArchive,
    file_index: u32,
    pStat: ?*MzZipArchiveFileStat,
) callconv(.c) i32 {
    const zip = pZip orelse return MZ_FALSE;
    const stat = pStat orelse return MZ_FALSE;
    if (zip.m_zip_mode != MZ_ZIP_MODE_READING) return MZ_FALSE;
    const st = alignedMut(ReaderState, zip.m_pState) orelse return MZ_FALSE;

    const found = findEntryAndCdOfs(st, file_index) catch {
        zip.m_last_error = MZ_ZIP_INVALID_HEADER_OR_CORRUPTED;
        return MZ_FALSE;
    };
    const e = found.entry;
    if (e.corrupt_zip64) {
        zip.m_last_error = MZ_ZIP_INVALID_HEADER_OR_CORRUPTED;
        return MZ_FALSE;
    }
    stat.* = std.mem.zeroes(MzZipArchiveFileStat);
    stat.m_file_index = e.index;
    stat.m_central_dir_ofs = found.cd_rec_rel_ofs;
    stat.m_version_made_by = e.version_made_by;
    stat.m_version_needed = e.version_needed;
    stat.m_bit_flag = e.flags;
    stat.m_method = @backingInt(e.method);
    stat.m_crc32 = e.crc32;
    stat.m_comp_size = e.compressed_size;
    stat.m_uncomp_size = e.uncompressed_size;
    stat.m_external_attr = e.external_attrs;
    stat.m_local_header_ofs = e.local_header_offset;
    stat.m_is_directory = if (e.isDirectory()) MZ_TRUE else MZ_FALSE;
    stat.m_is_encrypted = if ((e.flags & zf.Flags.encrypted) != 0) MZ_TRUE else MZ_FALSE;
    stat.m_is_supported = if (stat.m_is_encrypted == 0 and (e.method == .store or e.method == .deflate)) MZ_TRUE else MZ_FALSE;
    const copy_len = @min(e.name.len, stat.m_filename.len - 1);
    if (copy_len > 0) @memcpy(stat.m_filename[0..copy_len], e.name[0..copy_len]);
    stat.m_filename[copy_len] = 0;
    return MZ_TRUE;
}

const ExtractMemCtx = struct {
    dst: [*]u8,
    cap: usize,
    pos: usize,
};

fn extractMemSink(raw_ctx: ?*anyopaque, chunk: []const u8) zf.IoError!void {
    const ctx = alignedMut(ExtractMemCtx, raw_ctx) orelse return error.IoFailed;
    if (ctx.pos + chunk.len > ctx.cap) return error.IoFailed;
    @memcpy(ctx.dst[ctx.pos .. ctx.pos + chunk.len], chunk);
    ctx.pos += chunk.len;
}

pub export fn fw_zip_reader_extract_to_mem(
    pZip: ?*MzZipArchive,
    file_index: u32,
    pBuf: ?*anyopaque,
    buf_size: usize,
    flags: u32,
) callconv(.c) i32 {
    _ = flags;
    const zip = pZip orelse return MZ_FALSE;
    if (zip.m_zip_mode != MZ_ZIP_MODE_READING) return MZ_FALSE;
    const st = alignedMut(ReaderState, zip.m_pState) orelse return MZ_FALSE;
    const entry = st.reader.entryAt(@intCast(file_index), &st.name_buf) catch {
        zip.m_last_error = MZ_ZIP_INVALID_HEADER_OR_CORRUPTED;
        return MZ_FALSE;
    };
    if ((entry.flags & zf.Flags.encrypted) != 0) {
        zip.m_last_error = MZ_ZIP_UNSUPPORTED_ENCRYPTION;
        return MZ_FALSE;
    }
    if (buf_size < entry.uncompressed_size) {
        zip.m_last_error = MZ_ZIP_BUF_TOO_SMALL;
        return MZ_FALSE;
    }
    const out_ptr: [*]u8 = if (pBuf) |p| @ptrCast(p) else if (entry.uncompressed_size == 0) &st.chunk_buf else return MZ_FALSE;

    if (entry.method == .store) {
        if (entry.compressed_size != entry.uncompressed_size) {
            zip.m_last_error = MZ_ZIP_INVALID_HEADER_OR_CORRUPTED;
            return MZ_FALSE;
        }
        const data_off = st.reader.locateDataOffset(&entry) catch {
            zip.m_last_error = MZ_ZIP_INVALID_HEADER_OR_CORRUPTED;
            return MZ_FALSE;
        };
        const out_slice = out_ptr[0..@intCast(entry.uncompressed_size)];
        st.reader.media.readExact(data_off, out_slice) catch {
            zip.m_last_error = MZ_ZIP_DECOMPRESSION_FAILED;
            return MZ_FALSE;
        };
        if (fw_deflate.crc32Checksum(out_slice) != entry.crc32) {
            zip.m_last_error = MZ_ZIP_CRC_CHECK_FAILED;
            return MZ_FALSE;
        }
        return MZ_TRUE;
    }

    if (entry.method != .deflate) {
        zip.m_last_error = MZ_ZIP_UNSUPPORTED_METHOD;
        return MZ_FALSE;
    }

    const raw_inf = zipAlloc(zip, 1, @sizeOf(Inflater)) orelse {
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    defer zipFree(zip, raw_inf);
    const inflater = alignedMut(Inflater, raw_inf) orelse {
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    inflater.initInPlace();

    var sink_ctx = ExtractMemCtx{ .dst = out_ptr, .cap = buf_size, .pos = 0 };
    _ = st.reader.extractStreaming(&entry, &st.io_buf, &st.chunk_buf, inflater, &sink_ctx, extractMemSink) catch |err| {
        zip.m_last_error = switch (err) {
            error.Crc32Mismatch => MZ_ZIP_CRC_CHECK_FAILED,
            error.UnsupportedMethod => MZ_ZIP_UNSUPPORTED_METHOD,
            error.EncryptedUnsupported => MZ_ZIP_UNSUPPORTED_ENCRYPTION,
            else => MZ_ZIP_DECOMPRESSION_FAILED,
        };
        return MZ_FALSE;
    };
    return MZ_TRUE;
}

const IterState = struct {
    zip: *MzZipArchive,
    reader_state: *ReaderState,
    method: zf.Method,
    expected_crc: u32,
    expected_size: u64,
    data_off: u64,
    remaining_in: u64,
    total_out: u64,
    crc: Crc32,
    inflater: Inflater,
    io_buf: [2048]u8,
    in_pos: usize,
    in_len: usize,
    done: bool,
    failed: bool,
};

pub export fn fw_zip_reader_extract_iter_new(pZip: ?*MzZipArchive, file_index: u32, flags: u32) callconv(.c) ?*IterState {
    _ = flags;
    const zip = pZip orelse return null;
    if (zip.m_zip_mode != MZ_ZIP_MODE_READING) return null;
    const rs = alignedMut(ReaderState, zip.m_pState) orelse return null;
    const idx16 = std.math.cast(u16, file_index) orelse return null;
    const entry = rs.reader.entryAt(idx16, &rs.name_buf) catch return null;
    if ((entry.flags & zf.Flags.encrypted) != 0) {
        zip.m_last_error = MZ_ZIP_UNSUPPORTED_ENCRYPTION;
        return null;
    }
    if (entry.method != .store and entry.method != .deflate) {
        zip.m_last_error = MZ_ZIP_UNSUPPORTED_METHOD;
        return null;
    }
    if (entry.method == .store and entry.compressed_size != entry.uncompressed_size) {
        zip.m_last_error = MZ_ZIP_INVALID_HEADER_OR_CORRUPTED;
        return null;
    }
    const data_off = rs.reader.locateDataOffset(&entry) catch {
        zip.m_last_error = MZ_ZIP_INVALID_HEADER_OR_CORRUPTED;
        return null;
    };

    const raw = zipAlloc(zip, 1, @sizeOf(IterState)) orelse {
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return null;
    };
    const it = alignedMut(IterState, raw) orelse {
        zipFree(zip, raw);
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return null;
    };
    it.zip = zip;
    it.reader_state = rs;
    it.method = entry.method;
    it.expected_crc = entry.crc32;
    it.expected_size = entry.uncompressed_size;
    it.data_off = data_off;
    it.remaining_in = entry.compressed_size;
    it.total_out = 0;
    it.crc = Crc32.init();
    it.inflater.initInPlace();
    it.in_pos = 0;
    it.in_len = 0;
    it.done = (entry.uncompressed_size == 0 and entry.method == .store);
    it.failed = false;
    return it;
}

pub export fn fw_zip_reader_extract_iter_read(pState: ?*IterState, pvBuf: ?*anyopaque, buf_size: usize) callconv(.c) usize {
    const it = pState orelse return 0;
    const raw_out = pvBuf orelse return 0;
    if (buf_size == 0 or it.done or it.failed) return 0;
    const out: [*]u8 = @ptrCast(raw_out);

    if (it.method == .store) {
        const take: usize = @intCast(@min(it.remaining_in, @as(u64, buf_size)));
        if (take == 0) {
            it.done = true;
            return 0;
        }
        it.reader_state.reader.media.readExact(it.data_off, out[0..take]) catch {
            it.failed = true;
            return 0;
        };
        it.crc.update(out[0..take]);
        it.data_off += take;
        it.remaining_in -= take;
        it.total_out += take;
        if (it.remaining_in == 0) {
            it.done = true;
        }
        return take;
    }

    var written_total: usize = 0;
    while (written_total < buf_size and !it.done) {
        if (it.in_pos == it.in_len and it.remaining_in > 0) {
            const take: usize = @intCast(@min(it.remaining_in, @as(u64, it.io_buf.len)));
            it.reader_state.reader.media.readExact(it.data_off, it.io_buf[0..take]) catch {
                it.failed = true;
                return 0;
            };
            it.data_off += take;
            it.remaining_in -= take;
            it.in_pos = 0;
            it.in_len = take;
        }

        const res = it.inflater.step(it.io_buf[it.in_pos..it.in_len], out[written_total..buf_size]) catch {
            it.failed = true;
            return 0;
        };
        it.in_pos += res.consumed;
        if (res.written > 0) {
            const next_total = it.total_out + res.written;
            if (next_total > it.expected_size) {
                it.failed = true;
                return 0;
            }
            it.crc.update(out[written_total .. written_total + res.written]);
            it.total_out = next_total;
            written_total += res.written;
        }

        switch (res.status) {
            .done => {
                it.done = true;
            },
            .need_output => break,
            .need_input => {
                if (it.in_pos == it.in_len and it.remaining_in == 0) {
                    it.failed = true;
                    if (written_total == 0) return 0;
                    break;
                }
            },
        }
    }
    return written_total;
}

pub export fn fw_zip_reader_extract_iter_free(pState: ?*IterState) callconv(.c) i32 {
    const it = pState orelse return MZ_FALSE;
    const zip = it.zip;
    var ok = !it.failed;
    if (ok and it.done) {
        if (it.total_out != it.expected_size) {
            zip.m_last_error = MZ_ZIP_DECOMPRESSION_FAILED;
            ok = false;
        } else if (it.crc.final() != it.expected_crc) {
            zip.m_last_error = MZ_ZIP_CRC_CHECK_FAILED;
            ok = false;
        }
    }
    zipFree(zip, it);
    return if (ok) MZ_TRUE else MZ_FALSE;
}

const WriterBuf = struct {
    ptr: ?[*]u8 = null,
    len: usize = 0,
    cap: usize = 0,

    fn ensure(self: *WriterBuf, extra: usize) bool {
        const need = std.math.add(usize, self.len, extra) catch return false;
        if (need <= self.cap) return true;
        var new_cap = if (self.cap == 0) @as(usize, 4096) else self.cap;
        while (new_cap < need) {
            new_cap = std.math.mul(usize, new_cap, 2) catch need;
            if (new_cap < need) new_cap = need;
        }
        const new_ptr = core.hostRealloc(self.ptr, new_cap) orelse return false;
        self.ptr = @ptrCast(new_ptr);
        self.cap = new_cap;
        return true;
    }

    fn append(self: *WriterBuf, data: []const u8) bool {
        if (data.len == 0) return true;
        if (!self.ensure(data.len)) return false;
        const ptr = self.ptr orelse return false;
        @memcpy(ptr[self.len .. self.len + data.len], data);
        self.len += data.len;
        return true;
    }

    fn free(self: *WriterBuf) void {
        if (self.ptr) |p| {
            core.hostFree(p);
            self.ptr = null;
        }
        self.len = 0;
        self.cap = 0;
    }
};

const WriterState = struct {
    data: WriterBuf = .{},
    cd: WriterBuf = .{},
    deflater: Deflater = undefined,
    entry_count: u16 = 0,
};

pub export fn fw_zip_writer_init_heap(
    pZip: ?*MzZipArchive,
    size_to_reserve_at_beginning: usize,
    initial_allocation_size: usize,
) callconv(.c) i32 {
    _ = size_to_reserve_at_beginning;
    const zip = pZip orelse return MZ_FALSE;
    const raw = core.hostMalloc(@sizeOf(WriterState)) orelse {
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    const st = alignedMut(WriterState, raw) orelse {
        core.hostFree(raw);
        zip.m_last_error = MZ_ZIP_ALLOC_FAILED;
        return MZ_FALSE;
    };
    st.* = .{};
    if (initial_allocation_size > 0) _ = st.data.ensure(initial_allocation_size);
    zip.m_zip_mode = MZ_ZIP_MODE_WRITING;
    zip.m_zip_type = MZ_ZIP_TYPE_HEAP;
    zip.m_last_error = MZ_ZIP_NO_ERROR;
    zip.m_total_files = 0;
    zip.m_pState = raw;
    return MZ_TRUE;
}

pub export fn fw_zip_writer_add_mem_ex_v2(
    pZip: ?*MzZipArchive,
    pArchive_name: ?[*:0]const u8,
    pBuf: ?*const anyopaque,
    buf_size: usize,
    pComment: ?*const anyopaque,
    comment_size: u16,
    level_and_flags: u32,
    uncomp_size: u64,
    uncomp_crc32: u32,
    pLast_modified: ?*anyopaque,
    user_extra_data_local: ?[*]const u8,
    user_extra_data_local_len: u32,
    user_extra_data_central: ?[*]const u8,
    user_extra_data_central_len: u32,
) callconv(.c) i32 {
    _ = uncomp_size;
    _ = uncomp_crc32;
    _ = pLast_modified;
    const zip = pZip orelse return MZ_FALSE;
    if (zip.m_zip_mode != MZ_ZIP_MODE_WRITING) return MZ_FALSE;
    const st = alignedMut(WriterState, zip.m_pState) orelse return MZ_FALSE;
    const name_c = pArchive_name orelse return MZ_FALSE;
    const name = std.mem.span(name_c);
    if (name.len > 0xFFFF) return MZ_FALSE;
    if (user_extra_data_local_len > 0xFFFF or user_extra_data_central_len > 0xFFFF) return MZ_FALSE;
    if (st.entry_count == 0xFFFF) {
        zip.m_last_error = MZ_ZIP_TOO_MANY_FILES;
        return MZ_FALSE;
    }

    const src: []const u8 = if (buf_size == 0) &.{} else @as([*]const u8, @ptrCast(pBuf orelse return MZ_FALSE))[0..buf_size];
    const comment: []const u8 = if (comment_size == 0) &.{} else @as([*]const u8, @ptrCast(pComment orelse return MZ_FALSE))[0..comment_size];
    const local_extra: []const u8 = if (user_extra_data_local_len == 0) &.{} else (user_extra_data_local orelse return MZ_FALSE)[0..user_extra_data_local_len];
    const central_extra: []const u8 = if (user_extra_data_central_len == 0) &.{} else (user_extra_data_central orelse return MZ_FALSE)[0..user_extra_data_central_len];

    const entry_crc = fw_deflate.crc32Checksum(src);
    const level: i32 = @intCast(level_and_flags & 0x0F);

    var comp_buf_ptr: ?[*]u8 = null;
    defer if (comp_buf_ptr) |p| core.hostFree(p);
    var method: zf.Method = .store;
    var payload: []const u8 = src;

    if (level != 0 and src.len > 0) {
        const max_comp = fw_deflate.maxCompressedSize(src.len);
        if (core.hostMalloc(max_comp)) |raw_cb| {
            const cb: [*]u8 = @ptrCast(raw_cb);
            comp_buf_ptr = cb;
            const opts = fw_deflate.deflate.Options{ .level = if (level <= 3) .fast else if (level >= 8) .best else .default };
            st.deflater.initInPlace(opts);
            if (st.deflater.compress(src, cb[0..max_comp], opts)) |clen| {
                if (clen < src.len) {
                    method = .deflate;
                    payload = cb[0..clen];
                }
            } else |_| {}
        }
    }

    const local_off: u32 = std.math.cast(u32, st.data.len) orelse {
        zip.m_last_error = MZ_ZIP_INVALID_PARAMETER;
        return MZ_FALSE;
    };
    const ver_needed: u16 = if (method == .deflate) zf.version_needed_deflate else zf.version_needed_store;
    const dos_date: u16 = 0x0021;

    var lfh: [zf.local_header_size]u8 = undefined;
    zf.writeU32Le(&lfh, 0, zf.sig_local_file_header);
    zf.writeU16Le(&lfh, 4, ver_needed);
    zf.writeU16Le(&lfh, 6, 0);
    zf.writeU16Le(&lfh, 8, @backingInt(method));
    zf.writeU16Le(&lfh, 10, 0);
    zf.writeU16Le(&lfh, 12, dos_date);
    zf.writeU32Le(&lfh, 14, entry_crc);
    const payload_u32 = std.math.cast(u32, payload.len) orelse {
        zip.m_last_error = MZ_ZIP_INVALID_PARAMETER;
        return MZ_FALSE;
    };
    const src_u32 = std.math.cast(u32, src.len) orelse {
        zip.m_last_error = MZ_ZIP_INVALID_PARAMETER;
        return MZ_FALSE;
    };
    zf.writeU32Le(&lfh, 18, payload_u32);
    zf.writeU32Le(&lfh, 22, src_u32);
    zf.writeU16Le(&lfh, 26, @intCast(name.len));
    zf.writeU16Le(&lfh, 28, @intCast(local_extra.len));

    if (!st.data.append(&lfh) or !st.data.append(name) or !st.data.append(local_extra) or !st.data.append(payload)) {
        zip.m_last_error = MZ_ZIP_WRITE_CALLBACK_FAILED;
        return MZ_FALSE;
    }

    var cdh: [zf.central_dir_header_size]u8 = undefined;
    zf.writeU32Le(&cdh, 0, zf.sig_central_dir_header);
    zf.writeU16Le(&cdh, 4, zf.version_made_by_default);
    zf.writeU16Le(&cdh, 6, ver_needed);
    zf.writeU16Le(&cdh, 8, 0);
    zf.writeU16Le(&cdh, 10, @backingInt(method));
    zf.writeU16Le(&cdh, 12, 0);
    zf.writeU16Le(&cdh, 14, dos_date);
    zf.writeU32Le(&cdh, 16, entry_crc);
    zf.writeU32Le(&cdh, 20, payload_u32);
    zf.writeU32Le(&cdh, 24, src_u32);
    zf.writeU16Le(&cdh, 28, @intCast(name.len));
    zf.writeU16Le(&cdh, 30, @intCast(central_extra.len));
    zf.writeU16Le(&cdh, 32, @intCast(comment.len));
    zf.writeU16Le(&cdh, 34, 0);
    zf.writeU16Le(&cdh, 36, 0);
    zf.writeU32Le(&cdh, 38, 0);
    zf.writeU32Le(&cdh, 42, local_off);

    if (!st.cd.append(&cdh) or !st.cd.append(name) or !st.cd.append(central_extra) or !st.cd.append(comment)) {
        zip.m_last_error = MZ_ZIP_WRITE_CALLBACK_FAILED;
        return MZ_FALSE;
    }

    st.entry_count += 1;
    zip.m_total_files = st.entry_count;
    return MZ_TRUE;
}

pub export fn fw_zip_writer_add_mem(
    pZip: ?*MzZipArchive,
    pArchive_name: ?[*:0]const u8,
    pBuf: ?*const anyopaque,
    buf_size: usize,
    level_and_flags: u32,
) callconv(.c) i32 {
    return fw_zip_writer_add_mem_ex_v2(
        pZip,
        pArchive_name,
        pBuf,
        buf_size,
        null,
        0,
        level_and_flags,
        0,
        0,
        null,
        null,
        0,
        null,
        0,
    );
}

pub export fn fw_zip_writer_finalize_heap_archive(
    pZip: ?*MzZipArchive,
    ppBuf: ?*?*anyopaque,
    pSize: ?*usize,
) callconv(.c) i32 {
    const zip = pZip orelse return MZ_FALSE;
    const out_buf = ppBuf orelse return MZ_FALSE;
    const out_sz = pSize orelse return MZ_FALSE;
    out_buf.* = null;
    out_sz.* = 0;
    if (zip.m_zip_mode != MZ_ZIP_MODE_WRITING) return MZ_FALSE;
    const st = alignedMut(WriterState, zip.m_pState) orelse return MZ_FALSE;

    const cd_offset: u32 = std.math.cast(u32, st.data.len) orelse return MZ_FALSE;
    const cd_size: u32 = std.math.cast(u32, st.cd.len) orelse return MZ_FALSE;
    if (cd_size > 0) {
        const cd_ptr = st.cd.ptr orelse return MZ_FALSE;
        if (!st.data.append(cd_ptr[0..st.cd.len])) return MZ_FALSE;
    }

    var eocd: [zf.eocd_min_size]u8 = undefined;
    zf.writeU32Le(&eocd, 0, zf.sig_eocd);
    zf.writeU16Le(&eocd, 4, 0);
    zf.writeU16Le(&eocd, 6, 0);
    zf.writeU16Le(&eocd, 8, st.entry_count);
    zf.writeU16Le(&eocd, 10, st.entry_count);
    zf.writeU32Le(&eocd, 12, cd_size);
    zf.writeU32Le(&eocd, 16, cd_offset);
    zf.writeU16Le(&eocd, 20, 0);
    if (!st.data.append(&eocd)) return MZ_FALSE;

    out_buf.* = st.data.ptr;
    out_sz.* = st.data.len;
    st.data.ptr = null;
    st.data.len = 0;
    st.data.cap = 0;
    zip.m_zip_mode = MZ_ZIP_MODE_WRITING_HAS_BEEN_FINALIZED;
    return MZ_TRUE;
}

pub export fn fw_zip_writer_end(pZip: ?*MzZipArchive) callconv(.c) i32 {
    const zip = pZip orelse return MZ_FALSE;
    if (zip.m_pState) |raw| {
        const st = alignedMut(WriterState, raw) orelse {
            zip.m_pState = null;
            zip.m_zip_mode = MZ_ZIP_MODE_INVALID;
            return MZ_FALSE;
        };
        st.data.free();
        st.cd.free();
        core.hostFree(raw);
        zip.m_pState = null;
    }
    zip.m_zip_mode = MZ_ZIP_MODE_INVALID;
    return MZ_TRUE;
}
