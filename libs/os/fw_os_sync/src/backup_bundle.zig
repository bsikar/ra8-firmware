//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap CRC-32 `'FBK1'` user-data backup and restore archive framing
//! (bookmarks, highlights, reading stats, EQ presets, display/power prefs).
//!
//! Security invariant: secrets, tokens, Wi-Fi PSKs, passwords, PINs, and
//! private keys are STRICTLY forbidden on both archive write and restore read.

const std = @import("std");

pub const Error = error{
    BufferTooSmall,
    BadMagic,
    UnsupportedVersion,
    Truncated,
    CrcMismatch,
    UnknownSectionKind,
    InvalidKey,
    SecretDataForbidden,
    TooManySections,
};

pub const bundle_magic: u32 = 0x314B_4246; // "FBK1" LE
pub const bundle_version: u16 = 1;
pub const header_size: usize = 24;
pub const section_header_size: usize = 8;
pub const crc_size: usize = 4;
pub const max_key_len: usize = 64;
pub const max_sections: u16 = 64;

/// Strictly allow-listed non-secret user-data backup section categories.
pub const SectionKind = enum(u8) {
    bookmarks = 1,
    highlights = 2,
    reading_stats = 3,
    eq_presets = 4,
    display_prefs = 5,
    power_prefs = 6,

    pub fn fromByte(raw: u8) ?SectionKind {
        return switch (raw) {
            1 => .bookmarks,
            2 => .highlights,
            3 => .reading_stats,
            4 => .eq_presets,
            5 => .display_prefs,
            6 => .power_prefs,
            else => null,
        };
    }
};

pub const BundleHeader = struct {
    version: u16,
    flags: u16,
    section_count: u16,
    created_epoch: i64,
    device_id: u32,
};

pub const SectionView = struct {
    kind: SectionKind,
    key: []const u8,
    payload: []const u8,
};

fn asciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        var matched = true;
        for (needle, 0..) |nc, j| {
            if (asciiLower(haystack[i + j]) != asciiLower(nc)) {
                matched = false;
                break;
            }
        }
        if (matched) return true;
    }
    return false;
}

const forbidden_key_terms = [_][]const u8{
    "psk",
    "password",
    "passwd",
    "secret",
    "token",
    "apikey",
    "api_key",
    "bearer",
    "auth",
    "privkey",
    "private_key",
    "wifi_cred",
    "wpa",
    "credential",
    "oauth",
    "cookie",
    "session_id",
    "master_key",
    "signing_key",
    "lan_pin",
    "drop_pin",
};

const forbidden_payload_markers = [_][]const u8{
    "-----begin ",
    "authorization:",
    "bearer ",
    "wpa_psk=",
    "psk=",
    "password=",
    "passwd=",
    "secret=",
    "api_key=",
    "apikey=",
    "token=",
    "x-auth-key",
    "ghp_",
    "glpat-",
    "private_key=",
};

/// Rejects any section key or payload that resembles credentials, tokens,
/// Wi-Fi PSKs, PINs, or private keys (case-insensitive defense-in-depth).
pub fn validateNoSecrets(key: []const u8, payload: []const u8) Error!void {
    if (key.len == 0 or key.len > max_key_len) return error.InvalidKey;
    for (key) |c| {
        if (c < 0x20 or c == 0x7F) return error.InvalidKey;
    }

    for (forbidden_key_terms) |term| {
        if (containsIgnoreCase(key, term)) return error.SecretDataForbidden;
    }
    for (forbidden_payload_markers) |marker| {
        if (containsIgnoreCase(payload, marker)) return error.SecretDataForbidden;
    }
}

