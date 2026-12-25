//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Length-prefixed pipe IPC between the `ra8_eil` Supervisor and persistent
//! OS worker processes (`ra8_eil --worker`), reusing `fw_rpc.frame` framing.

const std = @import("std");
const fw_rpc = @import("fw_rpc");

pub const max_frame_payload: usize = 4 * 1024 * 1024;

pub const MsgKind = enum(u16) {
    run_case = 1,
    progress = 2,
    case_result = 3,
    shutdown = 4,
};

pub const Verdict = enum(u8) {
    pass = 0,
    fail = 1,
    skip = 2,
    timeout = 3,
    crash = 4,
    flake = 5,

    pub fn name(self: Verdict) []const u8 {
        return switch (self) {
            .pass => "PASS",
            .fail => "FAIL",
            .skip => "SKIP",
            .timeout => "TIMEOUT",
            .crash => "CRASH",
            .flake => "FLAKE",
        };
    }

    pub fn isFailure(self: Verdict) bool {
        return switch (self) {
            .pass, .skip => false,
            .fail, .timeout, .crash, .flake => true,
        };
    }
};

pub const ProgressMsg = struct {
    case_index: u32,
    retired_instructions: u64,
    virtual_ns: u64,
};

pub const WorkerResponse = struct {
    case_index: u32,
    verdict: Verdict,
    failure_class: []const u8 = "",
    detail: []const u8 = "",
    duration_ms: u64 = 0,
    virtual_ns: u64 = 0,
    retired_instructions: u64 = 0,
    fault_scenarios_run: u32 = 0,
    fault_scenarios_passed: u32 = 0,
    bundle_path: []const u8 = "",
};

/// Encode a raw payload behind a `fw_rpc.frame.Header` and write it atomically
/// to a streaming writer (pipe).
pub fn writeFrameRaw(writer: *std.Io.Writer, kind: MsgKind, payload: []const u8) !void {
    if (payload.len > max_frame_payload) return error.Oversize;
    var hdr_buf: [fw_rpc.frame.Header.bytes]u8 = undefined;
    const hdr: fw_rpc.frame.Header = .{
        .length = @intCast(payload.len),
        .kind = @backingInt(kind),
    };
    hdr.write(&hdr_buf);
    try writer.writeAll(&hdr_buf);
    if (payload.len > 0) try writer.writeAll(payload);
    try writer.flush();
}

/// Encode a `fw_rpc.codec`-serializable struct using `fw_rpc.frame.encode`.
pub fn writeFrameStruct(comptime T: type, writer: *std.Io.Writer, kind: MsgKind, value: T) !void {
    var buf: [fw_rpc.frame.maxSize(T)]u8 = undefined;
    const encoded = try fw_rpc.frame.encode(T, @backingInt(kind), value, &buf);
    try writer.writeAll(encoded);
    try writer.flush();
}

pub const OwnedFrame = struct {
    kind: MsgKind,
    payload: []u8,

    pub fn deinit(self: OwnedFrame, alloc: std.mem.Allocator) void {
        alloc.free(self.payload);
    }
};

/// Read one `fw_rpc.frame`-delimited message from a pipe reader. Returns `null`
/// on clean EOF before a header starts.
pub fn readFrame(alloc: std.mem.Allocator, reader: *std.Io.Reader) !?OwnedFrame {
    var hdr_buf: [fw_rpc.frame.Header.bytes]u8 = undefined;
    var filled: usize = 0;
    while (filled < hdr_buf.len) {
        const n = reader.readSliceShort(hdr_buf[filled..]) catch |err| return err;
        if (n == 0) {
            if (filled == 0) return null;
            return error.Truncated;
        }
        filled += n;
    }

    const hdr = fw_rpc.frame.Header.read(&hdr_buf);
    if (hdr.length > max_frame_payload) return error.Oversize;
    const kind = std.enums.fromInt(MsgKind, hdr.kind) orelse return error.UnknownFrameKind;

    const payload = try alloc.alloc(u8, hdr.length);
    errdefer alloc.free(payload);

    var pfilled: usize = 0;
    while (pfilled < payload.len) {
        const n = reader.readSliceShort(payload[pfilled..]) catch |err| return err;
        if (n == 0) return error.Truncated;
        pfilled += n;
    }

    return .{ .kind = kind, .payload = payload };
}

pub fn decodeProgress(payload: []const u8) !ProgressMsg {
    return fw_rpc.codec.decode(ProgressMsg, payload);
}

pub fn encodeResponseJson(alloc: std.mem.Allocator, resp: WorkerResponse) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    try std.json.Stringify.value(resp, .{}, &aw.writer);
    return aw.toOwnedSlice();
}

pub fn decodeResponseJson(arena: std.mem.Allocator, payload: []const u8) !WorkerResponse {
    const parsed = try std.json.parseFromSlice(WorkerResponse, arena, payload, .{ .ignore_unknown_fields = true });
    return parsed.value;
}
