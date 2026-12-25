//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pluggable zero-heap service vtable and DTO types for the interactive
//! diagnostics shell (`RA8FW-1812`).

const std = @import("std");
const fw_log = @import("fw_log");

pub const max_name_len: usize = 24;
pub const max_path_entry_len: usize = 48;
pub const max_msg_len: usize = fw_log.ring_log.max_msg_len;

pub const ServiceError = error{
    NotFound,
    NotADirectory,
    IsADirectory,
    IoError,
    Timeout,
    PermissionDenied,
    InvalidArgument,
    Unsupported,
};

pub const Output = struct {
    ctx: ?*anyopaque = null,
    writeFn: *const fn (ctx: ?*anyopaque, data: []const u8) usize,

    pub fn writeAll(self: *const Output, data: []const u8) void {
        var off: usize = 0;
        while (off < data.len) {
            const n = self.writeFn(self.ctx, data[off..]);
            if (n == 0) break;
            off += @min(n, data.len - off);
        }
    }

    pub fn writeByte(self: *const Output, b: u8) void {
        const one = [_]u8{b};
        self.writeAll(&one);
    }

    pub fn print(self: *const Output, comptime fmt: []const u8, args: anytype) void {
        var buf: [256]u8 = @splat(0);
        var w = std.Io.Writer.fixed(&buf);
        w.print(fmt, args) catch {};
        self.writeAll(w.buffered());
    }
};

pub fn FixedBufferOutput(comptime capacity: usize) type {
    return struct {
        const Self = @This();

        buf: [capacity]u8 = @splat(0),
        len: usize = 0,
        truncated: bool = false,

        pub fn writeFn(ctx: ?*anyopaque, data: []const u8) usize {
            const raw = ctx orelse return 0;
            const self: *Self = @ptrCast(@alignCast(raw));
            const avail = capacity - self.len;
            const n: usize = @min(avail, data.len);
            if (n > 0) {
                @memcpy(self.buf[self.len .. self.len + n], data[0..n]);
                self.len += n;
            }
            if (n < data.len) self.truncated = true;
            return data.len;
        }

        pub fn output(self: *Self) Output {
            return .{ .ctx = self, .writeFn = writeFn };
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.buf[0..self.len];
        }

        pub fn reset(self: *Self) void {
            self.len = 0;
            self.truncated = false;
        }
    };
}

pub const TaskState = enum(u8) {
    running = 0,
    ready = 1,
    blocked = 2,
    suspended = 3,
    terminated = 4,

    pub fn label(self: TaskState) []const u8 {
        return switch (self) {
            .running => "RUN ",
            .ready => "RDY ",
            .blocked => "BLK ",
            .suspended => "SUSP",
            .terminated => "TERM",
        };
    }
};

pub const TaskInfo = struct {
    id: u16 = 0,
    name_len: u8 = 0,
    name_buf: [max_name_len]u8 = @splat(0),
    state: TaskState = .ready,
    priority: u8 = 0,
    stack_used: u32 = 0,
    stack_size: u32 = 0,
    cpu_ticks: u64 = 0,
    /// CPU utilization in 0.1% increments (0..1000).
    cpu_permille: u16 = 0,

    pub fn initName(name_str: []const u8) [max_name_len]u8 {
        var out: [max_name_len]u8 = @splat(0);
        const n: usize = @min(name_str.len, max_name_len);
        @memcpy(out[0..n], name_str[0..n]);
        return out;
    }

    pub fn name(self: *const TaskInfo) []const u8 {
        const n: usize = @min(@as(usize, self.name_len), max_name_len);
        return self.name_buf[0..n];
    }
};

pub const MemStats = struct {
    sram_total: u32 = 0,
    sram_used: u32 = 0,
    sram_free: u32 = 0,
    sram_peak: u32 = 0,
    pool_total: u32 = 0,
    pool_used: u32 = 0,
    heap_bytes: u32 = 0,
};

pub const FsStat = struct {
    mount_len: u8 = 0,
    mount_buf: [max_name_len]u8 = @splat(0),
    fs_type_len: u8 = 0,
    fs_type_buf: [12]u8 = @splat(0),
    total_bytes: u64 = 0,
    used_bytes: u64 = 0,
    free_bytes: u64 = 0,
    block_size: u32 = 0,

    pub fn mount(self: *const FsStat) []const u8 {
        const n: usize = @min(@as(usize, self.mount_len), max_name_len);
        return self.mount_buf[0..n];
    }

    pub fn fsType(self: *const FsStat) []const u8 {
        const n: usize = @min(@as(usize, self.fs_type_len), 12);
        return self.fs_type_buf[0..n];
    }
};

pub const DirEntry = struct {
    name_len: u8 = 0,
    name_buf: [max_path_entry_len]u8 = @splat(0),
    is_dir: bool = false,
    size: u64 = 0,

    pub fn name(self: *const DirEntry) []const u8 {
        const n: usize = @min(@as(usize, self.name_len), max_path_entry_len);
        return self.name_buf[0..n];
    }
};

pub const PingResult = struct {
    reachable: bool = false,
    rtt_us: u32 = 0,
    ttl: u8 = 0,
    seq: u16 = 0,
};

pub const SocketProto = enum(u8) {
    tcp = 0,
    udp = 1,

    pub fn label(self: SocketProto) []const u8 {
        return switch (self) {
            .tcp => "TCP",
            .udp => "UDP",
        };
    }
};

