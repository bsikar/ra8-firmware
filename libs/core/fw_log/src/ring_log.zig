//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Structured zero-heap ring-buffer kernel logger (`RA8FW-1813`) with
//! per-subsystem log levels and deterministic CRC-32 panic flash flush.

const std = @import("std");

pub const max_msg_len: usize = 96;
pub const flush_magic: [4]u8 = .{ 'F', 'L', 'L', 'G' };
pub const flush_version: u16 = 1;
pub const flush_header_bytes: usize = 28;
pub const encoded_entry_bytes: usize = 116;

pub const Level = enum(u8) {
    err = 0,
    warn = 1,
    info = 2,
    debug = 3,
    trace = 4,

    pub fn label(self: Level) []const u8 {
        return switch (self) {
            .err => "ERR ",
            .warn => "WARN",
            .info => "INFO",
            .debug => "DBG ",
            .trace => "TRC ",
        };
    }

    pub fn fromU8(v: u8) ?Level {
        return switch (v) {
            0 => .err,
            1 => .warn,
            2 => .info,
            3 => .debug,
            4 => .trace,
            else => null,
        };
    }
};

pub const FilterLevel = enum(u8) {
    off = 0,
    err = 1,
    warn = 2,
    info = 3,
    debug = 4,
    trace = 5,

    pub fn allows(self: FilterLevel, level: Level) bool {
        return @backingInt(self) >= @as(u8, @backingInt(level)) + 1;
    }

    pub fn fromLevel(level: Level) FilterLevel {
        return @fromBackingInt(@intCast(@as(u8, @backingInt(level)) + 1));
    }
};

pub const Subsystem = enum(u8) {
    kernel = 0,
    sched = 1,
    mem = 2,
    fs = 3,
    net = 4,
    wifi = 5,
    ble = 6,
    usb = 7,
    display = 8,
    power = 9,
    ota = 10,
    sec = 11,
    shell = 12,
    driver = 13,
    app = 14,
    user = 15,

    pub const count: usize = 16;

    pub fn name(self: Subsystem) []const u8 {
        return @tagName(self);
    }

    pub fn fromU8(v: u8) ?Subsystem {
        if (v >= count) return null;
        return @fromBackingInt(@intCast(v));
    }
};

pub const Entry = struct {
    seq: u32 = 0,
    timestamp_us: u64 = 0,
    level: Level = .info,
    subsystem: Subsystem = .kernel,
    task_id: u16 = 0,
    msg_len: u8 = 0,
    msg: [max_msg_len]u8 = @splat(0),

    pub fn message(self: *const Entry) []const u8 {
        const n: usize = @min(@as(usize, self.msg_len), max_msg_len);
        return self.msg[0..n];
    }

    pub fn formatLine(self: *const Entry, buf: []u8) []const u8 {
        const secs = self.timestamp_us / 1_000_000;
        const usecs = self.timestamp_us % 1_000_000;
        return std.fmt.bufPrint(
            buf,
            "[{d: >5}.{d:0>6}] [{s}] [{s: <7}] [t:{d:0>4}] {s}\n",
            .{ secs, usecs, self.level.label(), self.subsystem.name(), self.task_id, self.message() },
        ) catch buf[0..0];
    }

    pub fn encode(self: *const Entry, out: *[encoded_entry_bytes]u8) void {
        @memset(out, 0);
        std.mem.writeInt(u32, out[0..4], self.seq, .little);
        std.mem.writeInt(u64, out[4..12], self.timestamp_us, .little);
        out[12] = @backingInt(self.level);
        out[13] = @backingInt(self.subsystem);
        std.mem.writeInt(u16, out[14..16], self.task_id, .little);
        const n: usize = @min(@as(usize, self.msg_len), max_msg_len);
        out[16] = @intCast(n);
        @memcpy(out[20 .. 20 + n], self.msg[0..n]);
    }

    pub fn decode(bytes: *const [encoded_entry_bytes]u8) ParseError!Entry {
        const level = Level.fromU8(bytes[12]) orelse return error.InvalidEntry;
        const subsys = Subsystem.fromU8(bytes[13]) orelse return error.InvalidEntry;
        const msg_len: usize = bytes[16];
        if (msg_len > max_msg_len) return error.InvalidEntry;
        var entry = Entry{
            .seq = std.mem.readInt(u32, bytes[0..4], .little),
            .timestamp_us = std.mem.readInt(u64, bytes[4..12], .little),
            .level = level,
            .subsystem = subsys,
            .task_id = std.mem.readInt(u16, bytes[14..16], .little),
            .msg_len = @intCast(msg_len),
        };
        @memcpy(entry.msg[0..msg_len], bytes[20 .. 20 + msg_len]);
        return entry;
    }
};

