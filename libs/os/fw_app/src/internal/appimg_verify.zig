//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `.fwapp` admission decision: parse, grant, signature, in that order.
//! Default-deny throughout. The Ed25519 primitive is not here; it arrives as
//! a `Backend` seam, which is what lets the policy be proven off target while
//! the primitive is proven where it lives.
//!
//! The backend is trusted for exactly one thing: success means the signature
//! verified. Every other answer, recognised or not, is a refusal, so there is
//! no path on which an unrecognised backend verdict becomes an admission.

const std = @import("std");
const appimg = @import("appimg.zig");

/// The container format this gate admits. Re-exported so a consumer
/// reaches the header and span types through the gate it is already
/// importing, rather than binding `appimg.zig` a second time.
pub const image = appimg;

/// Ed25519 public-key length, bytes.
pub const pubkey_bytes: usize = 32;

/// Why an image was refused admission.
pub const Error = appimg.Error || error{
    /// The app declares a capability the host withheld.
    AccessDenied,
    /// The image carries no signature, or the signature did not verify.
    BadSignature,
};

/// The signed material, in signing order.
///
/// Two runs rather than one buffer: the signature covers the header up to the
/// signature field and then the payload, and those are not contiguous. Slices
/// carry the lengths, so a caller cannot pair one run's pointer with another's
/// length.
pub const Message = struct {
    /// Header prefix, up to where the signature field begins.
    head: []const u8,
    /// The module payload that follows the header.
    tail: []const u8,
};

/// Verdict a verify backend may return.
///
/// Three outcomes, not an open integer: `unsupported` is the one refusal the
/// gate reports verbatim, because a platform with no Ed25519 at all is a
/// different fact from an image that failed to verify.
pub const Verdict = enum {
    /// The signature is cryptographically valid under the pinned key.
    good,
    /// The signature did not verify.
    bad,
    /// This platform implements no Ed25519 verify.
    unsupported,
};

/// The Ed25519 verify seam the platform supplies.
pub const Backend = struct {
    /// Verifies `signature` over `msg.head || msg.tail` under `public_key`.
    verify: *const fn (
        ctx: ?*anyopaque,
        msg: Message,
        signature: *const [appimg.Width.signature]u8,
        public_key: *const [pubkey_bytes]u8,
    ) Verdict,
    /// Opaque backend context, handed through unchanged.
    ctx: ?*anyopaque = null,
    /// The pinned root public key.
    public_key: *const [pubkey_bytes]u8,
    /// Capability bits the host is willing to give.
    granted: u32,
};

/// Whether a signature field is the all-zero "unsigned" pattern.
///
/// An unsigned `.fwapp` is spelled by leaving the field zero, which is what a
/// builder that never ran the signer produces. Refusing it here rather than in
/// the backend keeps "unsigned modules are rejected" true even against a
/// backend that would happily verify against a zero signature.
fn signatureAbsent(signature: []const u8) bool {
    return std.mem.allEqual(u8, signature, 0);
}

/// Describe the signed material of an already-parsed image.
///
/// Exposed on its own because the signer side needs it without needing a
/// verify backend.
pub fn signedMessage(header: appimg.Header, bytes: []const u8) appimg.Error!Message {
    const head = try appimg.signedSpan(header, bytes.len);
    const tail = try appimg.payloadSpan(header, bytes.len);
    return .{
        .head = bytes[head.offset..][0..head.length],
        .tail = bytes[tail.offset..][0..tail.length],
    };
}

