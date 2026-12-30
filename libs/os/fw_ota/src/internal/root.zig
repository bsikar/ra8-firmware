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
    pub const not_supported: u16 = 0x107;
    pub const timeout: u16 = 0x108;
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

/// Post-boot WDT0 trial-boot rollback countdown states (RA8FW-A-46 §6).
pub const trial_state = struct {
    pub const inactive: u8 = 0;
    pub const armed: u8 = 1;
    pub const confirmed: u8 = 2;
    pub const rolled_back: u8 = 3;
};

/// Default RA8D2 WDT0 trial timeout (~2.15 s at 16384 cycles / 8192 div / 60 MHz).
pub const default_trial_wdt_timeout_ms: u32 = 2150;
/// Default bounded trial-boot health-check tick budget before forced rollback.
pub const default_trial_max_ticks: u32 = 30;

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
    open: ?*const fn (?*anyopaque, [*:0]const u8, *u32) u16 = null,
    read: ?*const fn (?*anyopaque, [*]u8, u32, *u32) u16 = null,
    close: ?*const fn (?*anyopaque) u16 = null,
    ctx: ?*anyopaque = null,
};

/// Cryptographic callbacks (matching `fw_update` session crypto ops).
pub const CryptoIface = struct {
    sha256_init: ?*const fn (?*anyopaque) u16 = null,
    sha256_update: ?*const fn (?*anyopaque, [*]const u8, u32) u16 = null,
    sha256_final: ?*const fn (?*anyopaque, [*]u8) u16 = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, [*]const u8, [*]const u8, u32) u16 = null,
    ctx: ?*anyopaque = null,
};

/// Inactive-bank flash storage callbacks.
pub const FlashIface = struct {
    erase: ?*const fn (?*anyopaque, u32, u32) u16 = null,
    program: ?*const fn (?*anyopaque, u32, [*]const u8, u32) u16 = null,
    set_startup: ?*const fn (?*anyopaque, u8, bool) u16 = null,
    readback: ?*const fn (?*anyopaque, u32, [*]u8, u32) u16 = null,
    inactive_bank_addr: u32 = 0,
    bank_size_bytes: u32 = 0,
    inactive_bank_index: u8 = 0,
    ctx: ?*anyopaque = null,
};

/// Post-boot WDT0 trial-boot watchdog and bank-confirmation/rollback hooks.
pub const TrialWdtIface = struct {
    arm: ?*const fn (?*anyopaque, u32) u16 = null,
    refresh: ?*const fn (?*anyopaque) u16 = null,
    confirm_bank: ?*const fn (?*anyopaque, u8) u16 = null,
    rollback_bank: ?*const fn (?*anyopaque, u8) u16 = null,
    active_bank_index: u8 = 0,
    fallback_bank_index: u8 = 0,
    timeout_ms: u32 = default_trial_wdt_timeout_ms,
    max_trial_ticks: u32 = default_trial_max_ticks,
    ctx: ?*anyopaque = null,
};

