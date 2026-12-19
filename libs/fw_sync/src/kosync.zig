//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1792: Bi-directional reading-progress & bookmark sync client
//! (KOSync-compatible JSON REST protocol over pluggable HTTPS `Transport`).
//! Zero heap allocation, freestanding-compatible, TLS-enforced by default.

const std = @import("std");
const traits = @import("traits.zig");
const http = @import("http.zig");

const Md5 = std.crypto.hash.Md5;

pub const KosyncError = http.HttpError || error{
    Unauthorized,
    UserAlreadyExists,
    HttpStatusError,
    MalformedJson,
    InvalidDocumentId,
    BookmarksFull,
};

/// Conflict resolution strategy for bi-directional reading progress sync.
pub const ConflictPolicy = enum {
    /// Newer Unix timestamp wins; ties break toward further progress.
    latest_timestamp,
    /// Higher reading percentage wins; ties break toward newer timestamp.
    furthest_progress,
    /// Always push local state to server.
    prefer_local,
    /// Always adopt remote state if present.
    prefer_remote,
};

/// KOSync client configuration.
pub const KosyncConfig = struct {
    base_url: []const u8,
    username: []const u8,
    /// 32-char lowercase hex MD5 password digest (see `md5Hex`).
    auth_key: []const u8,
    device_name: []const u8 = "RA8-Reader",
    device_id: []const u8 = "ra8-device-01",
    /// Enforce HTTPS (`https://`) by default per RA8FW-1792.
    require_tls: bool = true,
    user_agent: []const u8 = "RA8-KOSync/1.0",
    clock: ?traits.Clock = null,
};

/// Bounded KOSync reading-progress record (zero heap).
pub const ProgressRecord = struct {
    document_buf: [128]u8 = @splat(0),
    document_len: usize = 0,
    progress_buf: [256]u8 = @splat(0),
    progress_len: usize = 0,
    percentage: f32 = 0.0,
    device_buf: [64]u8 = @splat(0),
    device_len: usize = 0,
    device_id_buf: [64]u8 = @splat(0),
    device_id_len: usize = 0,
    timestamp: i64 = 0,

    pub fn init(
        doc: []const u8,
        prog: []const u8,
        pct: f32,
        dev: []const u8,
        dev_id: []const u8,
        ts: i64,
    ) ProgressRecord {
        var rec: ProgressRecord = .{
            .percentage = clampPercentage(pct),
            .timestamp = ts,
        };
        rec.document_len = traits.copyBounded(&rec.document_buf, doc);
        rec.progress_len = traits.copyBounded(&rec.progress_buf, prog);
        rec.device_len = traits.copyBounded(&rec.device_buf, dev);
        rec.device_id_len = traits.copyBounded(&rec.device_id_buf, dev_id);
        return rec;
    }

    pub fn document(self: *const ProgressRecord) []const u8 {
        return self.document_buf[0..self.document_len];
    }

    pub fn progress(self: *const ProgressRecord) []const u8 {
        return self.progress_buf[0..self.progress_len];
    }

    pub fn device(self: *const ProgressRecord) []const u8 {
        return self.device_buf[0..self.device_len];
    }

    pub fn deviceId(self: *const ProgressRecord) []const u8 {
        return self.device_id_buf[0..self.device_id_len];
    }
};

/// Bounded bookmark entry for bi-directional bookmark sync.
pub const BookmarkRecord = struct {
    position_buf: [256]u8 = @splat(0),
    position_len: usize = 0,
    label_buf: [128]u8 = @splat(0),
    label_len: usize = 0,
    percentage: f32 = 0.0,
    timestamp: i64 = 0,
    deleted: bool = false,

    pub fn init(pos: []const u8, lbl: []const u8, pct: f32, ts: i64, deleted: bool) BookmarkRecord {
        var b: BookmarkRecord = .{
            .percentage = clampPercentage(pct),
            .timestamp = ts,
            .deleted = deleted,
        };
        b.position_len = traits.copyBounded(&b.position_buf, pos);
        b.label_len = traits.copyBounded(&b.label_buf, lbl);
        return b;
    }

    pub fn position(self: *const BookmarkRecord) []const u8 {
        return self.position_buf[0..self.position_len];
    }

    pub fn label(self: *const BookmarkRecord) []const u8 {
        return self.label_buf[0..self.label_len];
    }
};

