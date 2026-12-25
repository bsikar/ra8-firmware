//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic firmware-image fingerprints and the CLI's testable core.

const std = @import("std");

/// The FNV-1a 64-bit offset basis.
pub const fnv_offset_basis: u64 = 0xcbf2_9ce4_8422_2325;
/// The FNV-1a 64-bit prime.
pub const fnv_prime: u64 = 0x0000_0100_0000_01b3;

/// Stable summary of one firmware image.
pub const Fingerprint = struct {
    /// Number of bytes in the image.
    bytes: usize,
    /// FNV-1a 64-bit digest of the complete image.
    fnv1a64: u64,
};

/// Compute a deterministic, dependency-free fingerprint over `image`.
pub fn fingerprint(image: []const u8) Fingerprint {
    var digest: u64 = fnv_offset_basis;
    for (image) |byte| {
        digest ^= @as(u64, byte);
        digest *%= fnv_prime;
    }
    return .{
        .bytes = image.len,
        .fnv1a64 = digest,
    };
}

/// Format an I/O error into a stable human-readable diagnostic fragment.
pub fn errorDescription(err: anyerror) []const u8 {
    return switch (err) {
        error.FileNotFound => "No such file or directory",
        error.AccessDenied => "denied",
        error.IsDir => "Is a directory",
        error.NotDir => "Not a directory",
        error.NameTooLong => "File name too long",
        error.OutOfMemory => "out of memory",
        else => @errorName(err),
    };
}

/// Execute the CLI with injectable file and output operations.
///
/// `args` contains only the command-line arguments after `argv[0]`.
/// `reader_ctx` must expose `fn readFile(self, path: []const u8) anyerror![]const u8`.
/// Returns process exit code `0` on success or `2` on usage / I/O failure.
pub fn run(
    args: []const []const u8,
    reader_ctx: anytype,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) u8 {
    if (args.len != 1) {
        stderr.writeAll("usage: firmware_fingerprint <firmware-image>\n") catch {};
        return 2;
    }
    const path = args[0];

    const image = reader_ctx.readFile(path) catch |err| {
        stderr.print("firmware_fingerprint: {s}: {s}\n", .{ path, errorDescription(err) }) catch {};
        return 2;
    };

    const result = fingerprint(image);
    writeOutput(stdout, result) catch {
        stderr.writeAll("firmware_fingerprint: failed to write output\n") catch {};
        return 2;
    };
    return 0;
}

fn writeOutput(stdout: *std.Io.Writer, result: Fingerprint) std.Io.Writer.Error!void {
    try stdout.print("bytes={d}\nfnv1a64={x:0>16}\n", .{ result.bytes, result.fnv1a64 });
    try stdout.flush();
}

test "fingerprint computes FNV-1a 64-bit vectors and maps error descriptions" {
    const testing = std.testing;
    const empty = fingerprint("");
    try testing.expectEqual(@as(usize, 0), empty.bytes);
    try testing.expectEqual(fnv_offset_basis, empty.fnv1a64);
    const hello = fingerprint("hello");
    try testing.expectEqual(@as(usize, 5), hello.bytes);
    try testing.expectEqual(@as(u64, 0xa430_d846_80aa_bd0b), hello.fnv1a64);
    try testing.expectEqualStrings("No such file or directory", errorDescription(error.FileNotFound));
    try testing.expectEqualStrings("Is a directory", errorDescription(error.IsDir));
    try testing.expectEqualStrings("out of memory", errorDescription(error.OutOfMemory));
}

test "firmware_fingerprint run handles usage error, read failure, and valid image" {
    const testing = std.testing;
    const FakeReader = struct {
        payload: ?[]const u8 = null,
        pub fn readFile(self: @This(), _: []const u8) anyerror![]const u8 {
            return self.payload orelse error.FileNotFound;
        }
    };
    var out_buf: [128]u8 = undefined;
    var err_buf: [128]u8 = undefined;
    var out_w = std.Io.Writer.fixed(&out_buf);
    var err_w = std.Io.Writer.fixed(&err_buf);
    try testing.expectEqual(@as(u8, 2), run(&.{}, FakeReader{}, &out_w, &err_w));
    try testing.expect(std.mem.indexOf(u8, err_w.buffered(), "usage:") != null);

    out_w = std.Io.Writer.fixed(&out_buf);
    err_w = std.Io.Writer.fixed(&err_buf);
    try testing.expectEqual(@as(u8, 2), run(&.{"missing.bin"}, FakeReader{}, &out_w, &err_w));
    try testing.expect(std.mem.indexOf(u8, err_w.buffered(), "No such file or directory") != null);

    out_w = std.Io.Writer.fixed(&out_buf);
    err_w = std.Io.Writer.fixed(&err_buf);
    try testing.expectEqual(@as(u8, 0), run(&.{"ok.bin"}, FakeReader{ .payload = "hello" }, &out_w, &err_w));
    try testing.expectEqualStrings("bytes=5\nfnv1a64=a430d84680aabd0b\n", out_w.buffered());
}
