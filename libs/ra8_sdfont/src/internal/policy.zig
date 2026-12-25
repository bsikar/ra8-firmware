//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! What the font store decides: which name to open, whether a missing file may
//! be self-provisioned from the baked-in blob, and whether what came back off
//! the card is long enough to be a font.
//!
//! The filesystem is an injected seam, so every decision here runs on the host
//! against a fake volume. No externs and no exported symbols.

const shared = @import("root.zig");
const abi_types = @import("abi_types.zig");

const err = shared.err;
const limits = shared.limits;

/// Opaque `ra8_fs_file_t*`.
pub const File = *anyopaque;

/// Where the bytes that were handed back came from.
const Source = abi_types.Source;

/// The filesystem operations the policy needs, as a runtime seam.
///
/// Paths stay NUL-terminated because the real binding forwards them straight
/// into `ra8_fs_open`; this is the C membrane reaching one layer in rather
/// than a string convention of its own.
pub const Fs = struct {
    ctx: ?*anyopaque = null,
    open_read: *const fn (ctx: ?*anyopaque, name: [*:0]const u8, out_file: *?File) u16,
    write_file: *const fn (ctx: ?*anyopaque, name: [*:0]const u8, data: [*]const u8, len: u32) u16,
    read: *const fn (ctx: ?*anyopaque, file: File, buf: [*]u8, cap: u32, out_got: *u32) u16,
    close: *const fn (ctx: ?*anyopaque, file: File) u16,
};

/// The blob a caller may offer for self-provisioning. Absent is the common
/// case and means "fail if the card has no font".
pub const Blob = struct {
    data: ?[*]const u8 = null,
    len: u32 = 0,
};

/// `filename` is optional; NULL selects the default.
pub fn resolveName(filename: ?[*:0]const u8) [*:0]const u8 {
    return filename orelse shared.default_font_name.ptr;
}

/// Non-pointer argument check. The membrane does the NULL checks first, so
/// this only carries what survives them.
pub fn validateCapacity(cap: u32) u16 {
    if (cap == 0) {
        return err.invalid_arg;
    }
    return err.ok;
}

/// Open the font, writing it to the card first when it is genuinely absent
/// and the caller offered a blob.
///
/// The guards on the blob are deliberately separate single conditions: each
/// reason to skip provisioning is then covered by one test rather than by a
/// vector over a compound decision.
pub fn openOrProvision(
    fs: Fs,
    name: [*:0]const u8,
    blob: Blob,
    out_file: *?File,
    out_source: *Source,
) u16 {
    out_source.* = .card;

    const opened = fs.open_read(fs.ctx, name, out_file);
    if (opened != err.not_found) {
        return opened;
    }

    const data = blob.data orelse return opened;
    if (blob.len == 0) {
        return opened;
    }

    const written = fs.write_file(fs.ctx, name, data, blob.len);
    if (written != err.ok) {
        return written;
    }

    out_source.* = .provisioned;
    return fs.open_read(fs.ctx, name, out_file);
}

/// Read the font into caller storage and close the handle, whatever happened.
///
/// A short read is `no_data` rather than a success with a tiny length: the
/// callers feed this straight into a shaper that would fault on a stub.
pub fn readFont(fs: Fs, file: File, buf: [*]u8, cap: u32, out_len: *u32) u16 {
    var got: u32 = 0;
    const status = fs.read(fs.ctx, file, buf, cap, &got);
    _ = fs.close(fs.ctx, file);

    if (status != err.ok) {
        return status;
    }
    if (got < limits.min_font_bytes) {
        return err.no_data;
    }

    out_len.* = got;
    return err.ok;
}

const std = @import("std");