/// Outcome of bi-directional progress reconciliation.
pub const SyncAction = enum {
    up_to_date,
    pushed_local,
    pulled_remote,
};

pub const SyncOutcome = struct {
    action: SyncAction,
    record: ProgressRecord,
};

pub const BookmarkSyncOutcome = struct {
    merged_count: usize,
    pushed_to_remote: bool,
    pulled_from_remote: bool,
};

/// Compute lowercase 32-hex-char MD5 digest (KOSync `x-auth-key` password hash).
pub fn md5Hex(input: []const u8) [32]u8 {
    var digest: [16]u8 = undefined;
    Md5.hash(input, &digest, .{});
    const hex = "0123456789abcdef";
    var out: [32]u8 = undefined;
    for (digest, 0..) |b, i| {
        out[i * 2] = hex[b >> 4];
        out[i * 2 + 1] = hex[b & 0x0F];
    }
    return out;
}

/// Pure reconciliation decision between local and optional remote progress.
pub fn reconcileProgress(
    local: ProgressRecord,
    remote_opt: ?ProgressRecord,
    policy: ConflictPolicy,
) SyncOutcome {
    const remote = remote_opt orelse return .{ .action = .pushed_local, .record = local };

    const same_pos = std.mem.eql(u8, local.progress(), remote.progress()) and
        @abs(local.percentage - remote.percentage) < 0.0001;
    if (same_pos) {
        var winner = if (remote.timestamp >= local.timestamp) remote else local;
        if (winner.document_len == 0) {
            winner.document_len = traits.copyBounded(&winner.document_buf, local.document());
        }
        return .{ .action = .up_to_date, .record = winner };
    }

    return switch (policy) {
        .prefer_local => .{ .action = .pushed_local, .record = local },
        .prefer_remote => .{ .action = .pulled_remote, .record = remote },
        .latest_timestamp => if (local.timestamp > remote.timestamp)
            .{ .action = .pushed_local, .record = local }
        else if (remote.timestamp > local.timestamp)
            .{ .action = .pulled_remote, .record = remote }
        else if (local.percentage >= remote.percentage)
            .{ .action = .pushed_local, .record = local }
        else
            .{ .action = .pulled_remote, .record = remote },
        .furthest_progress => if (local.percentage > remote.percentage)
            .{ .action = .pushed_local, .record = local }
        else if (remote.percentage > local.percentage)
            .{ .action = .pulled_remote, .record = remote }
        else if (local.timestamp >= remote.timestamp)
            .{ .action = .pushed_local, .record = local }
        else
            .{ .action = .pulled_remote, .record = remote },
    };
}

/// Deterministic zero-heap merge of local and remote bookmark sets keyed by
/// `position()`, where newer `timestamp` wins per position (including tombstones).
pub fn mergeBookmarks(
    local: []const BookmarkRecord,
    remote: []const BookmarkRecord,
    out: []BookmarkRecord,
) KosyncError!BookmarkSyncOutcome {
    var count: usize = 0;
    var pulled = false;
    var pushed = false;

    for (local) |lb| {
        if (count >= out.len) return error.BookmarksFull;
        out[count] = lb;
        count += 1;
    }

    for (remote) |rb| {
        var found: ?usize = null;
        for (out[0..count], 0..) |*existing, i| {
            if (std.mem.eql(u8, existing.position(), rb.position())) {
                found = i;
                break;
            }
        }
        if (found) |idx| {
            if (rb.timestamp > out[idx].timestamp) {
                out[idx] = rb;
                pulled = true;
            } else if (out[idx].timestamp > rb.timestamp) {
                pushed = true;
            }
        } else {
            if (count >= out.len) return error.BookmarksFull;
            out[count] = rb;
            count += 1;
            pulled = true;
        }
    }

    // Check if local contains any position absent from remote.
    if (!pushed) {
        for (local) |lb| {
            var in_remote = false;
            for (remote) |rb| {
                if (std.mem.eql(u8, lb.position(), rb.position())) {
                    in_remote = true;
                    break;
                }
            }
            if (!in_remote) {
                pushed = true;
                break;
            }
        }
    }

    return .{
        .merged_count = count,
        .pushed_to_remote = pushed,
        .pulled_from_remote = pulled,
    };
}