/// Zero-heap streaming writer producing a CRC-32 protected `'FBK1'` archive.
pub const BundleWriter = struct {
    buf: []u8,
    pos: usize,
    section_count: u16,
    created_epoch: i64,
    device_id: u32,

    pub fn init(out: []u8, created_epoch: i64, device_id: u32) Error!BundleWriter {
        if (out.len < header_size + crc_size) return error.BufferTooSmall;
        @memset(out[0..header_size], 0);
        return .{
            .buf = out,
            .pos = header_size,
            .section_count = 0,
            .created_epoch = created_epoch,
            .device_id = device_id,
        };
    }

    /// Appends a non-secret user-data section to the archive.
    /// Fails closed with `error.SecretDataForbidden` if key or payload holds
    /// secrets/tokens/PSKs/PINs.
    pub fn addSection(self: *BundleWriter, kind: SectionKind, key: []const u8, payload: []const u8) Error!void {
        try validateNoSecrets(key, payload);
        if (self.section_count >= max_sections) return error.TooManySections;

        if (payload.len > std.math.maxInt(u32)) return error.BufferTooSmall;
        const avail = self.buf.len -| self.pos;
        if (avail < section_header_size + crc_size) return error.BufferTooSmall;
        const rem_for_body = avail - section_header_size - crc_size;
        if (key.len > rem_for_body or payload.len > rem_for_body - key.len) return error.BufferTooSmall;

        var hdr = self.buf[self.pos .. self.pos + section_header_size];
        hdr[0] = @backingInt(kind);
        hdr[1] = 0;
        std.mem.writeInt(u16, hdr[2..4], @intCast(key.len), .little);
        std.mem.writeInt(u32, hdr[4..8], @intCast(payload.len), .little);
        self.pos += section_header_size;

        @memcpy(self.buf[self.pos .. self.pos + key.len], key);
        self.pos += key.len;
        @memcpy(self.buf[self.pos .. self.pos + payload.len], payload);
        self.pos += payload.len;
        self.section_count += 1;
    }

    /// Finalizes header fields and appends trailing IEEE CRC-32.
    pub fn finish(self: *BundleWriter) Error![]const u8 {
        if (self.pos + crc_size > self.buf.len) return error.BufferTooSmall;

        std.mem.writeInt(u32, self.buf[0..4], bundle_magic, .little);
        std.mem.writeInt(u16, self.buf[4..6], bundle_version, .little);
        std.mem.writeInt(u16, self.buf[6..8], 0, .little);
        std.mem.writeInt(u16, self.buf[8..10], self.section_count, .little);
        std.mem.writeInt(u16, self.buf[10..12], 0, .little);
        std.mem.writeInt(i64, self.buf[12..20], self.created_epoch, .little);
        std.mem.writeInt(u32, self.buf[20..24], self.device_id, .little);

        const crc = std.hash.Crc32.hash(self.buf[0..self.pos]);
        std.mem.writeInt(u32, self.buf[self.pos..][0..4], crc, .little);
        return self.buf[0 .. self.pos + crc_size];
    }
};

/// Zero-heap verified reader for `'FBK1'` backup archives.
pub const BundleReader = struct {
    data: []const u8,
    payload_end: usize,
    pos: usize,
    remaining_sections: u16,
    header: BundleHeader,

    /// Validates magic `'FBK1'`, version, length, and full-archive IEEE CRC-32.
    pub fn open(archive: []const u8) Error!BundleReader {
        if (archive.len < header_size + crc_size) return error.Truncated;
        const magic = std.mem.readInt(u32, archive[0..4], .little);
        if (magic != bundle_magic) return error.BadMagic;
        const version = std.mem.readInt(u16, archive[4..6], .little);
        if (version != bundle_version) return error.UnsupportedVersion;

        const payload_end = archive.len - crc_size;
        const stored_crc = std.mem.readInt(u32, archive[payload_end..][0..4], .little);
        const calc_crc = std.hash.Crc32.hash(archive[0..payload_end]);
        if (stored_crc != calc_crc) return error.CrcMismatch;

        const flags = std.mem.readInt(u16, archive[6..8], .little);
        const section_count = std.mem.readInt(u16, archive[8..10], .little);
        if (section_count > max_sections) return error.TooManySections;
        const created_epoch = std.mem.readInt(i64, archive[12..20], .little);
        const device_id = std.mem.readInt(u32, archive[20..24], .little);

        return .{
            .data = archive,
            .payload_end = payload_end,
            .pos = header_size,
            .remaining_sections = section_count,
            .header = .{
                .version = version,
                .flags = flags,
                .section_count = section_count,
                .created_epoch = created_epoch,
                .device_id = device_id,
            },
        };
    }

    /// Reads and validates the next TLV section, enforcing both section allow-list
    /// and secret-exclusion rules on restore.
    pub fn nextSection(self: *BundleReader) Error!?SectionView {
        if (self.remaining_sections == 0) {
            if (self.pos != self.payload_end) return error.Truncated;
            return null;
        }
        if (self.payload_end - self.pos < section_header_size) return error.Truncated;

        const kind = SectionKind.fromByte(self.data[self.pos]) orelse return error.UnknownSectionKind;
        const key_len: usize = std.mem.readInt(u16, self.data[self.pos + 2 ..][0..2], .little);
        const payload_len: usize = std.mem.readInt(u32, self.data[self.pos + 4 ..][0..4], .little);
        const body_start = self.pos + section_header_size;
        const rem = self.payload_end - body_start;
        if (key_len > rem or payload_len > rem - key_len) return error.Truncated;
        const key = self.data[body_start .. body_start + key_len];
        const payload_start = body_start + key_len;
        const payload = self.data[payload_start .. payload_start + payload_len];

        try validateNoSecrets(key, payload);
        self.pos = payload_start + payload_len;
        self.remaining_sections -= 1;

        return .{
            .kind = kind,
            .key = key,
            .payload = payload,
        };
    }
};

