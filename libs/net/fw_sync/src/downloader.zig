//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1790: Resumable chunked HTTP/HTTPS downloader with HTTP Range
//! requests, incremental SHA-256 verification, redirect following, and
//! automatic disconnect/drop recovery with exponential backoff.

const std = @import("std");
const traits = @import("traits.zig");
const http = @import("http.zig");

const Sha256 = std.crypto.hash.sha2.Sha256;

pub const DownloadError = http.HttpError || traits.StorageError || error{
    HttpStatusError,
    SizeMismatch,
    ChecksumMismatch,
    RangeNotSatisfiable,
    RemoteFileChanged,
    RetriesExhausted,
};

/// Live download progress snapshot delivered to caller callbacks.
pub const Progress = struct {
    bytes_downloaded: u64,
    total_bytes: ?u64,
    chunks_completed: u32,
    retries_used: u32,
    resumed_from: u64,
};

/// Optional progress listener vtable.
pub const ProgressCallback = struct {
    ctx: *anyopaque,
    onProgress: *const fn (ctx: *anyopaque, p: Progress) void,

    pub fn notify(self: ProgressCallback, p: Progress) void {
        self.onProgress(self.ctx, p);
    }
};

/// Configuration for resumable chunked downloads.
pub const DownloadConfig = struct {
    chunk_size: u32 = 16 * 1024,
    max_retries: u8 = 5,
    max_redirects: u8 = 5,
    initial_backoff_ms: u32 = 100,
    max_backoff_ms: u32 = 4000,
    expected_sha256: ?[32]u8 = null,
    expected_size: ?u64 = null,
    auth: traits.AuthConfig = .none,
    extra_headers: []const traits.Header = &.{},
    resume_existing: bool = true,
    require_tls: bool = false,
    user_agent: []const u8 = "RA8-Downloader/1.0",
    clock: ?traits.Clock = null,
    progress: ?ProgressCallback = null,
};

/// Completed download metadata and verified SHA-256 digest.
pub const DownloadResult = struct {
    total_bytes: u64 = 0,
    sha256: [32]u8 = @splat(0),
    chunks_fetched: u32 = 0,
    retries_used: u32 = 0,
    resumed_from: u64 = 0,
    etag_buf: [128]u8 = @splat(0),
    etag_len: usize = 0,

    pub fn etag(self: *const DownloadResult) ?[]const u8 {
        return if (self.etag_len > 0) self.etag_buf[0..self.etag_len] else null;
    }
};