/// KOSync HTTPS REST client (zero heap allocation).
pub const KosyncClient = struct {
    transport: traits.Transport,
    cfg: KosyncConfig,

    pub fn init(transport: traits.Transport, cfg: KosyncConfig) KosyncClient {
        return .{ .transport = transport, .cfg = cfg };
    }

    /// Register a new user via `POST /users/create`.
    pub fn registerUser(
        self: *const KosyncClient,
        username: []const u8,
        password_md5_hex: []const u8,
        io_buf: []u8,
        resp_buf: []u8,
    ) KosyncError!void {
        var url_buf: [512]u8 = undefined;
        const url = try self.buildEndpointUrl("/users/create", &url_buf);

        var body_buf: [384]u8 = undefined;
        var w = JsonWriter{ .buf = &body_buf };
        try w.raw("{\"username\":\"");
        try w.escaped(username);
        try w.raw("\",\"password\":\"");
        try w.escaped(password_md5_hex);
        try w.raw("\"}");

        const status = try self.executeJson("POST", url, .none, w.written(), io_buf, resp_buf);
        if (status.code == 201 or status.code == 200) return;
        if (status.code == 402 or status.code == 409) return error.UserAlreadyExists;
        return error.HttpStatusError;
    }

    /// Verify user credentials via `GET /users/auth`.
    pub fn verifyAuth(self: *const KosyncClient, io_buf: []u8, resp_buf: []u8) KosyncError!bool {
        var url_buf: [512]u8 = undefined;
        const url = try self.buildEndpointUrl("/users/auth", &url_buf);
        const res = try self.executeJson("GET", url, self.authHeader(), "", io_buf, resp_buf);
        if (res.code == 200) return true;
        if (res.code == 401 or res.code == 403) return false;
        return error.HttpStatusError;
    }

    /// Push reading progress via `PUT /syncs/progress`. Returns server timestamp.
    pub fn pushProgress(
        self: *const KosyncClient,
        record: ProgressRecord,
        io_buf: []u8,
        resp_buf: []u8,
    ) KosyncError!i64 {
        if (record.document().len == 0) return error.InvalidDocumentId;
        var url_buf: [512]u8 = undefined;
        const url = try self.buildEndpointUrl("/syncs/progress", &url_buf);

        var body_buf: [768]u8 = undefined;
        const payload = try encodeProgressJson(record, self.cfg.device_name, self.cfg.device_id, &body_buf);
        const res = try self.executeJson("PUT", url, self.authHeader(), payload, io_buf, resp_buf);
        if (res.code == 401 or res.code == 403) return error.Unauthorized;
        if (res.code != 200 and res.code != 201) return error.HttpStatusError;

        if (extractJsonInt(res.body, "\"timestamp\"")) |ts| return ts;
        return record.timestamp;
    }

    /// Pull remote reading progress via `GET /syncs/progress/{document}`.
    pub fn pullProgress(
        self: *const KosyncClient,
        document: []const u8,
        io_buf: []u8,
        resp_buf: []u8,
    ) KosyncError!?ProgressRecord {
        if (document.len == 0) return error.InvalidDocumentId;
        var enc_doc: [256]u8 = undefined;
        const doc_q = try http.urlEncode(document, &enc_doc);
        var path_buf: [320]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buf, "/syncs/progress/{s}", .{doc_q}) catch return error.BufferTooSmall;
        var url_buf: [512]u8 = undefined;
        const url = try self.buildEndpointUrl(path, &url_buf);

        const res = try self.executeJson("GET", url, self.authHeader(), "", io_buf, resp_buf);
        if (res.code == 401 or res.code == 403) return error.Unauthorized;
        if (res.code == 404 or res.code == 204) return null;
        if (res.code != 200) return error.HttpStatusError;

        const trimmed = std.mem.trim(u8, res.body, " \t\r\n");
        if (trimmed.len == 0 or std.mem.eql(u8, trimmed, "{}")) return null;
        return try decodeProgressJson(trimmed, document);
    }

    /// Full bi-directional reading-progress sync (pull -> reconcile -> push if local wins).
    pub fn syncProgress(
        self: *const KosyncClient,
        local: ProgressRecord,
        policy: ConflictPolicy,
        io_buf: []u8,
        resp_buf: []u8,
    ) KosyncError!SyncOutcome {
        const remote = try self.pullProgress(local.document(), io_buf, resp_buf);
        var decision = reconcileProgress(local, remote, policy);
        if (decision.action == .pushed_local) {
            const server_ts = try self.pushProgress(decision.record, io_buf, resp_buf);
            decision.record.timestamp = server_ts;
        }
        return decision;
    }

    /// Pull remote bookmark list via `GET /syncs/bookmarks/{document}`.
    pub fn pullBookmarks(
        self: *const KosyncClient,
        document: []const u8,
        io_buf: []u8,
        resp_buf: []u8,
        out_bookmarks: []BookmarkRecord,
    ) KosyncError!usize {
        if (document.len == 0) return error.InvalidDocumentId;
        var enc_doc: [256]u8 = undefined;
        const doc_q = try http.urlEncode(document, &enc_doc);
        var path_buf: [320]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buf, "/syncs/bookmarks/{s}", .{doc_q}) catch return error.BufferTooSmall;
        var url_buf: [512]u8 = undefined;
        const url = try self.buildEndpointUrl(path, &url_buf);

        const res = try self.executeJson("GET", url, self.authHeader(), "", io_buf, resp_buf);
        if (res.code == 401 or res.code == 403) return error.Unauthorized;
        if (res.code == 404 or res.code == 204) return 0;
        if (res.code != 200) return error.HttpStatusError;
        return decodeBookmarksJson(res.body, out_bookmarks);
    }

    /// Push bookmark list via `PUT /syncs/bookmarks/{document}`.
    pub fn pushBookmarks(
        self: *const KosyncClient,
        document: []const u8,
        bookmarks: []const BookmarkRecord,
        io_buf: []u8,
        payload_buf: []u8,
        resp_buf: []u8,
    ) KosyncError!void {
        if (document.len == 0) return error.InvalidDocumentId;
        var enc_doc: [256]u8 = undefined;
        const doc_q = try http.urlEncode(document, &enc_doc);
        var path_buf: [320]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buf, "/syncs/bookmarks/{s}", .{doc_q}) catch return error.BufferTooSmall;
        var url_buf: [512]u8 = undefined;
        const url = try self.buildEndpointUrl(path, &url_buf);

        const payload = try encodeBookmarksJson(document, bookmarks, payload_buf);
        const res = try self.executeJson("PUT", url, self.authHeader(), payload, io_buf, resp_buf);
        if (res.code == 401 or res.code == 403) return error.Unauthorized;
        if (res.code != 200 and res.code != 201) return error.HttpStatusError;
    }

    /// Full bi-directional bookmark sync (pull -> merge -> push if local has updates).
    pub fn syncBookmarks(
        self: *const KosyncClient,
        document: []const u8,
        local: []const BookmarkRecord,
        remote_scratch: []BookmarkRecord,
        out_merged: []BookmarkRecord,
        io_buf: []u8,
        payload_buf: []u8,
        resp_buf: []u8,
    ) KosyncError!BookmarkSyncOutcome {
        const remote_n = try self.pullBookmarks(document, io_buf, resp_buf, remote_scratch);
        const outcome = try mergeBookmarks(local, remote_scratch[0..remote_n], out_merged);
        if (outcome.pushed_to_remote) {
            try self.pushBookmarks(document, out_merged[0..outcome.merged_count], io_buf, payload_buf, resp_buf);
        }
        return outcome;
    }

    fn authHeader(self: *const KosyncClient) traits.AuthConfig {
        return .{ .kosync = .{
            .user = self.cfg.username,
            .key = self.cfg.auth_key,
        } };
    }

    fn buildEndpointUrl(self: *const KosyncClient, suffix: []const u8, out: []u8) KosyncError!http.ParsedUrl {
        const base = std.mem.trimEnd(u8, self.cfg.base_url, "/");
        const full = std.fmt.bufPrint(out, "{s}{s}", .{ base, suffix }) catch return error.BufferTooSmall;
        const parsed = try http.parseUrl(full);
        if (self.cfg.require_tls and parsed.scheme != .https) return error.InsecureScheme;
        return parsed;
    }

    const RawResp = struct {
        code: u16,
        body: []const u8,
    };

    fn executeJson(
        self: *const KosyncClient,
        method: []const u8,
        url: http.ParsedUrl,
        auth: traits.AuthConfig,
        body: []const u8,
        io_buf: []u8,
        resp_buf: []u8,
    ) KosyncError!RawResp {
        const hdrs = [_]traits.Header{
            .{ .name = "Accept", .value = "application/vnd.koreader.v1+json, application/json" },
        };
        var reader = try http.sendRequest(self.transport, .{
            .method = method,
            .url = url,
            .auth = auth,
            .extra_headers = &hdrs,
            .content_type = if (body.len > 0) "application/json" else null,
            .body = body,
            .user_agent = self.cfg.user_agent,
        }, io_buf);
        defer reader.close();

        const data = try reader.readAllBody(resp_buf);
        return .{ .code = reader.head.status_code, .body = data };
    }
};