pub const FlushError = error{
    BufferTooSmall,
    EraseFailed,
    WriteFailed,
};

pub const ParseError = error{
    Truncated,
    InvalidMagic,
    UnsupportedVersion,
    ChecksumMismatch,
    InvalidEntry,
};

pub const FlashSink = struct {
    ctx: ?*anyopaque = null,
    eraseFn: ?*const fn (ctx: ?*anyopaque, offset: u32, len: usize) bool = null,
    writeFn: *const fn (ctx: ?*anyopaque, offset: u32, data: []const u8) bool,
};

pub const FlushResult = struct {
    entries_written: u32,
    bytes_written: usize,
    crc32: u32,
};

pub const FlushedSummary = struct {
    total_entries: u32,
    decoded_entries: usize,
    dropped_count: u32,
    next_seq: u32,
    crc32: u32,
};

pub const Stats = struct {
    capacity: usize,
    count: usize,
    next_seq: u32,
    dropped_count: u32,
};

pub fn RingLog(comptime capacity: usize) type {
    comptime {
        if (capacity == 0) @compileError("RingLog capacity must be > 0");
    }

    return struct {
        const Self = @This();

        entries: [capacity]Entry = @splat(.{}),
        head: usize = 0,
        count: usize = 0,
        next_seq: u32 = 1,
        dropped_count: u32 = 0,
        global_level: FilterLevel = .info,
        subsys_levels: [Subsystem.count]?FilterLevel = @splat(null),

        pub fn init(global_level: FilterLevel) Self {
            return .{ .global_level = global_level };
        }

        pub fn setGlobalLevel(self: *Self, level: FilterLevel) void {
            self.global_level = level;
        }

        pub fn setSubsystemLevel(self: *Self, subsys: Subsystem, level: ?FilterLevel) void {
            self.subsys_levels[@backingInt(subsys)] = level;
        }

        pub fn effectiveLevel(self: *const Self, subsys: Subsystem) FilterLevel {
            if (self.subsys_levels[@backingInt(subsys)]) |override| {
                return override;
            }
            return self.global_level;
        }

        pub fn isEnabled(self: *const Self, subsys: Subsystem, level: Level) bool {
            return self.effectiveLevel(subsys).allows(level);
        }

        pub fn log(
            self: *Self,
            timestamp_us: u64,
            level: Level,
            subsys: Subsystem,
            task_id: u16,
            msg: []const u8,
        ) bool {
            if (!self.isEnabled(subsys, level)) return false;

            const n: usize = @min(msg.len, max_msg_len);
            var entry = Entry{
                .seq = self.next_seq,
                .timestamp_us = timestamp_us,
                .level = level,
                .subsystem = subsys,
                .task_id = task_id,
                .msg_len = @intCast(n),
            };
            @memcpy(entry.msg[0..n], msg[0..n]);

            self.entries[self.head] = entry;
            self.head = (self.head + 1) % capacity;
            if (self.count < capacity) {
                self.count += 1;
            } else {
                self.dropped_count +|= 1;
            }
            self.next_seq +%= 1;
            if (self.next_seq == 0) self.next_seq = 1;
            return true;
        }

        pub fn logFmt(
            self: *Self,
            timestamp_us: u64,
            level: Level,
            subsys: Subsystem,
            task_id: u16,
            comptime fmt: []const u8,
            args: anytype,
        ) bool {
            if (!self.isEnabled(subsys, level)) return false;
            var stack_buf: [max_msg_len]u8 = @splat(0);
            var w = std.Io.Writer.fixed(&stack_buf);
            w.print(fmt, args) catch {};
            return self.log(timestamp_us, level, subsys, task_id, w.buffered());
        }

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.count = 0;
        }

        pub fn stats(self: *const Self) Stats {
            return .{
                .capacity = capacity,
                .count = self.count,
                .next_seq = self.next_seq,
                .dropped_count = self.dropped_count,
            };
        }

        pub fn oldestIndex(self: *const Self) usize {
            if (self.count < capacity) {
                return (self.head + capacity - self.count) % capacity;
            }
            return self.head;
        }

        pub fn getChronological(self: *const Self, idx: usize) ?*const Entry {
            if (idx >= self.count) return null;
            const slot = (self.oldestIndex() + idx) % capacity;
            return &self.entries[slot];
        }

        pub fn copyRange(self: *const Self, offset: usize, out: []Entry) usize {
            if (offset >= self.count) return 0;
            const avail = self.count - offset;
            const n = @min(avail, out.len);
            for (0..n) |i| {
                out[i] = self.getChronological(offset + i).?.*;
            }
            return n;
        }

        pub fn panicFlush(
            self: *const Self,
            sink: FlashSink,
            base_offset: u32,
            max_bytes: usize,
        ) FlushError!FlushResult {
            if (max_bytes < flush_header_bytes) return error.BufferTooSmall;
            const max_entries = (max_bytes - flush_header_bytes) / encoded_entry_bytes;
            const count_to_write: usize = @min(self.count, max_entries);
            const start_idx = self.count - count_to_write;
            const payload_bytes = count_to_write * encoded_entry_bytes;
            const total_bytes = flush_header_bytes + payload_bytes;

            var header: [flush_header_bytes]u8 = @splat(0);
            @memcpy(header[0..4], &flush_magic);
            std.mem.writeInt(u16, header[4..6], flush_version, .little);
            std.mem.writeInt(u16, header[6..8], @intCast(encoded_entry_bytes), .little);
            std.mem.writeInt(u32, header[8..12], @intCast(count_to_write), .little);
            std.mem.writeInt(u32, header[12..16], self.dropped_count, .little);
            std.mem.writeInt(u32, header[16..20], self.next_seq, .little);
            std.mem.writeInt(u32, header[20..24], @intCast(payload_bytes), .little);

            var hasher = std.hash.Crc32.init();
            hasher.update(header[0..24]);
            for (0..count_to_write) |i| {
                var enc: [encoded_entry_bytes]u8 = undefined;
                self.getChronological(start_idx + i).?.encode(&enc);
                hasher.update(&enc);
            }
            const crc = hasher.final();
            std.mem.writeInt(u32, header[24..28], crc, .little);

            if (sink.eraseFn) |erase_fn| {
                if (!erase_fn(sink.ctx, base_offset, total_bytes)) return error.EraseFailed;
            }
            if (!sink.writeFn(sink.ctx, base_offset, &header)) return error.WriteFailed;

            var cursor: u32 = base_offset + @as(u32, @intCast(flush_header_bytes));
            for (0..count_to_write) |i| {
                var enc: [encoded_entry_bytes]u8 = undefined;
                self.getChronological(start_idx + i).?.encode(&enc);
                if (!sink.writeFn(sink.ctx, cursor, &enc)) return error.WriteFailed;
                cursor += @intCast(encoded_entry_bytes);
            }

            return .{
                .entries_written = @intCast(count_to_write),
                .bytes_written = total_bytes,
                .crc32 = crc,
            };
        }
    };
}