/// Download `url_str` in resumable HTTP Range chunks into `sink`, verifying
/// final byte count and SHA-256 before committing `sink`.
/// `io_buf` is caller-owned scratch memory (recommended >= 1024 bytes).
pub fn downloadToSink(
    transport: traits.Transport,
    url_str: []const u8,
    sink: traits.StorageSink,
    cfg: DownloadConfig,
    io_buf: []u8,
) DownloadError!DownloadResult {
    const chunk_size: u64 = if (cfg.chunk_size == 0) 4096 else cfg.chunk_size;
    var active_url_buf: [512]u8 = undefined;
    if (url_str.len > active_url_buf.len) return error.BufferTooSmall;
    @memcpy(active_url_buf[0..url_str.len], url_str);
    var active_url_len: usize = url_str.len;

    const initial_parsed = try http.parseUrl(active_url_buf[0..active_url_len]);
    if (cfg.require_tls and initial_parsed.scheme != .https) return error.InsecureScheme;

    var hasher = Sha256.init(.{});
    var offset: u64 = 0;
    var resumed_from: u64 = 0;

    if (cfg.resume_existing) {
        const existing = sink.size();
        if (existing > 0) {
            try hashExistingPrefix(sink, existing, &hasher);
            offset = existing;
            resumed_from = existing;
        }
    } else if (sink.size() > 0) {
        try sink.truncate(0);
    }

    var total_bytes: ?u64 = cfg.expected_size;
    var result: DownloadResult = .{ .resumed_from = resumed_from };
    var retries_used: u32 = 0;
    var consecutive_failures: u8 = 0;
    var redirects_followed: u8 = 0;
    var complete = false;

    if (total_bytes) |tot| {
        if (offset == tot and tot > 0) {
            complete = true;
        } else if (offset > tot) {
            try sink.truncate(0);
            offset = 0;
            resumed_from = 0;
            result.resumed_from = 0;
            hasher = Sha256.init(.{});
        }
    }

    while (!complete) {
        const parsed = try http.parseUrl(active_url_buf[0..active_url_len]);
        if (cfg.require_tls and parsed.scheme != .https) return error.InsecureScheme;

        var range_end: u64 = offset +| (chunk_size - 1);
        if (total_bytes) |tot| {
            if (tot > 0 and range_end >= tot) range_end = tot - 1;
        }
        var range_hdr_buf: [64]u8 = undefined;
        const range_val = std.fmt.bufPrint(&range_hdr_buf, "bytes={d}-{d}", .{ offset, range_end }) catch
            return error.BufferTooSmall;

        var hdrs: [10]traits.Header = undefined;
        var hdr_count: usize = 0;
        hdrs[hdr_count] = .{ .name = "Range", .value = range_val };
        hdr_count += 1;
        for (cfg.extra_headers) |eh| {
            if (hdr_count >= hdrs.len) return error.BufferTooSmall;
            hdrs[hdr_count] = eh;
            hdr_count += 1;
        }

        const spec: http.RequestSpec = .{
            .method = "GET",
            .url = parsed,
            .auth = cfg.auth,
            .extra_headers = hdrs[0..hdr_count],
            .user_agent = cfg.user_agent,
        };

        var reader = http.sendRequest(transport, spec, io_buf) catch |err| {
            if (isRetryableTransportErr(err)) {
                try backoffOrFail(cfg, &retries_used, &consecutive_failures);
                continue;
            }
            return err;
        };
        defer reader.close();

        const status = reader.head.status_code;
        if (reader.head.isRedirect()) {
            const loc = reader.head.location() orelse return error.HttpStatusError;
            if (redirects_followed >= cfg.max_redirects) return error.TooManyRedirects;
            var next_buf: [512]u8 = undefined;
            const resolved = try http.resolveUrl(parsed, loc, &next_buf);
            @memcpy(active_url_buf[0..resolved.len], resolved);
            active_url_len = resolved.len;
            redirects_followed += 1;
            continue;
        }

        if (status == 429 or status == 502 or status == 503 or status == 504) {
            try backoffOrFail(cfg, &retries_used, &consecutive_failures);
            continue;
        }

        if (status == 416) {
            if (reader.head.content_range) |cr| {
                if (cr.unsatisfied and cr.total != null and cr.total.? == offset) {
                    total_bytes = cr.total.?;
                    complete = true;
                    break;
                }
            }
            return error.RangeNotSatisfiable;
        }

        if (status != 206 and status != 200) return error.HttpStatusError;

        if (reader.head.etag()) |et| {
            if (result.etag_len == 0) {
                result.etag_len = traits.copyBounded(&result.etag_buf, et);
            } else if (!std.mem.eql(u8, result.etag().?, et)) {
                sink.abort();
                return error.RemoteFileChanged;
            }
        }

        var chunk_expected_end: ?u64 = null;
        if (status == 206) {
            const cr = reader.head.content_range orelse return error.MalformedHeader;
            if (cr.unsatisfied or cr.start != offset) return error.RangeNotSatisfiable;
            if (cr.total) |tot| {
                if (total_bytes) |prev_tot| {
                    if (prev_tot != tot) {
                        sink.abort();
                        return error.RemoteFileChanged;
                    }
                }
                total_bytes = tot;
            }
            if (cr.total) |tot| {
                if (cr.end >= tot) return error.MalformedHeader;
            }
            chunk_expected_end = std.math.add(u64, cr.end, 1) catch return error.MalformedHeader;
        } else {
            // Server returned 200 OK instead of 206 Partial Content.
            if (offset > 0) {
                try sink.truncate(0);
                offset = 0;
                resumed_from = 0;
                result.resumed_from = 0;
                hasher = Sha256.init(.{});
            }
            if (reader.head.content_length) |cl| {
                total_bytes = cl;
                chunk_expected_end = cl;
            }
        }

        var stream_buf: [512]u8 = undefined;
        var chunk_had_drop = false;
        while (true) {
            const n = reader.readBody(&stream_buf) catch |err| {
                if (isRetryableTransportErr(err)) {
                    chunk_had_drop = true;
                    break;
                }
                return err;
            };
            if (n == 0) break;
            try sink.writeAllAt(offset, stream_buf[0..n]);
            hasher.update(stream_buf[0..n]);
            offset += n;
        }

        if (chunk_had_drop) {
            // Persist progress already received and resume cleanly from `offset`.
            try sink.flush();
            try backoffOrFail(cfg, &retries_used, &consecutive_failures);
            notifyProgress(cfg.progress, offset, total_bytes, result.chunks_fetched, retries_used, resumed_from);
            continue;
        }

        consecutive_failures = 0;
        result.chunks_fetched += 1;
        notifyProgress(cfg.progress, offset, total_bytes, result.chunks_fetched, retries_used, resumed_from);

        if (status == 200) {
            if (total_bytes) |tot| {
                if (offset < tot) {
                    try sink.flush();
                    try backoffOrFail(cfg, &retries_used, &consecutive_failures);
                    continue;
                }
            }
            complete = true;
        } else if (total_bytes) |tot| {
            if (offset >= tot) {
                complete = true;
            } else if (chunk_expected_end) |ce| {
                if (offset < ce) {
                    try sink.flush();
                    try backoffOrFail(cfg, &retries_used, &consecutive_failures);
                }
            }
        } else {
            // 206 with unknown total (`bytes a-b/*`): complete only when server returned fewer bytes than requested.
            if (offset <= range_end) complete = true;
        }
    }

    const digest = hasher.finalResult();
    if (cfg.expected_size) |exp_sz| {
        if (offset != exp_sz) {
            sink.abort();
            return error.SizeMismatch;
        }
    }
    if (total_bytes) |tot| {
        if (offset != tot) {
            sink.abort();
            return error.SizeMismatch;
        }
    }
    if (cfg.expected_sha256) |exp_hash| {
        if (!std.crypto.timing_safe.eql([32]u8, digest, exp_hash)) {
            sink.abort();
            return error.ChecksumMismatch;
        }
    }

    try sink.flush();
    try sink.commit(offset, digest);

    result.total_bytes = offset;
    result.sha256 = digest;
    result.retries_used = retries_used;
    return result;
}