/// Configuration passed to `fw_ota.init`.
pub const Cfg = struct {
    manifest_url: [url_max_bytes]u8 = @splat(0),
    pubkey_handle: u32 = 0,
    on_progress: ?*const fn (?*const anyopaque) void = null,
    net: NetIface = .{},
    crypto: CryptoIface = .{},
    flash: FlashIface = .{},
    trial_wdt: TrialWdtIface = .{},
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

/// Returns true if any trial-boot WDT0 callback was supplied in `Cfg.trial_wdt`.
pub fn trialIfaceConfigured(t: TrialWdtIface) bool {
    return (t.arm != null) or (t.refresh != null) or (t.confirm_bank != null) or (t.rollback_bank != null);
}

/// Returns true if `TrialWdtIface` has all four callbacks, non-zero timeout and
/// tick budget, and distinct active vs fallback banks.
pub fn trialIfaceComplete(t: TrialWdtIface) bool {
    return (t.arm != null) and
        (t.refresh != null) and
        (t.confirm_bank != null) and
        (t.rollback_bank != null) and
        (t.timeout_ms > 0) and
        (t.max_trial_ticks > 0) and
        (t.active_bank_index != t.fallback_bank_index);
}

/// Returns true when the post-boot trial countdown has reached zero.
pub fn trialCountdownExpired(remaining: u32) bool {
    return remaining == 0;
}

test "charInRange is a closed interval on both ends" {
    try std.testing.expect(impl.charInRange('5', '0', '9'));
    try std.testing.expect(impl.charInRange('0', '0', '9'));
    try std.testing.expect(impl.charInRange('9', '0', '9'));
    try std.testing.expect(!impl.charInRange('/', '0', '9'));
    try std.testing.expect(!impl.charInRange(':', '0', '9'));
}

test "downloadStateInvalid rejects only states that are neither idle nor downloading" {
    try std.testing.expect(!impl.downloadStateInvalid(0, 1, 0));
    try std.testing.expect(!impl.downloadStateInvalid(0, 1, 1));
    try std.testing.expect(impl.downloadStateInvalid(0, 1, 4));
}

test "strLen and strStr match the C library semantics" {
    try std.testing.expectEqual(@as(usize, 0), impl.strLen(""));
    try std.testing.expectEqual(@as(usize, 5), impl.strLen("abcde"));

    try std.testing.expectEqual(@as(?usize, 0), impl.strStr("abcde", "abc"));
    try std.testing.expectEqual(@as(?usize, 2), impl.strStr("abcde", "cd"));
    try std.testing.expectEqual(@as(?usize, null), impl.strStr("abcde", "cde!"));
    // An empty needle matches at offset zero, as strstr does.
    try std.testing.expectEqual(@as(?usize, 0), impl.strStr("abcde", ""));
    // A near miss must not stop the scan at the first partial match.
    try std.testing.expectEqual(@as(?usize, 1), impl.strStr("aaab", "aab"));
    try std.testing.expectEqual(@as(?usize, 0), impl.strStr("aabaab", "aab"));
}

test "chrFrom scans from an offset and finds the terminator for a zero needle" {
    try std.testing.expectEqual(@as(?usize, 1), impl.chrFrom("a\"b\"", 0, '"'));
    try std.testing.expectEqual(@as(?usize, 3), impl.chrFrom("a\"b\"", 2, '"'));
    try std.testing.expectEqual(@as(?usize, null), impl.chrFrom("abc", 0, '"'));
    try std.testing.expectEqual(@as(?usize, 3), impl.chrFrom("abc", 0, 0));
}

test "jsonStr copies the quoted value and NUL-terminates it" {
    var dst: [16]u8 = undefined;
    const json = "{\"version\": \"1.2.3\", \"url\": \"https://x\"}";

    try std.testing.expectEqual(impl.err.ok, impl.jsonStr(json, "\"version\"", dst[0..]));
    try std.testing.expectEqualStrings("1.2.3", std.mem.sliceTo(dst[0..], 0));

    try std.testing.expectEqual(impl.err.ok, impl.jsonStr(json, "\"url\"", dst[0..]));
    try std.testing.expectEqualStrings("https://x", std.mem.sliceTo(dst[0..], 0));
}

test "jsonStr refuses a missing key, a missing open quote and a missing close quote" {
    var dst: [16]u8 = undefined;
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        impl.jsonStr("{\"a\": \"b\"}", "\"zz\"", dst[0..]),
    );
    // Key present but no quote anywhere after it.
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        impl.jsonStr("version: 3", "version", dst[0..]),
    );
    // Open quote present, close quote missing.
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        impl.jsonStr("version \"3", "version", dst[0..]),
    );
}

test "jsonStr needs room for the value plus its NUL" {
    var exact: [6]u8 = undefined;
    try std.testing.expectEqual(
        impl.err.ok,
        impl.jsonStr("{\"v\": \"12345\"}", "\"v\"", exact[0..]),
    );
    try std.testing.expectEqualStrings("12345", std.mem.sliceTo(exact[0..], 0));

    var tight: [5]u8 = undefined;
    try std.testing.expectEqual(
        impl.err.invalid_size,
        impl.jsonStr("{\"v\": \"12345\"}", "\"v\"", tight[0..]),
    );
}

test "jsonStr rejects an empty destination buffer cleanly" {
    var empty: [0]u8 = .{};
    try std.testing.expectEqual(
        impl.err.invalid_size,
        impl.jsonStr("{\"v\": \"\"}", "\"v\"", empty[0..]),
    );
}