/// Encode a `ProgressRecord` into KOSync JSON format.
pub fn encodeProgressJson(
    rec: ProgressRecord,
    default_device: []const u8,
    default_device_id: []const u8,
    out: []u8,
) KosyncError![]const u8 {
    var w = JsonWriter{ .buf = out };
    const dev = if (rec.device().len > 0) rec.device() else default_device;
    const dev_id = if (rec.deviceId().len > 0) rec.deviceId() else default_device_id;

    try w.raw("{\"document\":\"");
    try w.escaped(rec.document());
    try w.raw("\",\"progress\":\"");
    try w.escaped(rec.progress());
    try w.print("\",\"percentage\":{d:.6},\"device\":\"", .{clampPercentage(rec.percentage)});
    try w.escaped(dev);
    try w.raw("\",\"device_id\":\"");
    try w.escaped(dev_id);
    if (rec.timestamp > 0) {
        try w.print("\",\"timestamp\":{d}}}", .{rec.timestamp});
    } else {
        try w.raw("\"}");
    }
    return w.written();
}

/// Decode a KOSync progress JSON object into `ProgressRecord`.
pub fn decodeProgressJson(json: []const u8, fallback_doc: []const u8) KosyncError!ProgressRecord {
    var rec: ProgressRecord = .{};
    var tmp: [256]u8 = undefined;

    if (extractJsonStringDecoded(json, "\"document\"", &tmp)) |doc| {
        rec.document_len = traits.copyBounded(&rec.document_buf, doc);
    } else {
        rec.document_len = traits.copyBounded(&rec.document_buf, fallback_doc);
    }

    const prog = extractJsonStringDecoded(json, "\"progress\"", &tmp) orelse return error.MalformedJson;
    rec.progress_len = traits.copyBounded(&rec.progress_buf, prog);

    if (extractJsonFloat(json, "\"percentage\"")) |pct| {
        rec.percentage = clampPercentage(pct);
    }
    if (extractJsonStringDecoded(json, "\"device\"", &tmp)) |dev| {
        rec.device_len = traits.copyBounded(&rec.device_buf, dev);
    }
    if (extractJsonStringDecoded(json, "\"device_id\"", &tmp)) |did| {
        rec.device_id_len = traits.copyBounded(&rec.device_id_buf, did);
    }
    if (extractJsonInt(json, "\"timestamp\"")) |ts| {
        rec.timestamp = ts;
    }
    return rec;
}