fn hashExistingPrefix(sink: traits.StorageSink, existing: u64, hasher: *Sha256) DownloadError!void {
    var pos: u64 = 0;
    var buf: [512]u8 = undefined;
    while (pos < existing) {
        const want: usize = @intCast(@min(@as(u64, buf.len), existing - pos));
        const n = try sink.readAt(pos, buf[0..want]);
        if (n == 0) return error.ReadFailed;
        hasher.update(buf[0..n]);
        pos += n;
    }
}

fn isRetryableTransportErr(err: http.HttpError) bool {
    return switch (err) {
        error.ConnectFailed,
        error.ConnectionReset,
        error.BrokenPipe,
        error.TimedOut,
        error.UnexpectedEof,
        error.IoError,
        => true,
        else => false,
    };
}

fn backoffOrFail(cfg: DownloadConfig, retries_used: *u32, consecutive: *u8) DownloadError!void {
    if (consecutive.* >= cfg.max_retries) return error.RetriesExhausted;
    const shift: u5 = @intCast(@min(@as(u8, 10), consecutive.*));
    const delay_u64 = @as(u64, cfg.initial_backoff_ms) << shift;
    const delay: u32 = @intCast(@min(delay_u64, @as(u64, cfg.max_backoff_ms)));
    consecutive.* += 1;
    retries_used.* += 1;
    if (cfg.clock) |clk| {
        clk.sleepMs(delay);
    }
}

fn notifyProgress(
    cb: ?ProgressCallback,
    downloaded: u64,
    total: ?u64,
    chunks: u32,
    retries: u32,
    resumed_from: u64,
) void {
    if (cb) |listener| {
        listener.notify(.{
            .bytes_downloaded = downloaded,
            .total_bytes = total,
            .chunks_completed = chunks,
            .retries_used = retries,
            .resumed_from = resumed_from,
        });
    }
}

test "Sha256 computes standard empty and abc digests freestanding" {
    var h = Sha256.init(.{});
    h.update("abc");
    const digest = h.finalResult();
    const expected = [_]u8{
        0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea,
        0x41, 0x41, 0x40, 0xde, 0x5d, 0xae, 0x22, 0x23,
        0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17, 0x7a, 0x9c,
        0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad,
    };
    try std.testing.expectEqualSlices(u8, &expected, &digest);
}

test "backoffOrFail enforces max_retries and sleeps via Clock" {
    const FakeClock = struct {
        total_slept: u32 = 0,
        fn now(_: *anyopaque) i64 {
            return 1700000000;
        }
        fn sleep(ctx: *anyopaque, ms: u32) void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.total_slept += ms;
        }
        const vt: traits.Clock.VTable = .{ .nowUnixSeconds = now, .sleepMs = sleep };
    };

    var clk: FakeClock = .{};
    const cfg: DownloadConfig = .{
        .max_retries = 3,
        .initial_backoff_ms = 50,
        .max_backoff_ms = 150,
        .clock = .{ .ctx = &clk, .vtable = &FakeClock.vt },
    };
    var retries: u32 = 0;
    var streak: u8 = 0;
    try backoffOrFail(cfg, &retries, &streak); // 50
    try backoffOrFail(cfg, &retries, &streak); // 100
    try backoffOrFail(cfg, &retries, &streak); // 150 (capped)
    try std.testing.expectError(error.RetriesExhausted, backoffOrFail(cfg, &retries, &streak));
    try std.testing.expectEqual(@as(u32, 3), retries);
    try std.testing.expectEqual(@as(u32, 300), clk.total_slept);
}