pub const DefaultRingLog = RingLog(64);

pub fn parseFlushed(bytes: []const u8, out_entries: []Entry) ParseError!FlushedSummary {
    if (bytes.len < flush_header_bytes) return error.Truncated;
    if (!std.mem.eql(u8, bytes[0..4], &flush_magic)) return error.InvalidMagic;
    const ver = std.mem.readInt(u16, bytes[4..6], .little);
    if (ver != flush_version) return error.UnsupportedVersion;
    const rec_size = std.mem.readInt(u16, bytes[6..8], .little);
    if (rec_size != encoded_entry_bytes) return error.InvalidEntry;

    const entry_count = std.mem.readInt(u32, bytes[8..12], .little);
    const dropped_count = std.mem.readInt(u32, bytes[12..16], .little);
    const next_seq = std.mem.readInt(u32, bytes[16..20], .little);
    const payload_bytes = std.mem.readInt(u32, bytes[20..24], .little);
    const stored_crc = std.mem.readInt(u32, bytes[24..28], .little);

    const expected_payload: usize = std.math.mul(usize, entry_count, encoded_entry_bytes) catch return error.InvalidEntry;
    if (payload_bytes != expected_payload) return error.InvalidEntry;
    if (bytes.len < flush_header_bytes or bytes.len - flush_header_bytes < expected_payload) return error.Truncated;

    var hasher = std.hash.Crc32.init();
    hasher.update(bytes[0..24]);
    hasher.update(bytes[flush_header_bytes .. flush_header_bytes + expected_payload]);
    if (hasher.final() != stored_crc) return error.ChecksumMismatch;

    const to_decode = @min(@as(usize, entry_count), out_entries.len);
    for (0..to_decode) |i| {
        const off = flush_header_bytes + i * encoded_entry_bytes;
        const ptr: *const [encoded_entry_bytes]u8 = @ptrCast(bytes[off .. off + encoded_entry_bytes].ptr);
        out_entries[i] = try Entry.decode(ptr);
    }

    return .{
        .total_entries = entry_count,
        .decoded_entries = to_decode,
        .dropped_count = dropped_count,
        .next_seq = next_seq,
        .crc32 = stored_crc,
    };
}