test "backup_bundle FBK1 round-trips all six user-data sections with CRC-32 integrity" {
    var buf: [1024]u8 = undefined;
    var w = try BundleWriter.init(&buf, 1_798_070_400, 0x5241_0001);

    try w.addSection(.bookmarks, "dune.epub", "ch=4,page=88");
    try w.addSection(.highlights, "dune.epub#1", "fear is the mind-killer");
    try w.addSection(.reading_stats, "2026-Q4", "pages=1420,mins=980");
    try w.addSection(.eq_presets, "hd650_warm", "bands=+1.5,+0.5,0,-0.5,+1.0");
    try w.addSection(.display_prefs, "epd_profile", "gc16_every=6,warm=40,cool=20");
    try w.addSection(.power_prefs, "sleep_policy", "dim=30s,sleep=5m,deep=30m");

    const archive = try w.finish();
    try std.testing.expectEqualStrings("FBK1", archive[0..4]);

    var r = try BundleReader.open(archive);
    try std.testing.expectEqual(@as(u16, 6), r.header.section_count);
    try std.testing.expectEqual(@as(i64, 1_798_070_400), r.header.created_epoch);
    try std.testing.expectEqual(@as(u32, 0x5241_0001), r.header.device_id);

    const s1 = (try r.nextSection()).?;
    try std.testing.expectEqual(SectionKind.bookmarks, s1.kind);
    try std.testing.expectEqualStrings("dune.epub", s1.key);
    try std.testing.expectEqualStrings("ch=4,page=88", s1.payload);

    var count: usize = 1;
    while (try r.nextSection()) |_| count += 1;
    try std.testing.expectEqual(@as(usize, 6), count);

    // Corrupt a byte inside archive -> CRC-32 mismatch rejected.
    var bad: [1024]u8 = undefined;
    @memcpy(bad[0..archive.len], archive);
    bad[header_size + 12] ^= 0x01;
    try std.testing.expectError(error.CrcMismatch, BundleReader.open(bad[0..archive.len]));
}

