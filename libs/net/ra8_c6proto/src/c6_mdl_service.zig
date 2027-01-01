//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP32-C6 `mdl_service` HTTPS/chunked artifact transfer client and OTA rollback
//! confirmation state machine (`RA8FW-A-45` / `RA8FW-2476`).
//! Bridges RA8 host requests to C6 HTTPS chunk streaming with SHA-256 integrity
//! verification and explicit `esp_ota_mark_app_valid_cancel_rollback()` confirmation.

const std = @import("std");

pub const max_url_bytes: usize = 256;
pub const max_chunk_bytes: usize = 1024;

pub const Opcode = enum(u8) {
    mdl_open = 0x40,
    mdl_read_chunk = 0x41,
    mdl_close = 0x42,
    ota_confirm_valid = 0x50,
    ota_mark_invalid_rollback = 0x51,
    ota_get_state = 0x52,
};

pub const OtaRollbackState = enum(u8) {
    unknown = 0,
    pending_verify = 1,
    valid_confirmed = 2,
    invalid_aborted = 3,
};

pub const Error = error{
    InvalidArg,
    InvalidState,
    ChecksumMismatch,
    TransportError,
};

pub const ServiceOps = struct {
    send_rpc: *const fn (op: Opcode, req: []const u8, resp_out: []u8) ?usize,
};

/// Client state for streaming an HTTPS model/firmware artifact via C6 `mdl_service`.
pub const MdlTransfer = struct {
    active: bool = false,
    bytes_received: u64 = 0,
    expected_total: u64 = 0,
    sha256: std.crypto.hash.sha2.Sha256 = std.crypto.hash.sha2.Sha256.init(.{}),

    pub fn open(self: *MdlTransfer, ops: ServiceOps, url: []const u8, resume_offset: u64) Error!void {
        if (url.len == 0 or url.len > max_url_bytes) return error.InvalidArg;
        if (self.active) return error.InvalidState;
        var req: [8 + max_url_bytes]u8 = undefined;
        std.mem.writeInt(u64, req[0..8], resume_offset, .little);
        @memcpy(req[8 .. 8 + url.len], url);
        var resp: [16]u8 = undefined;
        const rlen = ops.send_rpc(.mdl_open, req[0 .. 8 + url.len], &resp) orelse return error.TransportError;
        if (rlen < 8) return error.TransportError;
        self.expected_total = std.mem.readInt(u64, resp[0..8], .little);
        self.bytes_received = resume_offset;
        self.sha256 = std.crypto.hash.sha2.Sha256.init(.{});
        self.active = true;
    }

    pub fn readChunk(self: *MdlTransfer, ops: ServiceOps, dst: []u8) Error!usize {
        if (!self.active) return error.InvalidState;
        if (dst.len == 0) return error.InvalidArg;
        const req_max: u16 = @intCast(@min(dst.len, max_chunk_bytes));
        var req: [2]u8 = undefined;
        std.mem.writeInt(u16, &req, req_max, .little);
        const n = ops.send_rpc(.mdl_read_chunk, &req, dst[0..req_max]) orelse return error.TransportError;
        if (n > 0) {
            self.sha256.update(dst[0..n]);
            self.bytes_received += n;
        }
        return n;
    }

    pub fn finishAndVerify(self: *MdlTransfer, ops: ServiceOps, expected_sha256: [32]u8) Error!void {
        if (!self.active) return error.InvalidState;
        var resp: [4]u8 = undefined;
        _ = ops.send_rpc(.mdl_close, &.{}, &resp);
        self.active = false;
        var digest: [32]u8 = undefined;
        self.sha256.final(&digest);
        if (!std.mem.eql(u8, &digest, &expected_sha256)) return error.ChecksumMismatch;
    }
};

/// Query and confirm C6 running OTA image (`esp_ota_mark_app_valid_cancel_rollback`, `RA8FW-2476`).
pub fn confirmOtaAppValid(ops: ServiceOps) Error!OtaRollbackState {
    var resp: [4]u8 = undefined;
    const n = ops.send_rpc(.ota_confirm_valid, &.{}, &resp) orelse return error.TransportError;
    if (n < 1) return error.TransportError;
    return switch (resp[0]) {
        @backingInt(OtaRollbackState.valid_confirmed) => .valid_confirmed,
        @backingInt(OtaRollbackState.pending_verify) => .pending_verify,
        @backingInt(OtaRollbackState.invalid_aborted) => .invalid_aborted,
        else => .unknown,
    };
}

/// Request C6 rollback to previous known-good OTA slot if post-boot health checks fail.
pub fn requestOtaRollback(ops: ServiceOps) Error!void {
    var resp: [4]u8 = undefined;
    const n = ops.send_rpc(.ota_mark_invalid_rollback, &.{}, &resp) orelse return error.TransportError;
    if (n < 1 or resp[0] != 0) return error.TransportError;
}

test "RA8FW-2476: mdl_service HTTPS chunk transfer with SHA-256 verification and OTA rollback confirm" {
    const payload = "model-weights-v1.0-ra8p1";
    var expected_hash: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(payload, &expected_hash, .{});

    const Mock = struct {
        var offset: usize = 0;
        var confirmed: bool = false;
        var rolled_back: bool = false;
        fn sendRpc(op: Opcode, _: []const u8, resp: []u8) ?usize {
            switch (op) {
                .mdl_open => {
                    offset = 0;
                    std.mem.writeInt(u64, resp[0..8], payload.len, .little);
                    return 8;
                },
                .mdl_read_chunk => {
                    if (offset >= payload.len) return 0;
                    const n = @min(resp.len, payload.len - offset);
                    @memcpy(resp[0..n], payload[offset .. offset + n]);
                    offset += n;
                    return n;
                },
                .mdl_close => {
                    resp[0] = 0;
                    return 1;
                },
                .ota_confirm_valid => {
                    confirmed = true;
                    resp[0] = @backingInt(OtaRollbackState.valid_confirmed);
                    return 1;
                },
                .ota_mark_invalid_rollback => {
                    rolled_back = true;
                    resp[0] = 0;
                    return 1;
                },
                .ota_get_state => {
                    resp[0] = @backingInt(OtaRollbackState.pending_verify);
                    return 1;
                },
            }
        }
    };

    const ops = ServiceOps{ .send_rpc = Mock.sendRpc };
    var xfer = MdlTransfer{};
    try xfer.open(ops, "https://models.locked.cv/v1/demo.vela", 0);
    var buf: [8]u8 = undefined;
    var total: usize = 0;
    while (true) {
        const n = try xfer.readChunk(ops, &buf);
        if (n == 0) break;
        total += n;
    }
    try std.testing.expectEqual(payload.len, total);
    try xfer.finishAndVerify(ops, expected_hash);

    try std.testing.expectEqual(OtaRollbackState.valid_confirmed, try confirmOtaAppValid(ops));
    try std.testing.expect(Mock.confirmed);
    try requestOtaRollback(ops);
    try std.testing.expect(Mock.rolled_back);
}