/// A volume that answers from a script, and records what it was asked to do.
const FakeVolume = struct {
    open_results: []const u16 = &.{},
    opens: u32 = 0,
    write_result: u16 = err.ok,
    writes: u32 = 0,
    last_write_len: u32 = 0,
    read_result: u16 = err.ok,
    read_bytes: u32 = 0,
    closes: u32 = 0,
    opened_names: [4][:0]const u8 = @splat(""),

    /// A non-null placeholder for `ra8_fs_file_t*`: the policy only ever
    /// passes it back down, never dereferences it.
    var file_token: u8 = 0;

    fn seam(self: *FakeVolume) Fs {
        return .{
            .ctx = self,
            .open_read = openRead,
            .write_file = writeFile,
            .read = read,
            .close = close,
        };
    }

    fn openRead(ctx: ?*anyopaque, name: [*:0]const u8, out_file: *?File) u16 {
        const raw = ctx orelse return err.null_ptr;
        const self: *FakeVolume = @ptrCast(@alignCast(raw));
        if (self.opens < self.opened_names.len) {
            self.opened_names[self.opens] = std.mem.span(name);
        }
        if (self.opens >= self.open_results.len) return err.invalid_arg;
        const status = self.open_results[self.opens];
        self.opens += 1;
        if (status == err.ok) {
            out_file.* = @ptrCast(&file_token);
        }
        return status;
    }

    fn writeFile(ctx: ?*anyopaque, name: [*:0]const u8, data: [*]const u8, len: u32) u16 {
        _ = name;
        _ = data;
        const raw = ctx orelse return err.null_ptr;
        const self: *FakeVolume = @ptrCast(@alignCast(raw));
        self.writes += 1;
        self.last_write_len = len;
        return self.write_result;
    }

    fn read(ctx: ?*anyopaque, file: File, buf: [*]u8, cap: u32, out_got: *u32) u16 {
        _ = file;
        const raw = ctx orelse return err.null_ptr;
        const self: *FakeVolume = @ptrCast(@alignCast(raw));
        const handed = @min(self.read_bytes, cap);
        @memset(buf[0..handed], 0xA5);
        out_got.* = handed;
        return self.read_result;
    }

    fn close(ctx: ?*anyopaque, file: File) u16 {
        _ = file;
        const raw = ctx orelse return err.null_ptr;
        const self: *FakeVolume = @ptrCast(@alignCast(raw));
        self.closes += 1;
        return err.ok;
    }
};

test "a NULL filename selects the default" {
    try std.testing.expectEqualStrings("FONT.OTF", std.mem.span(resolveName(null)));
}

test "a given filename is used as-is" {
    const name: [*:0]const u8 = "LITERATA.OTF";
    try std.testing.expectEqualStrings("LITERATA.OTF", std.mem.span(resolveName(name)));
}

test "zero capacity is rejected before anything touches the bus" {
    try std.testing.expectEqual(err.invalid_arg, validateCapacity(0));
    try std.testing.expectEqual(err.ok, validateCapacity(1));
}

test "a font already on the card is read without provisioning" {
    var fake: FakeVolume = .{ .open_results = &.{err.ok} };
    var file: ?File = null;
    var source: Source = .provisioned;

    const status = openOrProvision(fake.seam(), "FONT.OTF", .{}, &file, &source);

    try std.testing.expectEqual(err.ok, status);
    try std.testing.expectEqual(Source.card, source);
    try std.testing.expectEqual(@as(u32, 0), fake.writes);
    try std.testing.expect(file != null);
}

test "an absent font is written from the blob, then read back off the card" {
    var blob: [32]u8 = @splat(0x4F);
    var fake: FakeVolume = .{ .open_results = &.{ err.not_found, err.ok } };
    var file: ?File = null;
    var source: Source = .card;

    const status = openOrProvision(
        fake.seam(),
        "FONT.OTF",
        .{ .data = &blob, .len = blob.len },
        &file,
        &source,
    );

    try std.testing.expectEqual(err.ok, status);
    try std.testing.expectEqual(Source.provisioned, source);
    try std.testing.expectEqual(@as(u32, 1), fake.writes);
    try std.testing.expectEqual(@as(u32, 32), fake.last_write_len);
    // The bytes handed back are always the on-card copy, so the re-open is
    // what makes this correct rather than the write.
    try std.testing.expectEqual(@as(u32, 2), fake.opens);
}

test "no blob means a missing font stays missing" {
    var fake: FakeVolume = .{ .open_results = &.{err.not_found} };
    var file: ?File = null;
    var source: Source = .provisioned;

    const status = openOrProvision(fake.seam(), "FONT.OTF", .{}, &file, &source);

    try std.testing.expectEqual(err.not_found, status);
    try std.testing.expectEqual(Source.card, source);
    try std.testing.expectEqual(@as(u32, 0), fake.writes);
}

test "an empty blob means a missing font stays missing" {
    var blob: [4]u8 = @splat(0x4F);
    var fake: FakeVolume = .{ .open_results = &.{err.not_found} };
    var file: ?File = null;
    var source: Source = .card;

    const status = openOrProvision(
        fake.seam(),
        "FONT.OTF",
        .{ .data = &blob, .len = 0 },
        &file,
        &source,
    );

    try std.testing.expectEqual(err.not_found, status);
    try std.testing.expectEqual(@as(u32, 0), fake.writes);
}