test "backup_bundle adversarial secret exclusion blocks PSKs, tokens, PINs, and forged archives" {
    var buf: [512]u8 = undefined;
    var w = try BundleWriter.init(&buf, 1_798_070_400, 42);

    // Forbidden keys (mixed case, synonyms).
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.power_prefs, "WiFi_PSK", "home-net"));
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.display_prefs, "kosync_AuthToken", "abc"));
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.bookmarks, "lan_pin", "123456"));
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.eq_presets, "api_key_cloud", "xyz"));
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.reading_stats, "ed25519_private_key", "raw"));

    // Forbidden payload patterns smuggled under an innocent key name.
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.display_prefs, "notes", "Authorization: Bearer eyJ123"));
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.power_prefs, "net", "wpa_psk=hunter2"));
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.highlights, "clip", "-----BEGIN PRIVATE KEY-----"));
    try std.testing.expectError(error.SecretDataForbidden, w.addSection(.bookmarks, "ref", "password=letmein"));
    try std.testing.expectEqual(@as(u16, 0), w.section_count);

    // Forged archive with valid CRC-32 smuggling a Wi-Fi PSK must ALSO fail on restore!
    var forged: [128]u8 = @splat(0);
    std.mem.writeInt(u32, forged[0..4], bundle_magic, .little);
    std.mem.writeInt(u16, forged[4..6], bundle_version, .little);
    std.mem.writeInt(u16, forged[8..10], 1, .little);
    const key = "innocent";
    const pl = "psk=supersecret99";
    var pos: usize = header_size;
    forged[pos] = @backingInt(SectionKind.power_prefs);
    std.mem.writeInt(u16, forged[pos + 2 ..][0..2], key.len, .little);
    std.mem.writeInt(u32, forged[pos + 4 ..][0..4], pl.len, .little);
    pos += section_header_size;
    @memcpy(forged[pos .. pos + key.len], key);
    pos += key.len;
    @memcpy(forged[pos .. pos + pl.len], pl);
    pos += pl.len;
    const crc = std.hash.Crc32.hash(forged[0..pos]);
    std.mem.writeInt(u32, forged[pos..][0..4], crc, .little);

    var r = try BundleReader.open(forged[0 .. pos + crc_size]);
    try std.testing.expectError(error.SecretDataForbidden, r.nextSection());
}

test "backup_bundle rejects crafted max-u32 payload_len without overflow and preserves reader pos on secret error" {
    var raw: [header_size + section_header_size + 4 + crc_size]u8 = @splat(0);
    std.mem.writeInt(u32, raw[0..4], bundle_magic, .little);
    std.mem.writeInt(u16, raw[4..6], bundle_version, .little);
    std.mem.writeInt(u16, raw[8..10], 1, .little);
    raw[header_size] = @backingInt(SectionKind.bookmarks);
    std.mem.writeInt(u16, raw[header_size + 2 ..][0..2], 4, .little);
    std.mem.writeInt(u32, raw[header_size + 4 ..][0..4], 0xFFFF_FFF8, .little);
    @memcpy(raw[header_size + section_header_size ..][0..4], "book");
    const crc_off = raw.len - crc_size;
    std.mem.writeInt(u32, raw[crc_off..][0..4], std.hash.Crc32.hash(raw[0..crc_off]), .little);
    var r = try BundleReader.open(&raw);
    try std.testing.expectError(error.Truncated, r.nextSection());

    var sec_raw: [header_size + section_header_size + 8 + 4 + crc_size]u8 = @splat(0);
    std.mem.writeInt(u32, sec_raw[0..4], bundle_magic, .little);
    std.mem.writeInt(u16, sec_raw[4..6], bundle_version, .little);
    std.mem.writeInt(u16, sec_raw[8..10], 1, .little);
    sec_raw[header_size] = @backingInt(SectionKind.power_prefs);
    std.mem.writeInt(u16, sec_raw[header_size + 2 ..][0..2], 8, .little);
    std.mem.writeInt(u32, sec_raw[header_size + 4 ..][0..4], 4, .little);
    @memcpy(sec_raw[header_size + section_header_size ..][0..8], "wifi_psk");
    @memcpy(sec_raw[header_size + section_header_size + 8 ..][0..4], "1234");
    const scrc = sec_raw.len - crc_size;
    std.mem.writeInt(u32, sec_raw[scrc..][0..4], std.hash.Crc32.hash(sec_raw[0..scrc]), .little);
    var r2 = try BundleReader.open(&sec_raw);
    const pos_before = r2.pos;
    try std.testing.expectError(error.SecretDataForbidden, r2.nextSection());
    try std.testing.expectEqual(pos_before, r2.pos);
    try std.testing.expectEqual(@as(u16, 1), r2.remaining_sections);
}