/// Decide whether an image may be loaded, and return the header if it may.
///
/// Ordered, and the order is the policy: the container is proven before any
/// field of it is read, the manifest is compared before a signature is spent,
/// and an unsigned image is refused without consulting the backend at all.
pub fn verify(backend: Backend, bytes: []const u8) Error!appimg.Header {
    const header = try appimg.parse(bytes);

    if (appimg.capabilitiesPermitted(header, backend.granted)) |refusal| {
        return switch (refusal) {
            .malformed_grant => appimg.Error.Validation,
            .withheld => Error.AccessDenied,
        };
    }

    if (signatureAbsent(&header.signature)) return appimg.Error.Validation;

    const msg = try signedMessage(header, bytes);

    var digest: [appimg.Width.sha256]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(msg.tail, &digest, .{});
    if (!std.crypto.timing_safe.eql([appimg.Width.sha256]u8, digest, header.payload_sha256)) {
        return Error.BadSignature;
    }

    return switch (backend.verify(backend.ctx, msg, &header.signature, backend.public_key)) {
        .good => header,
        .unsupported => appimg.Error.Unsupported,
        .bad => Error.BadSignature,
    };
}

test "the signed message is the v3 header prefix (160B) and then the payload" {
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    const msg = try gate.signedMessage(h, img);
    try std.testing.expectEqual(@as(usize, 160), msg.head.len);
    try std.testing.expectEqual(h.payloadLen(), msg.tail.len);
    try std.testing.expectEqual(img.ptr, msg.head.ptr);
    try std.testing.expectEqual(@intFromPtr(img.ptr) + header_bytes, @intFromPtr(msg.tail.ptr));
}

const gate = @This();
const header_bytes = @sizeOf(appimg.Header);
const key: [gate.pubkey_bytes]u8 = @splat(0x11);
const Sha256 = std.crypto.hash.sha2.Sha256;

/// Backend stand-in: records whether it was called, answers as told.
const Spy = struct {
    answer: gate.Verdict = .good,
    calls: u32 = 0,
    saw_head_len: u32 = 0,
    saw_tail_len: u32 = 0,

    fn verify(
        ctx: ?*anyopaque,
        msg: gate.Message,
        signature: *const [appimg.Width.signature]u8,
        public_key: *const [gate.pubkey_bytes]u8,
    ) gate.Verdict {
        _ = signature;
        _ = public_key;
        const self: *Spy = @ptrCast(@alignCast(ctx.?));
        self.calls += 1;
        self.saw_head_len = @intCast(msg.head.len);
        self.saw_tail_len = @intCast(msg.tail.len);
        return self.answer;
    }

    fn backend(self: *Spy, granted: u32) gate.Backend {
        return .{
            .verify = Spy.verify,
            .ctx = self,
            .public_key = &key,
            .granted = granted,
        };
    }
};

fn goodHeader() appimg.Header {
    var h: appimg.Header = .{};
    h.magic = appimg.Format.magic;
    h.format_version = appimg.Format.version;
    h.abi_major = appimg.Format.api_version_current;
    h.abi_minor = appimg.Format.api_minor_current;
    h.code_size = 256;
    h.data_size = 64;
    h.stack_size = appimg.Format.stack_min;
    h.capabilities = appimg.Capability.display;
    @memcpy(h.app_id[0..11], "com.ex.rdr\x00");
    @memset(&h.signature, 0xAB);
    return h;
}

fn imageOf(allocator: std.mem.Allocator, h: appimg.Header) ![]u8 {
    var copy = h;
    const hdr_size = copy.headerSize();
    const buf = try allocator.alloc(u8, hdr_size + copy.payloadLen());
    @memset(buf, 0);
    Sha256.hash(buf[hdr_size..], &copy.payload_sha256, .{});
    @memcpy(buf[0..hdr_size], std.mem.asBytes(&copy));
    return buf;
}