/// Encode bookmark array payload into JSON.
pub fn encodeBookmarksJson(
    document: []const u8,
    bookmarks: []const BookmarkRecord,
    out: []u8,
) KosyncError![]const u8 {
    var w = JsonWriter{ .buf = out };
    try w.raw("{\"document\":\"");
    try w.escaped(document);
    try w.raw("\",\"bookmarks\":[");
    for (bookmarks, 0..) |bm, idx| {
        if (idx > 0) try w.raw(",");
        try w.raw("{\"position\":\"");
        try w.escaped(bm.position());
        try w.raw("\",\"label\":\"");
        try w.escaped(bm.label());
        try w.print("\",\"percentage\":{d:.6},\"timestamp\":{d},\"deleted\":{s}}}", .{
            clampPercentage(bm.percentage),
            bm.timestamp,
            if (bm.deleted) "true" else "false",
        });
    }
    try w.raw("]}");
    return w.written();
}

/// Decode bookmark array payload `{"bookmarks":[...]}` into `out`.
pub fn decodeBookmarksJson(json: []const u8, out: []BookmarkRecord) KosyncError!usize {
    const key_pos = std.mem.indexOf(u8, json, "\"bookmarks\"") orelse return 0;
    const arr_start = std.mem.indexOfScalarPos(u8, json, key_pos + 11, '[') orelse return error.MalformedJson;

    var count: usize = 0;
    var i: usize = arr_start + 1;
    var tmp: [256]u8 = undefined;

    while (i < json.len) {
        while (i < json.len and (json[i] == ' ' or json[i] == '\t' or json[i] == '\r' or json[i] == '\n' or json[i] == ',')) : (i += 1) {}
        if (i >= json.len or json[i] == ']') break;
        if (json[i] != '{') return error.MalformedJson;
        const end = findObjEnd(json, i) orelse return error.MalformedJson;
        const obj = json[i .. end + 1];
        i = end + 1;

        if (count >= out.len) return error.BookmarksFull;
        var bm: BookmarkRecord = .{};
        if (extractJsonStringDecoded(obj, "\"position\"", &tmp)) |p| {
            bm.position_len = traits.copyBounded(&bm.position_buf, p);
        }
        if (extractJsonStringDecoded(obj, "\"label\"", &tmp)) |l| {
            bm.label_len = traits.copyBounded(&bm.label_buf, l);
        }
        if (extractJsonFloat(obj, "\"percentage\"")) |pct| {
            bm.percentage = clampPercentage(pct);
        }
        if (extractJsonInt(obj, "\"timestamp\"")) |ts| {
            bm.timestamp = ts;
        }
        if (extractJsonBool(obj, "\"deleted\"")) |del| {
            bm.deleted = del;
        }
        out[count] = bm;
        count += 1;
    }
    return count;
}