test "jsonU32 skips the colon/space/quote run and reads decimal digits" {
    var v: u32 = 0xDEAD;
    try std.testing.expectEqual(impl.err.ok, impl.jsonU32("{\"size\": 4096}", "\"size\"", &v));
    try std.testing.expectEqual(@as(u32, 4096), v);

    try std.testing.expectEqual(impl.err.ok, impl.jsonU32("{\"size\":\"77\"}", "\"size\"", &v));
    try std.testing.expectEqual(@as(u32, 77), v);
}

test "jsonU32 refuses a missing key and a key with no digits, leaving the out value alone" {
    var v: u32 = 0x1234;
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        impl.jsonU32("{\"size\": 1}", "\"other\"", &v),
    );
    try std.testing.expectEqual(@as(u32, 0x1234), v);

    try std.testing.expectEqual(
        impl.err.invalid_arg,
        impl.jsonU32("{\"size\": abc}", "\"size\"", &v),
    );
    try std.testing.expectEqual(@as(u32, 0x1234), v);
}

test "jsonU32 rejects u32 overflow instead of wrapping" {
    var v: u32 = 0x55AA;
    try std.testing.expectEqual(
        impl.err.invalid_size,
        impl.jsonU32("{\"size\": 4294967297}", "\"size\"", &v),
    );
    try std.testing.expectEqual(@as(u32, 0x55AA), v);
    try std.testing.expectEqual(
        impl.err.invalid_size,
        impl.jsonU32("{\"size\": 1234567890123}", "\"size\"", &v),
    );
}

test "jsonU32 gives up skipping after eight separator characters" {
    var v: u32 = 0xAAAA;
    // Nine spaces before the digit: the bounded skip loop never reaches it.
    try std.testing.expectEqual(
        impl.err.invalid_arg,
        impl.jsonU32("{\"size\":         7}", "\"size\"", &v),
    );
    try std.testing.expectEqual(@as(u32, 0xAAAA), v);

    // Eight separators is still within budget.
    var ok_v: u32 = 0;
    try std.testing.expectEqual(
        impl.err.ok,
        impl.jsonU32("{\"size\":       7}", "\"size\"", &ok_v),
    );
    try std.testing.expectEqual(@as(u32, 7), ok_v);
}

test "hexNibble maps both letter cases and rejects everything else" {
    try std.testing.expectEqual(@as(u8, 0), impl.hexNibble('0'));
    try std.testing.expectEqual(@as(u8, 9), impl.hexNibble('9'));
    try std.testing.expectEqual(@as(u8, 10), impl.hexNibble('a'));
    try std.testing.expectEqual(@as(u8, 15), impl.hexNibble('f'));
    try std.testing.expectEqual(@as(u8, 10), impl.hexNibble('A'));
    try std.testing.expectEqual(@as(u8, 15), impl.hexNibble('F'));
    try std.testing.expectEqual(impl.hex_invalid_nibble, impl.hexNibble('g'));
    try std.testing.expectEqual(impl.hex_invalid_nibble, impl.hexNibble('G'));
    try std.testing.expectEqual(impl.hex_invalid_nibble, impl.hexNibble(' '));
}

test "hexDecode returns the byte count and refuses odd, oversized or malformed input" {
    var out: [4]u8 = undefined;

    try std.testing.expectEqual(@as(u32, 3), impl.hexDecode("0aFF10", out[0..]));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x0a, 0xff, 0x10 }, out[0..3]);

    // Odd length.
    try std.testing.expectEqual(@as(u32, 0), impl.hexDecode("0af", out[0..]));
    // Over capacity.
    try std.testing.expectEqual(@as(u32, 0), impl.hexDecode("0011223344", out[0..]));
    // Bad nibble in the high half and in the low half.
    try std.testing.expectEqual(@as(u32, 0), impl.hexDecode("zz11", out[0..]));
    try std.testing.expectEqual(@as(u32, 0), impl.hexDecode("11z1", out[0..]));
    // Empty input is even, fits, and decodes zero bytes.
    try std.testing.expectEqual(@as(u32, 0), impl.hexDecode("", out[0..]));
}

test "bankSizeStatus and manifestSizeStatus use different codes for the over-cap case" {
    try std.testing.expectEqual(impl.err.invalid_arg, impl.bankSizeStatus(0));
    try std.testing.expectEqual(impl.err.ok, impl.bankSizeStatus(1));
    try std.testing.expectEqual(impl.err.ok, impl.bankSizeStatus(impl.max_image_bytes));
    try std.testing.expectEqual(impl.err.invalid_arg, impl.bankSizeStatus(impl.max_image_bytes + 1));

    try std.testing.expectEqual(impl.err.invalid_arg, impl.manifestSizeStatus(0));
    try std.testing.expectEqual(impl.err.ok, impl.manifestSizeStatus(impl.max_image_bytes));
    try std.testing.expectEqual(
        impl.err.invalid_size,
        impl.manifestSizeStatus(impl.max_image_bytes + 1),
    );
}