const MemFlash = struct {
    buf: [4096]u8 = @splat(0xFF),
    erased: bool = false,
    fail_write_after: ?usize = null,
    writes: usize = 0,

    fn erase(ctx: ?*anyopaque, offset: u32, len: usize) bool {
        const self: *MemFlash = @ptrCast(@alignCast(ctx.?));
        if (offset + len > self.buf.len) return false;
        @memset(self.buf[offset .. offset + len], 0xFF);
        self.erased = true;
        return true;
    }

    fn write(ctx: ?*anyopaque, offset: u32, data: []const u8) bool {
        const self: *MemFlash = @ptrCast(@alignCast(ctx.?));
        if (self.fail_write_after) |lim| {
            if (self.writes >= lim) return false;
        }
        if (offset + data.len > self.buf.len) return false;
        @memcpy(self.buf[offset .. offset + data.len], data);
        self.writes += 1;
        return true;
    }

    fn sink(self: *MemFlash) FlashSink {
        return .{ .ctx = self, .eraseFn = erase, .writeFn = write };
    }
};

test "per-subsystem log levels override global filter" {
    var logger = RingLog(8).init(.warn);
    try std.testing.expect(!logger.log(100, .info, .net, 1, "ignored"));
    try std.testing.expect(logger.log(200, .warn, .net, 1, "kept warn"));

    logger.setSubsystemLevel(.net, .debug);
    logger.setSubsystemLevel(.usb, .off);

    try std.testing.expect(logger.log(300, .debug, .net, 2, "net dbg"));
    try std.testing.expect(!logger.log(400, .trace, .net, 2, "net trc"));
    try std.testing.expect(!logger.log(500, .err, .usb, 3, "usb muted"));

    try std.testing.expectEqual(@as(usize, 2), logger.stats().count);
    try std.testing.expectEqualStrings("kept warn", logger.getChronological(0).?.message());
    try std.testing.expectEqualStrings("net dbg", logger.getChronological(1).?.message());
}

test "ring buffer wraps chronologically and counts drops" {
    var logger = RingLog(4).init(.trace);
    for (0..7) |i| {
        try std.testing.expect(logger.logFmt(@as(u64, i) * 1000, .info, .kernel, @intCast(i), "msg-{d}", .{i}));
    }
    const st = logger.stats();
    try std.testing.expectEqual(@as(usize, 4), st.count);
    try std.testing.expectEqual(@as(u32, 3), st.dropped_count);
    try std.testing.expectEqualStrings("msg-3", logger.getChronological(0).?.message());
    try std.testing.expectEqualStrings("msg-6", logger.getChronological(3).?.message());
    try std.testing.expectEqual(@as(u32, 4), logger.getChronological(0).?.seq);
    try std.testing.expectEqual(@as(u32, 7), logger.getChronological(3).?.seq);
}

test "panic flash flush round-trip and CRC corruption detection" {
    var logger = RingLog(8).init(.debug);
    _ = logger.log(1_000_050, .info, .sched, 1, "boot complete");
    _ = logger.log(2_500_000, .err, .mem, 4, "hard fault imminent");

    var flash = MemFlash{};
    const res = try logger.panicFlush(flash.sink(), 64, 1024);
    try std.testing.expect(flash.erased);
    try std.testing.expectEqual(@as(u32, 2), res.entries_written);

    var decoded: [8]Entry = undefined;
    const summary = try parseFlushed(flash.buf[64 .. 64 + res.bytes_written], &decoded);
    try std.testing.expectEqual(@as(u32, 2), summary.total_entries);
    try std.testing.expectEqual(@as(usize, 2), summary.decoded_entries);
    try std.testing.expectEqualStrings("boot complete", decoded[0].message());
    try std.testing.expectEqualStrings("hard fault imminent", decoded[1].message());

    var line_buf: [192]u8 = undefined;
    const formatted = decoded[0].formatLine(&line_buf);
    try std.testing.expect(std.mem.indexOf(u8, formatted, "[INFO]") != null);
    try std.testing.expect(std.mem.indexOf(u8, formatted, "boot complete") != null);

    flash.buf[64 + flush_header_bytes + 5] ^= 0x01;
    try std.testing.expectError(error.ChecksumMismatch, parseFlushed(flash.buf[64 .. 64 + res.bytes_written], &decoded));
}

test "inline ring_log wraparound keeps newest records and tracks drops" {
    var logger = RingLog(4).init(.info);
    for (0..6) |i| {
        const msg = switch (i) {
            0 => "m0",
            1 => "m1",
            2 => "m2",
            3 => "m3",
            4 => "m4",
            else => "m5",
        };
        _ = logger.log(@as(u64, i) * 1000, .info, .sched, 1, msg);
    }
    var out: [4]Entry = undefined;
    const count = logger.copyRange(0, &out);
    try std.testing.expectEqual(@as(usize, 4), count);
    try std.testing.expectEqualStrings("m2", out[0].message());
    try std.testing.expectEqualStrings("m5", out[3].message());
}