pub const SocketInfo = struct {
    proto: SocketProto = .tcp,
    local_ip: [4]u8 = .{ 0, 0, 0, 0 },
    local_port: u16 = 0,
    remote_ip: [4]u8 = .{ 0, 0, 0, 0 },
    remote_port: u16 = 0,
    state_len: u8 = 0,
    state_buf: [16]u8 = @splat(0),

    pub fn state(self: *const SocketInfo) []const u8 {
        const n: usize = @min(@as(usize, self.state_len), 16);
        return self.state_buf[0..n];
    }
};

pub const DmesgEntry = struct {
    seq: u32 = 0,
    timestamp_us: u64 = 0,
    level: fw_log.ring_log.Level = .info,
    subsys_len: u8 = 0,
    subsys_buf: [12]u8 = @splat(0),
    task_id: u16 = 0,
    msg_len: u8 = 0,
    msg_buf: [max_msg_len]u8 = @splat(0),

    pub fn subsys(self: *const DmesgEntry) []const u8 {
        const n: usize = @min(@as(usize, self.subsys_len), 12);
        return self.subsys_buf[0..n];
    }

    pub fn message(self: *const DmesgEntry) []const u8 {
        const n: usize = @min(@as(usize, self.msg_len), max_msg_len);
        return self.msg_buf[0..n];
    }

    pub fn fromRingEntry(src: *const fw_log.ring_log.Entry) DmesgEntry {
        const sub = src.subsystem.name();
        const sn: usize = @min(sub.len, 12);
        const msg = src.message();
        const mn: usize = @min(msg.len, max_msg_len);
        var out = DmesgEntry{
            .seq = src.seq,
            .timestamp_us = src.timestamp_us,
            .level = src.level,
            .subsys_len = @intCast(sn),
            .task_id = src.task_id,
            .msg_len = @intCast(mn),
        };
        @memcpy(out.subsys_buf[0..sn], sub[0..sn]);
        @memcpy(out.msg_buf[0..mn], msg[0..mn]);
        return out;
    }
};

pub const RebootMode = enum(u8) {
    normal = 0,
    bootloader = 1,
    safe_mode = 2,

    pub fn label(self: RebootMode) []const u8 {
        return switch (self) {
            .normal => "normal",
            .bootloader => "bootloader",
            .safe_mode => "safe_mode",
        };
    }
};

pub const Services = struct {
    ctx: ?*anyopaque = null,
    listTasksFn: ?*const fn (ctx: ?*anyopaque, out: []TaskInfo) usize = null,
    memStatsFn: ?*const fn (ctx: ?*anyopaque) MemStats = null,
    listMountsFn: ?*const fn (ctx: ?*anyopaque, out: []FsStat) usize = null,
    listDirFn: ?*const fn (ctx: ?*anyopaque, path: []const u8, out: []DirEntry) ServiceError!usize = null,
    readFileFn: ?*const fn (ctx: ?*anyopaque, path: []const u8, offset: u64, out: []u8) ServiceError!usize = null,
    pingFn: ?*const fn (ctx: ?*anyopaque, ip: [4]u8, seq: u16, timeout_ms: u32) ServiceError!PingResult = null,
    listSocketsFn: ?*const fn (ctx: ?*anyopaque, out: []SocketInfo) usize = null,
    dmesgCtx: ?*anyopaque = null,
    readDmesgFn: ?*const fn (ctx: ?*anyopaque, offset: usize, out: []DmesgEntry) usize = null,
    rebootFn: ?*const fn (ctx: ?*anyopaque, mode: RebootMode) ServiceError!void = null,
};

pub fn ringLogDmesgCallback(comptime RingLogType: type) *const fn (?*anyopaque, usize, []DmesgEntry) usize {
    return struct {
        fn call(ctx: ?*anyopaque, offset: usize, out: []DmesgEntry) usize {
            const logger: *const RingLogType = @ptrCast(@alignCast(ctx orelse return 0));
            const total = logger.stats().count;
            if (offset >= total) return 0;
            const n: usize = @min(total - offset, out.len);
            var written: usize = 0;
            for (0..n) |i| {
                const entry = logger.getChronological(offset + i) orelse break;
                out[written] = DmesgEntry.fromRingEntry(entry);
                written += 1;
            }
            return written;
        }
    }.call;
}

test "FixedBufferOutput captures formatted output without heap" {
    var cap = FixedBufferOutput(64){};
    const out = cap.output();
    out.print("hello {s} {d}", .{ "ra8", 42 });
    try std.testing.expectEqualStrings("hello ra8 42", cap.slice());
    try std.testing.expect(!cap.truncated);
    try std.testing.expectEqual(@as(usize, 0), FixedBufferOutput(64).writeFn(null, "ignored"));
}

test "ringLogDmesgCallback adapts fw_log RingLog entries" {
    var logger = fw_log.RingLog(8).init(.debug);
    _ = logger.log(1234, .warn, .power, 2, "entering light sleep");
    const cb = ringLogDmesgCallback(fw_log.RingLog(8));
    var out: [4]DmesgEntry = undefined;
    const n = cb(&logger, 0, &out);
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqualStrings("power", out[0].subsys());
    try std.testing.expectEqualStrings("entering light sleep", out[0].message());
}