test "manifestUrlEmpty only fires on a leading NUL" {
    try std.testing.expect(impl.manifestUrlEmpty(0));
    try std.testing.expect(!impl.manifestUrlEmpty('h'));
}

// Orchestration / verify predicates

test "chunkWant caps at the chunk size and passes a short tail through" {
    try std.testing.expectEqual(@as(u32, 0), impl.chunkWant(0));
    try std.testing.expectEqual(@as(u32, 1), impl.chunkWant(1));
    try std.testing.expectEqual(impl.chunk_bytes, impl.chunkWant(impl.chunk_bytes));
    try std.testing.expectEqual(impl.chunk_bytes, impl.chunkWant(impl.chunk_bytes + 1));
    try std.testing.expectEqual(impl.chunk_bytes, impl.chunkWant(impl.max_image_bytes));
}

test "manifestPayloadTooLarge rejects payloads at or above the manifest cap" {
    try std.testing.expect(!impl.manifestPayloadTooLarge(0));
    try std.testing.expect(!impl.manifestPayloadTooLarge(impl.manifest_max_bytes - 1));
    try std.testing.expect(impl.manifestPayloadTooLarge(impl.manifest_max_bytes));
    try std.testing.expect(impl.manifestPayloadTooLarge(impl.manifest_max_bytes + 1));
}

test "the drain cap leaves exactly one byte for the NUL terminator" {
    try std.testing.expectEqual(impl.manifest_max_bytes - 1, impl.manifest_drain_cap);
}

test "drainFilled is the loop's >= cap early exit" {
    try std.testing.expect(!impl.drainFilled(0, 1));
    try std.testing.expect(impl.drainFilled(1, 1));
    try std.testing.expect(impl.drainFilled(2, 1));
    // A zero cap is filled before the first read, so no callback ever runs.
    try std.testing.expect(impl.drainFilled(0, 0));
}

test "imageExceedsBank is strict, so an exactly-fitting image is allowed" {
    try std.testing.expect(!impl.imageExceedsBank(4096, 4096));
    try std.testing.expect(impl.imageExceedsBank(4097, 4096));
    try std.testing.expect(!impl.imageExceedsBank(0, 0));
}

test "freshDownload only on a zero byte counter" {
    try std.testing.expect(impl.freshDownload(0));
    try std.testing.expect(!impl.freshDownload(1));
}

test "progressTotal reports zero until a manifest is cached" {
    try std.testing.expectEqual(@as(u32, 0), impl.progressTotal(false, 9999));
    try std.testing.expectEqual(@as(u32, 9999), impl.progressTotal(true, 9999));
}

test "isTerminal covers done and error only" {
    try std.testing.expect(impl.isTerminal(impl.state.done));
    try std.testing.expect(impl.isTerminal(impl.state.failed));
    try std.testing.expect(!impl.isTerminal(impl.state.idle));
    try std.testing.expect(!impl.isTerminal(impl.state.checking));
    try std.testing.expect(!impl.isTerminal(impl.state.downloading));
    try std.testing.expect(!impl.isTerminal(impl.state.verifying));
    try std.testing.expect(!impl.isTerminal(impl.state.committing));
    try std.testing.expect(!impl.isTerminal(impl.state.count));
}

test "sizeLe spreads the image size little-endian across four bytes" {
    try std.testing.expectEqual([4]u8{ 0, 0, 0, 0 }, impl.sizeLe(0));
    try std.testing.expectEqual([4]u8{ 0x78, 0x56, 0x34, 0x12 }, impl.sizeLe(0x12345678));
    try std.testing.expectEqual([4]u8{ 0xFF, 0xFF, 0xFF, 0xFF }, impl.sizeLe(0xFFFFFFFF));
    try std.testing.expectEqual([4]u8{ 0x00, 0x00, 0x08, 0x00 }, impl.sizeLe(impl.max_image_bytes));
}