test "an open failure other than not-found is forwarded untouched" {
    var fake: FakeVolume = .{ .open_results = &.{err.invalid_arg} };
    var file: ?File = null;
    var source: Source = .card;

    const status = openOrProvision(fake.seam(), "FONT.OTF", .{}, &file, &source);

    try std.testing.expectEqual(err.invalid_arg, status);
    try std.testing.expectEqual(@as(u32, 0), fake.writes);
}

test "a failed provisioning write is reported rather than retried" {
    var blob: [8]u8 = @splat(0x4F);
    var fake: FakeVolume = .{ .open_results = &.{err.not_found}, .write_result = err.no_data };
    var file: ?File = null;
    var source: Source = .card;

    const status = openOrProvision(
        fake.seam(),
        "FONT.OTF",
        .{ .data = &blob, .len = blob.len },
        &file,
        &source,
    );

    try std.testing.expectEqual(err.no_data, status);
    try std.testing.expectEqual(@as(u32, 1), fake.opens);
}

test "the name the caller asked for is the name that gets opened" {
    var fake: FakeVolume = .{ .open_results = &.{err.ok} };
    var file: ?File = null;
    var source: Source = .card;

    _ = openOrProvision(fake.seam(), "LITERATA.OTF", .{}, &file, &source);

    try std.testing.expectEqualStrings("LITERATA.OTF", fake.opened_names[0]);
}

test "a full-length read hands back the byte count" {
    var fake: FakeVolume = .{ .read_bytes = 4096 };
    var storage: [4096]u8 = @splat(0);
    var length: u32 = 0;

    const status = readFont(fake.seam(), @ptrCast(&FakeVolume.file_token), &storage, storage.len, &length);

    try std.testing.expectEqual(err.ok, status);
    try std.testing.expectEqual(@as(u32, 4096), length);
    try std.testing.expectEqual(@as(u32, 1), fake.closes);
}

test "a read shorter than a font header is no-data" {
    var fake: FakeVolume = .{ .read_bytes = limits.min_font_bytes - 1 };
    var storage: [64]u8 = @splat(0);
    var length: u32 = 0xDEAD;

    const status = readFont(fake.seam(), @ptrCast(&FakeVolume.file_token), &storage, storage.len, &length);

    try std.testing.expectEqual(err.no_data, status);
    try std.testing.expectEqual(@as(u32, 0xDEAD), length);
    // Still closed: a rejected font must not leak the handle.
    try std.testing.expectEqual(@as(u32, 1), fake.closes);
}

test "exactly the minimum length is accepted" {
    var fake: FakeVolume = .{ .read_bytes = limits.min_font_bytes };
    var storage: [64]u8 = @splat(0);
    var length: u32 = 0;

    const status = readFont(fake.seam(), @ptrCast(&FakeVolume.file_token), &storage, storage.len, &length);

    try std.testing.expectEqual(err.ok, status);
    try std.testing.expectEqual(limits.min_font_bytes, length);
}

test "a failed read closes the handle and forwards the failure" {
    var fake: FakeVolume = .{ .read_result = err.invalid_arg, .read_bytes = 4096 };
    var storage: [64]u8 = @splat(0);
    var length: u32 = 0;

    const status = readFont(fake.seam(), @ptrCast(&FakeVolume.file_token), &storage, storage.len, &length);

    try std.testing.expectEqual(err.invalid_arg, status);
    try std.testing.expectEqual(@as(u32, 1), fake.closes);
}

test "FakeVolume callbacks reject null ctx without optional unwrap panic" {
    var f: ?File = null;
    try std.testing.expectEqual(err.null_ptr, FakeVolume.openRead(null, "FONT.OTF", &f));
    var buf: [4]u8 = @splat(0);
    try std.testing.expectEqual(err.null_ptr, FakeVolume.writeFile(null, "FONT.OTF", &buf, 4));
    var got: u32 = 0;
    try std.testing.expectEqual(err.null_ptr, FakeVolume.read(null, @ptrCast(&buf), &buf, 4, &got));
    try std.testing.expectEqual(err.null_ptr, FakeVolume.close(null, @ptrCast(&buf)));
}