test "legacy format v1 and v2 images are refused before the backend is reached" {
    var spy = Spy{ .answer = .good };
    var v1: [160 + 64]u8 = @splat(0);
    std.mem.writeInt(u32, v1[0..4], appimg.Format.magic, .little);
    std.mem.writeInt(u32, v1[4..8], 1, .little);
    try std.testing.expectError(appimg.Error.Validation, gate.verify(spy.backend(appimg.Capability.known), &v1));

    var v2: [168 + 64]u8 = @splat(0);
    std.mem.writeInt(u32, v2[0..4], appimg.Format.magic, .little);
    std.mem.writeInt(u32, v2[4..8], 2, .little);
    try std.testing.expectError(appimg.Error.Validation, gate.verify(spy.backend(appimg.Capability.known), &v2));
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "a payload SHA-256 mismatch is refused before the backend is reached" {
    var spy = Spy{ .answer = .good };
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    img[header_bytes] ^= 0x01;
    try std.testing.expectError(gate.Error.BadSignature, gate.verify(spy.backend(appimg.Capability.display), img));
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "the signed message refuses an image too short for its payload" {
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);
    try std.testing.expectError(
        appimg.Error.ShortImage,
        gate.signedMessage(h, img[0 .. img.len - 1]),
    );
}

test "a good signature over a granted image admits it" {
    var spy = Spy{ .answer = .good };
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    const admitted = try gate.verify(spy.backend(appimg.Capability.display), img);
    try std.testing.expectEqual(h.code_size, admitted.code_size);
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
}

test "the backend sees both signed runs, at their real lengths" {
    var spy = Spy{ .answer = .good };
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    _ = try gate.verify(spy.backend(appimg.Capability.display), img);
    try std.testing.expectEqual(@as(u32, 160), spy.saw_head_len);
    try std.testing.expectEqual(@as(u32, 320), spy.saw_tail_len);
}

test "a malformed container is refused before the backend is reached" {
    var spy = Spy{ .answer = .good };
    var h = goodHeader();
    h.magic = 0;
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    try std.testing.expectError(
        appimg.Error.Validation,
        gate.verify(spy.backend(appimg.Capability.known), img),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "a withheld capability is refused before a signature is spent" {
    var spy = Spy{ .answer = .good };
    var h = goodHeader();
    h.capabilities = appimg.Capability.display | appimg.Capability.network;
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    try std.testing.expectError(
        gate.Error.AccessDenied,
        gate.verify(spy.backend(appimg.Capability.display), img),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "a grant carrying an undefined bit refuses as malformed, not access-denied" {
    var spy = Spy{ .answer = .good };
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    try std.testing.expectError(
        appimg.Error.Validation,
        gate.verify(spy.backend(appimg.Capability.known | 0x10000), img),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "an unsigned image is refused without consulting the backend" {
    var spy = Spy{ .answer = .good };
    var h = goodHeader();
    @memset(&h.signature, 0);
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    try std.testing.expectError(
        appimg.Error.Validation,
        gate.verify(spy.backend(appimg.Capability.display), img),
    );
    try std.testing.expectEqual(@as(u32, 0), spy.calls);
}

test "a single non-zero signature byte is enough to reach the backend" {
    var spy = Spy{ .answer = .bad };
    var h = goodHeader();
    @memset(&h.signature, 0);
    h.signature[appimg.Width.signature - 1] = 1;
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    try std.testing.expectError(
        gate.Error.BadSignature,
        gate.verify(spy.backend(appimg.Capability.display), img),
    );
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
}

test "a bad verdict refuses the image" {
    var spy = Spy{ .answer = .bad };
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    try std.testing.expectError(
        gate.Error.BadSignature,
        gate.verify(spy.backend(appimg.Capability.display), img),
    );
}

test "an unsupported backend is reported as such, not as a bad signature" {
    var spy = Spy{ .answer = .unsupported };
    const h = goodHeader();
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    try std.testing.expectError(
        appimg.Error.Unsupported,
        gate.verify(spy.backend(appimg.Capability.display), img),
    );
}

test "an app declaring nothing is admitted under an empty grant" {
    var spy = Spy{ .answer = .good };
    var h = goodHeader();
    h.capabilities = appimg.Capability.none;
    const img = try imageOf(std.testing.allocator, h);
    defer std.testing.allocator.free(img);

    _ = try gate.verify(spy.backend(appimg.Capability.none), img);
    try std.testing.expectEqual(@as(u32, 1), spy.calls);
}