fn clampPercentage(v: f32) f32 {
    if (std.math.isNan(v) or v < 0.0) return 0.0;
    if (v > 1.0) return 1.0;
    return v;
}

const JsonWriter = struct {
    buf: []u8,
    pos: usize = 0,

    fn raw(self: *JsonWriter, s: []const u8) KosyncError!void {
        if (self.pos + s.len > self.buf.len) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + s.len], s);
        self.pos += s.len;
    }

    fn print(self: *JsonWriter, comptime fmt: []const u8, args: anytype) KosyncError!void {
        const s = std.fmt.bufPrint(self.buf[self.pos..], fmt, args) catch return error.BufferTooSmall;
        self.pos += s.len;
    }

    fn escaped(self: *JsonWriter, s: []const u8) KosyncError!void {
        for (s) |c| {
            switch (c) {
                '"' => try self.raw("\\\""),
                '\\' => try self.raw("\\\\"),
                '\n' => try self.raw("\\n"),
                '\r' => try self.raw("\\r"),
                '\t' => try self.raw("\\t"),
                else => if (c < 0x20) {
                    try self.print("\\u{x:0>4}", .{c});
                } else {
                    if (self.pos >= self.buf.len) return error.BufferTooSmall;
                    self.buf[self.pos] = c;
                    self.pos += 1;
                },
            }
        }
    }

    fn written(self: *const JsonWriter) []const u8 {
        return self.buf[0..self.pos];
    }
};

