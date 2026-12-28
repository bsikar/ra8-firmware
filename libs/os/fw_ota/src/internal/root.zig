//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure, state-free core of `fw_ota`: configuration gates, minimal JSON
//! scanners, hex decoding, manifest bounds, and orchestration predicates.

const std = @import("std");

/// Status codes returned by `fw_ota` operations (aligned with `fw_core.err`).
pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const invalid_size: u16 = 0x105;
    pub const not_initialized: u16 = 0x10F;
    pub const hw_error: u16 = 0x204;
    pub const crc_mismatch: u16 = 0x405;
    pub const null_ptr: u16 = 0x504;
};

/// Cooperative OTA state machine values.
pub const state = struct {
    pub const idle: u8 = 0;
    pub const checking: u8 = 1;
    pub const downloading: u8 = 2;
    pub const verifying: u8 = 3;
    pub const committing: u8 = 4;
    pub const done: u8 = 5;
    pub const failed: u8 = 6;
    pub const count: u8 = 7;
};

pub const chunk_bytes: u32 = 4096;
pub const manifest_max_bytes: u32 = 2048;
pub const sha256_bytes: u32 = 32;
pub const signature_max_bytes: u32 = 96;
pub const url_max_bytes: u32 = 256;
pub const version_str_bytes: u32 = 32;
pub const max_image_bytes: u32 = 0x80000;

pub const json_skip_max: u32 = 8;
pub const u32_decimal_digits: u32 = 12;
pub const u32_decimal_base: u32 = 10;
pub const hex_alpha_offset: u8 = 10;
pub const hex_invalid_nibble: u8 = 0xFF;
pub const hex_chars_per_byte: u32 = 2;
pub const hex_nibble_shift: u3 = 4;
pub const hex_buf_bytes: usize = 257;

/// Optional system reset callback invoked after a verified bank swap commits.
pub const ResetHook = *const fn () void;