test "the bound material is version + url + size + digest, 324 bytes" {
    const total = impl.version_str_bytes + impl.url_max_bytes +
        impl.size_field_bytes + impl.sha256_bytes;
    try std.testing.expectEqual(@as(u32, 324), total);
}

test "stepAction resolves every state the C switch covered" {
    try std.testing.expectEqual(impl.StepAction.check, impl.stepAction(impl.state.idle, false));
    try std.testing.expectEqual(impl.StepAction.download, impl.stepAction(impl.state.idle, true));
    try std.testing.expectEqual(
        impl.StepAction.refuse,
        impl.stepAction(impl.state.checking, false),
    );
    try std.testing.expectEqual(
        impl.StepAction.download,
        impl.stepAction(impl.state.checking, true),
    );
    try std.testing.expectEqual(
        impl.StepAction.refuse,
        impl.stepAction(impl.state.downloading, false),
    );
    try std.testing.expectEqual(
        impl.StepAction.download,
        impl.stepAction(impl.state.downloading, true),
    );
    try std.testing.expectEqual(
        impl.StepAction.verify,
        impl.stepAction(impl.state.verifying, false),
    );
    try std.testing.expectEqual(
        impl.StepAction.commit,
        impl.stepAction(impl.state.committing, false),
    );
    try std.testing.expectEqual(impl.StepAction.settle, impl.stepAction(impl.state.done, true));
    try std.testing.expectEqual(impl.StepAction.settle, impl.stepAction(impl.state.failed, true));
    try std.testing.expectEqual(impl.StepAction.settle, impl.stepAction(impl.state.count, true));
    try std.testing.expectEqual(impl.StepAction.settle, impl.stepAction(200, true));
}

test "the chunk budget matches the image cap over the chunk size" {
    try std.testing.expectEqual(@as(u32, 129), impl.max_chunks);
}

test "the state values are the C enum values" {
    try std.testing.expectEqual(@as(u8, 0), impl.state.idle);
    try std.testing.expectEqual(@as(u8, 1), impl.state.checking);
    try std.testing.expectEqual(@as(u8, 2), impl.state.downloading);
    try std.testing.expectEqual(@as(u8, 3), impl.state.verifying);
    try std.testing.expectEqual(@as(u8, 4), impl.state.committing);
    try std.testing.expectEqual(@as(u8, 5), impl.state.done);
    try std.testing.expectEqual(@as(u8, 6), impl.state.failed);
    try std.testing.expectEqual(@as(u8, 7), impl.state.count);
}

test "the progress snapshot layout is ABI" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(impl.Progress));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(impl.Progress, "state"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(impl.Progress, "bytes_done"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(impl.Progress, "bytes_total"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(impl.Progress, "last_err"));
}

const impl = @This();

test "trialIfaceConfigured and trialIfaceComplete enforce full WDT0 rollback wiring" {
    const dummy_arm = struct {
        fn f(_: ?*anyopaque, _: u32) u16 {
            return err.ok;
        }
    }.f;
    const dummy_refresh = struct {
        fn f(_: ?*anyopaque) u16 {
            return err.ok;
        }
    }.f;
    const dummy_bank = struct {
        fn f(_: ?*anyopaque, _: u8) u16 {
            return err.ok;
        }
    }.f;

    const empty: TrialWdtIface = .{};
    try std.testing.expect(!trialIfaceConfigured(empty));
    try std.testing.expect(!trialIfaceComplete(empty));

    var t: TrialWdtIface = .{
        .arm = dummy_arm,
        .refresh = dummy_refresh,
        .confirm_bank = dummy_bank,
        .rollback_bank = dummy_bank,
        .active_bank_index = 1,
        .fallback_bank_index = 0,
    };
    try std.testing.expect(trialIfaceConfigured(t));
    try std.testing.expect(trialIfaceComplete(t));

    // Same active and fallback bank must be rejected.
    t.fallback_bank_index = 1;
    try std.testing.expect(!trialIfaceComplete(t));
    t.fallback_bank_index = 0;

    // Zero tick budget or timeout must be rejected.
    t.max_trial_ticks = 0;
    try std.testing.expect(!trialIfaceComplete(t));
    t.max_trial_ticks = 3;
    t.timeout_ms = 0;
    try std.testing.expect(!trialIfaceComplete(t));
    try std.testing.expect(trialCountdownExpired(0));
    try std.testing.expect(!trialCountdownExpired(1));
}