fn findObjEnd(src: []const u8, open: usize) ?usize {
    var depth: usize = 0;
    var in_str = false;
    var esc = false;
    var i = open;
    while (i < src.len) : (i += 1) {
        const c = src[i];
        if (in_str) {
            if (esc) {
                esc = false;
            } else if (c == '\\') {
                esc = true;
            } else if (c == '"') {
                in_str = false;
            }
            continue;
        }
        if (c == '"') {
            in_str = true;
        } else if (c == '{') {
            depth += 1;
        } else if (c == '}') {
            depth -= 1;
            if (depth == 0) return i;
        }
    }
    return null;
}

fn findJsonValueStart(obj: []const u8, key_quoted: []const u8) ?usize {
    const kpos = std.mem.indexOf(u8, obj, key_quoted) orelse return null;
    const colon = std.mem.indexOfScalarPos(u8, obj, kpos + key_quoted.len, ':') orelse return null;
    var i = colon + 1;
    while (i < obj.len and (obj[i] == ' ' or obj[i] == '\t' or obj[i] == '\r' or obj[i] == '\n')) : (i += 1) {}
    return if (i < obj.len) i else null;
}

fn extractJsonStringDecoded(obj: []const u8, key_quoted: []const u8, out: []u8) ?[]const u8 {
    var i = findJsonValueStart(obj, key_quoted) orelse return null;
    if (obj[i] != '"') return null;
    i += 1;
    var pos: usize = 0;
    while (i < obj.len) {
        const c = obj[i];
        if (c == '"') return out[0..pos];
        if (c == '\\') {
            i += 1;
            if (i >= obj.len) return null;
            const esc = obj[i];
            const decoded: u8 = switch (esc) {
                '"' => '"',
                '\\' => '\\',
                '/' => '/',
                'n' => '\n',
                'r' => '\r',
                't' => '\t',
                else => esc,
            };
            if (pos < out.len) {
                out[pos] = decoded;
                pos += 1;
            }
            i += 1;
        } else {
            if (pos < out.len) {
                out[pos] = c;
                pos += 1;
            }
            i += 1;
        }
    }
    return null;
}

fn extractJsonInt(obj: []const u8, key_quoted: []const u8) ?i64 {
    const start = findJsonValueStart(obj, key_quoted) orelse return null;
    var end = start;
    if (end < obj.len and obj[end] == '-') end += 1;
    while (end < obj.len and obj[end] >= '0' and obj[end] <= '9') : (end += 1) {}
    if (end == start) return null;
    return std.fmt.parseInt(i64, obj[start..end], 10) catch null;
}