/// Network transport callbacks for fetching manifests and images.
pub const NetIface = struct {
    open: ?*const fn (?*anyopaque, [*:0]const u8, *u32) callconv(.c) u16 = null,
    read: ?*const fn (?*anyopaque, [*]u8, u32, *u32) callconv(.c) u16 = null,
    close: ?*const fn (?*anyopaque) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

/// Cryptographic callbacks (matching `fw_update` session crypto ops).
pub const CryptoIface = struct {
    sha256_init: ?*const fn (?*anyopaque) callconv(.c) u16 = null,
    sha256_update: ?*const fn (?*anyopaque, [*]const u8, u32) callconv(.c) u16 = null,
    sha256_final: ?*const fn (?*anyopaque, [*]u8) callconv(.c) u16 = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, [*]const u8, [*]const u8, u32) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

/// Inactive-bank flash storage callbacks.
pub const FlashIface = struct {
    erase: ?*const fn (?*anyopaque, u32, u32) callconv(.c) u16 = null,
    program: ?*const fn (?*anyopaque, u32, [*]const u8, u32) callconv(.c) u16 = null,
    set_startup: ?*const fn (?*anyopaque, u8, bool) callconv(.c) u16 = null,
    readback: ?*const fn (?*anyopaque, u32, [*]u8, u32) callconv(.c) u16 = null,
    inactive_bank_addr: u32 = 0,
    bank_size_bytes: u32 = 0,
    inactive_bank_index: u8 = 0,
    ctx: ?*anyopaque = null,
};

/// Configuration passed to `fw_ota.init`.
pub const Cfg = struct {
    manifest_url: [url_max_bytes]u8 = @splat(0),
    pubkey_handle: u32 = 0,
    on_progress: ?*const fn (?*const anyopaque) callconv(.c) void = null,
    net: NetIface = .{},
    crypto: CryptoIface = .{},
    flash: FlashIface = .{},
    run_as_thread: bool = false,
    reset_hook: ?ResetHook = null,
};

/// Decoded OTA manifest payload.
pub const Manifest = struct {
    version: [version_str_bytes]u8 = @splat(0),
    image_url: [url_max_bytes]u8 = @splat(0),
    image_size_bytes: u32 = 0,
    image_sha256: [sha256_bytes]u8 = @splat(0),
    signature: [signature_max_bytes]u8 = @splat(0),
    signature_len: u16 = 0,
};

/// Progress snapshot delivered to `Cfg.on_progress`.
pub const Progress = extern struct {
    state: u8 = 0,
    bytes_done: u32 = 0,
    bytes_total: u32 = 0,
    last_err: u16 = 0,
};

// The two promoted MC/DC predicates

/// `(c >= lo) && (c <= hi)`, inclusive ASCII byte range test.
pub fn charInRange(c: u8, lo: u8, hi: u8) bool {
    return (c >= lo) and (c <= hi);
}

/// `(state != idle) && (state != downloading)`. The candidate parameter is
/// spelled `state_val` because `state` is now a container declaration here.
pub fn downloadStateInvalid(state_idle_val: u32, state_downloading_val: u32, state_val: u32) bool {
    return (state_val != state_idle_val) and (state_val != state_downloading_val);
}

// Slice scanning helpers

pub fn strLen(s: []const u8) usize {
    return std.mem.sliceTo(s, 0).len;
}

/// Find `c` starting at `from` within the NUL-delimited prefix of `s`.
/// A `c` of 0 returns the terminator offset (`trimmed.len`), stopping at the first NUL byte.
pub fn chrFrom(s: []const u8, from: usize, c: u8) ?usize {
    const trimmed = std.mem.sliceTo(s, 0);
    if (from > trimmed.len) return null;
    if (c == 0) return trimmed.len;
    return std.mem.indexOfScalarPos(u8, trimmed, from, c);
}

/// Find `needle` in `haystack` (stopping at any NUL byte).
pub fn strStr(haystack: []const u8, needle: []const u8) ?usize {
    const h = std.mem.sliceTo(haystack, 0);
    const n = std.mem.sliceTo(needle, 0);
    return std.mem.indexOf(u8, h, n);
}

// JSON / hex scanning

/// copy the quoted value that follows `key` into `dst`,
/// NUL-terminated. `dst.len` is the destination capacity.
pub fn jsonStr(json: []const u8, key: []const u8, dst: []u8) u16 {
    const k = std.mem.sliceTo(key, 0);
    const hit = strStr(json, k) orelse return err.invalid_arg;
    const open = chrFrom(json, hit + k.len, '"') orelse return err.invalid_arg;
    const start = open + 1;
    const close = chrFrom(json, start, '"') orelse return err.invalid_arg;
    const n = close - start;
    if (n >= dst.len) return err.invalid_size;
    @memcpy(dst[0..n], json[start..close]);
    dst[n] = 0;
    return err.ok;
}

/// bounded skip run, then up to 12 decimal digits.
pub fn jsonU32(json: []const u8, key: []const u8, out_v: *u32) u16 {
    const trimmed = std.mem.sliceTo(json, 0);
    const k = std.mem.sliceTo(key, 0);
    const hit = std.mem.indexOf(u8, trimmed, k) orelse return err.invalid_arg;
    var p = hit + k.len;

    var guard: u32 = 0;
    while (guard < json_skip_max and p < trimmed.len) : (guard += 1) {
        const c = trimmed[p];
        if (c == ':' or c == ' ' or c == '"') {
            p += 1;
        } else {
            break;
        }
    }

    var v: u32 = 0;
    var i: u32 = 0;
    while (i < u32_decimal_digits and p + i < trimmed.len) : (i += 1) {
        const c = trimmed[p + i];
        if ((c < '0') or (c > '9')) break;
        const scaled = std.math.mul(u32, v, u32_decimal_base) catch return err.invalid_size;
        v = std.math.add(u32, scaled, @as(u32, c - '0')) catch return err.invalid_size;
    }
    if (i == 0) return err.invalid_arg;
    out_v.* = v;
    return err.ok;
}

/// `internal_hex_nibble`: 0..15, or `hex_invalid_nibble` for a non-hex char.
pub fn hexNibble(c: u8) u8 {
    if ((c >= '0') and (c <= '9')) return @intCast(c - '0');
    if ((c >= 'a') and (c <= 'f')) return hex_alpha_offset + @as(u8, @intCast(c - 'a'));
    if (charInRange(c, 'A', 'F')) return hex_alpha_offset + @as(u8, @intCast(c - 'A'));
    return hex_invalid_nibble;
}

/// `internal_hex_decode`: bytes written, or 0 on odd length, capacity
/// overflow or any non-hex character.
pub fn hexDecode(in: []const u8, out: []u8) u32 {
    const trimmed = std.mem.sliceTo(in, 0);
    const in_len: u32 = @intCast(trimmed.len);
    if ((in_len % hex_chars_per_byte) != 0) return 0;
    const bytes = in_len / hex_chars_per_byte;
    if (bytes > out.len) return 0;

    var i: u32 = 0;
    while (i < bytes) : (i += 1) {
        const base_idx: usize = @as(usize, i) * hex_chars_per_byte;
        const hi = hexNibble(trimmed[base_idx]);
        const lo = hexNibble(trimmed[base_idx + 1]);
        if ((hi == hex_invalid_nibble) or (lo == hex_invalid_nibble)) return 0;
        out[i] = (hi << hex_nibble_shift) | lo;
    }
    return bytes;
}

// Configuration / manifest gates

/// Flash bank-size numeric gates.
pub fn bankSizeStatus(bank_size_bytes: u32) u16 {
    if (bank_size_bytes == 0) return err.invalid_arg;
    if (bank_size_bytes > max_image_bytes) return err.invalid_arg;
    return err.ok;
}

/// Manifest image-size gates: zero is invalid_arg, over the cap is invalid_size.
pub fn manifestSizeStatus(image_size_bytes: u32) u16 {
    if (image_size_bytes == 0) return err.invalid_arg;
    if (image_size_bytes > max_image_bytes) return err.invalid_size;
    return err.ok;
}

/// Returns true when the manifest URL begins with a NUL byte.
pub fn manifestUrlEmpty(first_byte: u8) bool {
    return first_byte == 0;
}

// Orchestration / verify predicates and arithmetic
//
// Pure decision helpers for OTA orchestration and verification.

/// Manifest drain cap (`manifest_max_bytes - 1`),
/// leaving room for the NUL the JSON scanners need.
pub const manifest_drain_cap: u32 = manifest_max_bytes - 1;

/// Static loop bound (`max_image_bytes / chunk_bytes + 1`)
/// bound both the download loop and the re-hash pass carry (NASA Rule 2).
pub const max_chunks: u32 = (max_image_bytes / chunk_bytes) + 1;

/// Fixed byte-widths bound into the OTA signature material (T5-05).
pub const size_field_bytes: u32 = 4;
pub const octet_bits: u5 = 8;

/// `total >= cap`: the drain loop's early exit before the next read.
pub fn drainFilled(total: u32, cap: u32) bool {
    return total >= cap;
}

/// Advertised manifest length gate:
/// manifest fetch applies after a successful open (invalid_size, no log line).
pub fn manifestPayloadTooLarge(content_len: u32) bool {
    return content_len >= manifest_max_bytes;
}

/// Chunk sizing clamp (`min(remaining, chunk_bytes)`),
/// shared by the download chunk sizing and the re-hash pass.
pub fn chunkWant(remaining: u32) u32 {
    return if (remaining < chunk_bytes) remaining else chunk_bytes;
}

/// Returns true when `image_size_bytes` exceeds `bank_size_bytes`.
pub fn imageExceedsBank(image_size_bytes: u32, bank_size_bytes: u32) bool {
    return image_size_bytes > bank_size_bytes;
}

/// Returns true on a fresh download start (`bytes_done == 0`).
pub fn freshDownload(bytes_done: u32) bool {
    return bytes_done == 0;
}

/// `bytes_total` for the progress snapshot: the cached size only once a
/// manifest has actually been decoded, else zero.
pub fn progressTotal(manifest_valid: bool, image_size_bytes: u32) u32 {
    return if (manifest_valid) image_size_bytes else 0;
}

/// Returns true when the state machine has reached a terminal state.
pub fn isTerminal(s: u8) bool {
    return (s == state.done) or (s == state.failed);
}

/// The little-endian `image_size_bytes` segment of the signed material.
pub fn sizeLe(image_size_bytes: u32) [size_field_bytes]u8 {
    var out: [size_field_bytes]u8 = @splat(0);
    var i: u8 = 0;
    while (i < size_field_bytes) : (i += 1) {
        out[i] = @truncate(image_size_bytes >> @as(u5, @intCast(i)) * octet_bits);
    }
    return out;
}

/// Next action selected by `stepAction` for the current OTA state.
pub const StepAction = enum {
    /// Fetch and decode the manifest (idle, nothing cached yet).
    check,
    /// Download the cached manifest's image.
    download,
    /// Verify the freshly-programmed bank.
    verify,
    /// Latch the inactive bank and reboot.
    commit,
    /// Terminal or sentinel state: answer ok so the caller may stop polling.
    settle,
    /// A transient state with no cached manifest: invalid_state.
    refuse,
};

/// Resolve the next orchestration action from state and manifest validity.
pub fn stepAction(s: u8, manifest_valid: bool) StepAction {
    return switch (s) {
        state.idle => if (manifest_valid) .download else .check,
        // checking and downloading are always resolved synchronously inside a
        // single API call, so the host build never dispatches from them.
        state.checking, state.downloading => if (manifest_valid) .download else .refuse,
        state.verifying => .verify,
        state.committing => .commit,
        else => .settle,
    };
}