fn extractJsonFloat(obj: []const u8, key_quoted: []const u8) ?f32 {
    const start = findJsonValueStart(obj, key_quoted) orelse return null;
    var end = start;
    while (end < obj.len) : (end += 1) {
        const c = obj[end];
        if (!((c >= '0' and c <= '9') or c == '.' or c == '-' or c == '+' or c == 'e' or c == 'E')) break;
    }
    if (end == start) return null;
    return std.fmt.parseFloat(f32, obj[start..end]) catch null;
}

fn extractJsonBool(obj: []const u8, key_quoted: []const u8) ?bool {
    const start = findJsonValueStart(obj, key_quoted) orelse return null;
    if (std.mem.startsWith(u8, obj[start..], "true")) return true;
    if (std.mem.startsWith(u8, obj[start..], "false")) return false;
    return null;
}

// --- tests ---

test "md5Hex matches RFC 1321 test vectors" {
    try std.testing.expectEqualStrings("d41d8cd98f00b204e9800998ecf8427e", &md5Hex(""));
    try std.testing.expectEqualStrings("900150983cd24fb0d6963f7d28e17f72", &md5Hex("abc"));
}

test "encodeProgressJson and decodeProgressJson roundtrip with escaped quotes" {
    const rec = ProgressRecord.init(
        "doc-md5-abc123",
        "/body/DocFragment[2]/p[7]\"quote\"",
        0.425,
        "RA8-D2",
        "dev-007",
        1700001234,
    );
    var buf: [512]u8 = undefined;
    const json = try encodeProgressJson(rec, "fallback", "id", &buf);
    const decoded = try decodeProgressJson(json, "fallback");

    try std.testing.expectEqualStrings("doc-md5-abc123", decoded.document());
    try std.testing.expectEqualStrings("/body/DocFragment[2]/p[7]\"quote\"", decoded.progress());
    try std.testing.expectApproxEqAbs(@as(f32, 0.425), decoded.percentage, 0.0005);
    try std.testing.expectEqualStrings("RA8-D2", decoded.device());
    try std.testing.expectEqual(@as(i64, 1700001234), decoded.timestamp);
}

test "reconcileProgress handles latest_timestamp, furthest_progress, and up_to_date" {
    const local = ProgressRecord.init("doc1", "p10", 0.20, "RA8", "d1", 200);
    const remote = ProgressRecord.init("doc1", "p25", 0.50, "Phone", "d2", 150);

    const by_time = reconcileProgress(local, remote, .latest_timestamp);
    try std.testing.expectEqual(SyncAction.pushed_local, by_time.action);

    const by_dist = reconcileProgress(local, remote, .furthest_progress);
    try std.testing.expectEqual(SyncAction.pulled_remote, by_dist.action);
    try std.testing.expectEqualStrings("p25", by_dist.record.progress());

    const same = ProgressRecord.init("doc1", "p10", 0.20, "Phone", "d2", 250);
    const eq = reconcileProgress(local, same, .latest_timestamp);
    try std.testing.expectEqual(SyncAction.up_to_date, eq.action);
}

test "mergeBookmarks merges disjoint and conflicting entries by timestamp" {
    const local = [_]BookmarkRecord{
        BookmarkRecord.init("ch1:10", "Intro", 0.05, 100, false),
        BookmarkRecord.init("ch3:42", "Updated Note", 0.30, 300, false),
    };
    const remote = [_]BookmarkRecord{
        BookmarkRecord.init("ch3:42", "Old Note", 0.30, 150, false),
        BookmarkRecord.init("ch9:01", "Finale", 0.92, 250, false),
    };
    var merged: [8]BookmarkRecord = undefined;
    const out = try mergeBookmarks(&local, &remote, &merged);
    try std.testing.expectEqual(@as(usize, 3), out.merged_count);
    try std.testing.expect(out.pushed_to_remote);
    try std.testing.expect(out.pulled_from_remote);
    try std.testing.expectEqualStrings("Updated Note", merged[1].label());
    try std.testing.expectEqualStrings("Finale", merged[2].label());
}
