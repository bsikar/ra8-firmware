//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap locale, unit, number, byte-size, sample-rate, and duration
//! formatting, RTL direction metadata (`TextDir` bridge), and high-contrast /
//! font-scale accessibility preference invariants for E-Ink reading and UI.

const std = @import("std");
const types = @import("types.zig");
const typography_mod = @import("typography.zig");
const theme_mod = @import("ui/theme.zig");

const Gray = types.Gray;
const TextDir = typography_mod.TextDir;
const Theme = theme_mod.Theme;
const ThemeMode = theme_mod.ThemeMode;

/// Accessibility font-scale & layout bounds (percentage of nominal size).
pub const MIN_FONT_SCALE_PCT: u16 = 75;
pub const MAX_FONT_SCALE_PCT: u16 = 250;
pub const DEFAULT_FONT_SCALE_PCT: u16 = 100;

pub const MIN_LINE_HEIGHT_PCT: u16 = 100;
pub const MAX_LINE_HEIGHT_PCT: u16 = 220;
pub const DEFAULT_LINE_HEIGHT_PCT: u16 = 135;

pub const MIN_MARGIN_PX: u16 = 8;
pub const MAX_MARGIN_PX: u16 = 128;
pub const DEFAULT_MARGIN_PX: u16 = 32;

/// Minimum 4-bit grayscale separation required for High-Contrast E-Ink mode.
pub const MIN_HIGH_CONTRAST_DELTA: u8 = 12;

/// Measurement unit preference.
pub const UnitSystem = enum(u8) {
    metric = 0,
    imperial = 1,
};

/// Duration presentation format.
pub const DurationStyle = enum(u8) {
    /// Clock timer format (`"03:45"`, `"1:02:05"`).
    clock = 0,
    /// Compact human units (`"45s"`, `"12m 30s"`, `"2h 15m"`, `"1d 4h"`).
    compact = 1,
};

/// Supported UI & reading locales with built-in RTL and number-format metadata.
pub const LocaleId = enum(u8) {
    en_US = 0,
    en_GB = 1,
    de_DE = 2,
    fr_FR = 3,
    es_ES = 4,
    ja_JP = 5,
    zh_CN = 6,
    ar_SA = 7,
    he_IL = 8,
    fa_IR = 9,

    pub fn info(self: LocaleId) LocaleInfo {
        return switch (self) {
            .en_US => .{
                .id = .en_US,
                .bcp47 = "en-US",
                .text_dir = .ltr,
                .decimal_sep = '.',
                .thousands_sep = ',',
                .space_before_percent = false,
                .default_units = .imperial,
                .default_24h_clock = false,
            },
            .en_GB => .{
                .id = .en_GB,
                .bcp47 = "en-GB",
                .text_dir = .ltr,
                .decimal_sep = '.',
                .thousands_sep = ',',
                .space_before_percent = false,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .de_DE => .{
                .id = .de_DE,
                .bcp47 = "de-DE",
                .text_dir = .ltr,
                .decimal_sep = ',',
                .thousands_sep = '.',
                .space_before_percent = true,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .fr_FR => .{
                .id = .fr_FR,
                .bcp47 = "fr-FR",
                .text_dir = .ltr,
                .decimal_sep = ',',
                .thousands_sep = ' ',
                .space_before_percent = true,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .es_ES => .{
                .id = .es_ES,
                .bcp47 = "es-ES",
                .text_dir = .ltr,
                .decimal_sep = ',',
                .thousands_sep = '.',
                .space_before_percent = false,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .ja_JP => .{
                .id = .ja_JP,
                .bcp47 = "ja-JP",
                .text_dir = .ltr,
                .decimal_sep = '.',
                .thousands_sep = ',',
                .space_before_percent = false,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .zh_CN => .{
                .id = .zh_CN,
                .bcp47 = "zh-CN",
                .text_dir = .ltr,
                .decimal_sep = '.',
                .thousands_sep = ',',
                .space_before_percent = false,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .ar_SA => .{
                .id = .ar_SA,
                .bcp47 = "ar-SA",
                .text_dir = .rtl,
                .decimal_sep = '.',
                .thousands_sep = ',',
                .space_before_percent = false,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .he_IL => .{
                .id = .he_IL,
                .bcp47 = "he-IL",
                .text_dir = .rtl,
                .decimal_sep = '.',
                .thousands_sep = ',',
                .space_before_percent = false,
                .default_units = .metric,
                .default_24h_clock = true,
            },
            .fa_IR => .{
                .id = .fa_IR,
                .bcp47 = "fa-IR",
                .text_dir = .rtl,
                .decimal_sep = '.',
                .thousands_sep = ',',
                .space_before_percent = false,
                .default_units = .metric,
                .default_24h_clock = true,
            },
        };
    }

    pub fn isRtl(self: LocaleId) bool {
        return self.info().isRtl();
    }

    pub fn textDir(self: LocaleId) TextDir {
        return self.info().text_dir;
    }

    /// Parse a BCP-47 tag or language prefix (`"en-US"`, `"de_DE"`, `"he"`, `"ar-EG"`).
    pub fn parseBcp47(tag: []const u8) ?LocaleId {
        if (tag.len < 2) return null;
        if (matchTag(tag, "en-us") or matchTag(tag, "en_us")) return .en_US;
        if (matchTag(tag, "en-gb") or matchTag(tag, "en_gb")) return .en_GB;
        if (matchTag(tag, "de-de") or matchTag(tag, "de_de")) return .de_DE;
        if (matchTag(tag, "fr-fr") or matchTag(tag, "fr_fr")) return .fr_FR;
        if (matchTag(tag, "es-es") or matchTag(tag, "es_es")) return .es_ES;
        if (matchTag(tag, "ja-jp") or matchTag(tag, "ja_jp")) return .ja_JP;
        if (matchTag(tag, "zh-cn") or matchTag(tag, "zh_cn")) return .zh_CN;
        if (matchTag(tag, "ar-sa") or matchTag(tag, "ar_sa")) return .ar_SA;
        if (matchTag(tag, "he-il") or matchTag(tag, "he_il")) return .he_IL;
        if (matchTag(tag, "fa-ir") or matchTag(tag, "fa_ir")) return .fa_IR;

        // Language-only prefix fallback (accepts "en", "ar-EG", "he", "iw", etc.).
        if (hasLangPrefix(tag, "en")) return .en_US;
        if (hasLangPrefix(tag, "de")) return .de_DE;
        if (hasLangPrefix(tag, "fr")) return .fr_FR;
        if (hasLangPrefix(tag, "es")) return .es_ES;
        if (hasLangPrefix(tag, "ja")) return .ja_JP;
        if (hasLangPrefix(tag, "zh")) return .zh_CN;
        if (hasLangPrefix(tag, "ar")) return .ar_SA;
        if (hasLangPrefix(tag, "he") or hasLangPrefix(tag, "iw")) return .he_IL;
        if (hasLangPrefix(tag, "fa")) return .fa_IR;
        return null;
    }
};

/// Immutable metadata descriptor for a `LocaleId`.
pub const LocaleInfo = struct {
    id: LocaleId,
    bcp47: []const u8,
    text_dir: TextDir,
    decimal_sep: u8,
    thousands_sep: u8,
    space_before_percent: bool,
    default_units: UnitSystem,
    default_24h_clock: bool,

    pub fn isRtl(self: LocaleInfo) bool {
        return self.text_dir == .rtl;
    }
};

// ---------------------------------------------------------------------------
// Zero-Heap Locale Formatting Helpers
// ---------------------------------------------------------------------------

/// Format signed 64-bit integer with locale thousands separators (`1,234,567`).
pub fn formatInt(locale: LocaleId, value: i64, buf: []u8) []const u8 {
    var pos: usize = 0;
    const info = locale.info();
    const mag: u64 = if (value < 0) blk: {
        appendByte(buf, &pos, '-');
        break :blk @intCast(-@as(i128, value));
    } else @intCast(value);

    appendGroupedU64(buf, &pos, mag, info.thousands_sep);
    return buf[0..pos];
}

/// Format fixed-point integer `scaled / 10^decimals` with locale separators.
pub fn formatFixed(locale: LocaleId, scaled: i64, decimals: u8, buf: []u8) []const u8 {
    var pos: usize = 0;
    const info = locale.info();
    const dec: u8 = @min(decimals, 6);

    const mag: u64 = if (scaled < 0) blk: {
        appendByte(buf, &pos, '-');
        break :blk @intCast(-@as(i128, scaled));
    } else @intCast(scaled);

    if (dec == 0) {
        appendGroupedU64(buf, &pos, mag, info.thousands_sep);
        return buf[0..pos];
    }

    const scale = pow10(dec);
    const whole = mag / scale;
    const frac = mag % scale;

    appendGroupedU64(buf, &pos, whole, info.thousands_sep);
    appendByte(buf, &pos, info.decimal_sep);

    var frac_buf: [6]u8 = @splat('0');
    var f = frac;
    var i: usize = dec;
    while (i > 0) {
        i -= 1;
        frac_buf[i] = @intCast('0' + (f % 10));
        f /= 10;
    }
    appendStr(buf, &pos, frac_buf[0..dec]);
    return buf[0..pos];
}

/// Format clamped percentage `0..100` respecting locale spacing (`"84%"` vs `"84 %"`).
pub fn formatPercent(locale: LocaleId, pct: u8, buf: []u8) []const u8 {
    var pos: usize = 0;
    const info = locale.info();
    appendU64(buf, &pos, @min(pct, 100));
    if (info.space_before_percent) appendByte(buf, &pos, ' ');
    appendByte(buf, &pos, '%');
    return buf[0..pos];
}

/// Format tenths of degrees Celsius (`temp_c_x10`) in metric (`C`) or imperial (`F`).
pub fn formatTemperature(
    locale: LocaleId,
    units: UnitSystem,
    temp_c_x10: i16,
    buf: []u8,
) []const u8 {
    var pos: usize = 0;
    var tmp: [24]u8 = @splat(0);
    switch (units) {
        .metric => {
            const num = formatFixed(locale, temp_c_x10, 1, &tmp);
            appendStr(buf, &pos, num);
            appendStr(buf, &pos, " C");
        },
        .imperial => {
            const c32: i32 = temp_c_x10;
            const numer: i32 = c32 * 9;
            const rounded: i32 = if (numer >= 0) @divTrunc(numer + 2, 5) else @divTrunc(numer - 2, 5);
            const f_x10: i32 = rounded + 320;
            const num = formatFixed(locale, f_x10, 1, &tmp);
            appendStr(buf, &pos, num);
            appendStr(buf, &pos, " F");
        },
    }
    return buf[0..pos];
}

/// Format byte sizes in compact binary units (`B`, `KB`, `MB`, `GB`) using locale decimal sep.
pub fn formatBytes(locale: LocaleId, bytes: u64, buf: []u8) []const u8 {
    var pos: usize = 0;
    if (bytes < 1024) {
        appendU64(buf, &pos, bytes);
        appendStr(buf, &pos, " B");
        return buf[0..pos];
    }

    const kb: u64 = 1024;
    const mb: u64 = kb * 1024;
    const gb: u64 = mb * 1024;

    var unit: []const u8 = " KB";
    var divisor: u64 = kb;
    if (bytes >= gb) {
        unit = " GB";
        divisor = gb;
    } else if (bytes >= mb) {
        unit = " MB";
        divisor = mb;
    }

    // Tenths with rounding, clamped to prevent u64 overflow on huge values.
    const whole = bytes / divisor;
    const rem = bytes % divisor;
    const tenths: u64 = (rem * 10 + divisor / 2) / divisor;
    const scaled: i64 = @intCast(@min((whole *| 10) +| tenths, @as(u64, std.math.maxInt(i64))));

    var tmp: [32]u8 = @splat(0);
    const num = formatFixed(locale, scaled, 1, &tmp);
    appendStr(buf, &pos, num);
    appendStr(buf, &pos, unit);
    return buf[0..pos];
}

/// Format audio sample rate in Hz (`44100` -> `"44.1 kHz"`, `96000` -> `"96 kHz"`).
pub fn formatSampleRate(locale: LocaleId, hz: u32, buf: []u8) []const u8 {
    var pos: usize = 0;
    if (hz < 1000) {
        appendU64(buf, &pos, hz);
        appendStr(buf, &pos, " Hz");
        return buf[0..pos];
    }
    if (hz % 1000 == 0) {
        appendU64(buf, &pos, hz / 1000);
        appendStr(buf, &pos, " kHz");
        return buf[0..pos];
    }
    const khz_x10: i64 = @intCast((@as(u64, hz) + 50) / 100);
    var tmp: [24]u8 = @splat(0);
    appendStr(buf, &pos, formatFixed(locale, khz_x10, 1, &tmp));
    appendStr(buf, &pos, " kHz");
    return buf[0..pos];
}

/// Format elapsed or remaining duration in `clock` or `compact` style.
pub fn formatDuration(seconds: u64, style: DurationStyle, buf: []u8) []const u8 {
    var pos: usize = 0;
    switch (style) {
        .clock => {
            const hrs = seconds / 3600;
            const mins = (seconds % 3600) / 60;
            const secs = seconds % 60;
            if (hrs > 0) {
                appendU64(buf, &pos, hrs);
                appendByte(buf, &pos, ':');
                appendTwoDigit(buf, &pos, @intCast(mins));
                appendByte(buf, &pos, ':');
                appendTwoDigit(buf, &pos, @intCast(secs));
            } else {
                appendTwoDigit(buf, &pos, @intCast(mins));
                appendByte(buf, &pos, ':');
                appendTwoDigit(buf, &pos, @intCast(secs));
            }
        },
        .compact => {
            if (seconds < 60) {
                appendU64(buf, &pos, seconds);
                appendByte(buf, &pos, 's');
            } else if (seconds < 3600) {
                const mins = seconds / 60;
                const secs = seconds % 60;
                appendU64(buf, &pos, mins);
                appendByte(buf, &pos, 'm');
                if (secs > 0) {
                    appendByte(buf, &pos, ' ');
                    appendU64(buf, &pos, secs);
                    appendByte(buf, &pos, 's');
                }
            } else if (seconds < 86_400) {
                const hrs = seconds / 3600;
                const mins = (seconds % 3600) / 60;
                appendU64(buf, &pos, hrs);
                appendByte(buf, &pos, 'h');
                if (mins > 0) {
                    appendByte(buf, &pos, ' ');
                    appendU64(buf, &pos, mins);
                    appendByte(buf, &pos, 'm');
                }
            } else {
                const days = seconds / 86_400;
                const hrs = (seconds % 86_400) / 3600;
                appendU64(buf, &pos, days);
                appendByte(buf, &pos, 'd');
                if (hrs > 0) {
                    appendByte(buf, &pos, ' ');
                    appendU64(buf, &pos, hrs);
                    appendByte(buf, &pos, 'h');
                }
            }
        },
    }
    return buf[0..pos];
}

// ---------------------------------------------------------------------------
// High-Contrast & Font-Scale Accessibility Preference Invariants
// ---------------------------------------------------------------------------

/// Absolute 4-bit grayscale contrast difference (`0..15`).
pub fn contrastDelta(a: Gray, b: Gray) u8 {
    return if (a >= b) @as(u8, a - b) else @as(u8, b - a);
}

/// True when `theme` satisfies E-Ink high-contrast readability invariants.
pub fn meetsHighContrast(theme: *const Theme) bool {
    return contrastDelta(theme.fg, theme.bg) >= 14 and
        contrastDelta(theme.muted, theme.bg) >= MIN_HIGH_CONTRAST_DELTA and
        contrastDelta(theme.border, theme.bg) >= 14 and
        contrastDelta(theme.highlight_fg, theme.highlight_bg) >= 14;
}

/// User locale, readability, and accessibility preferences with strict bounds.
pub const DisplayPrefs = struct {
    locale: LocaleId = .en_US,
    unit_system: ?UnitSystem = null,
    clock_24h: ?bool = null,
    theme_mode: ThemeMode = .light,
    high_contrast: bool = false,
    bold_ui_text: bool = false,
    reduce_partial_flashes: bool = false,
    font_scale_pct: u16 = DEFAULT_FONT_SCALE_PCT,
    line_height_pct: u16 = DEFAULT_LINE_HEIGHT_PCT,
    margin_px: u16 = DEFAULT_MARGIN_PX,

    /// Enforce all font-scale, line-height, and margin invariants deterministically.
    pub fn sanitize(self: DisplayPrefs) DisplayPrefs {
        var out = self;
        out.font_scale_pct = std.math.clamp(out.font_scale_pct, MIN_FONT_SCALE_PCT, MAX_FONT_SCALE_PCT);
        out.line_height_pct = std.math.clamp(out.line_height_pct, MIN_LINE_HEIGHT_PCT, MAX_LINE_HEIGHT_PCT);
        out.margin_px = std.math.clamp(out.margin_px, MIN_MARGIN_PX, MAX_MARGIN_PX);

        // Large-print invariant: prevent vertical glyph overlap at >= 175% font scale.
        if (out.font_scale_pct >= 175 and out.line_height_pct < 120) {
            out.line_height_pct = 120;
        }
        return out;
    }

    /// True if all accessibility and typography bounds hold without clamping.
    pub fn isValid(self: *const DisplayPrefs) bool {
        const clean = self.sanitize();
        return std.meta.eql(self.*, clean);
    }

    pub fn effectiveUnits(self: *const DisplayPrefs) UnitSystem {
        return self.unit_system orelse self.locale.info().default_units;
    }

    pub fn effective24hClock(self: *const DisplayPrefs) bool {
        return self.clock_24h orelse self.locale.info().default_24h_clock;
    }

    pub fn textDir(self: *const DisplayPrefs) TextDir {
        return self.locale.textDir();
    }

    pub fn isRtl(self: *const DisplayPrefs) bool {
        return self.locale.isRtl();
    }

    /// Scale a nominal pixel font size according to sanitized `font_scale_pct`.
    pub fn scaledFontPx(self: *const DisplayPrefs, base_px: u16) u16 {
        const clean = self.sanitize();
        const scaled: u32 = (@as(u32, base_px) * @as(u32, clean.font_scale_pct) + 50) / 100;
        return @intCast(std.math.clamp(scaled, 8, 128));
    }

    /// Compute scaled line height in pixels, guaranteeing `line_px >= font_px`.
    pub fn scaledLineHeightPx(self: *const DisplayPrefs, base_px: u16) u16 {
        const clean = self.sanitize();
        const font_px = clean.scaledFontPx(base_px);
        const lh: u32 = (@as(u32, font_px) * @as(u32, clean.line_height_pct) + 50) / 100;
        return @intCast(@max(@as(u32, font_px), @min(lh, 256)));
    }

    /// Build a `fw_os.ui.Theme` honoring `theme_mode`, `high_contrast`, and `font_scale_pct`.
    pub fn effectiveTheme(self: *const DisplayPrefs) Theme {
        const clean = self.sanitize();
        var t = Theme.forMode(clean.theme_mode);
        t.font_scale = fontScaleStep(clean.font_scale_pct);

        if (clean.high_contrast) {
            switch (clean.theme_mode) {
                .light => {
                    t.bg = types.WHITE;
                    t.surface = types.WHITE;
                    t.surface_alt = 14;
                    t.fg = types.BLACK;
                    t.muted = 2;
                    t.accent = types.BLACK;
                    t.border = types.BLACK;
                    t.highlight_bg = types.BLACK;
                    t.highlight_fg = types.WHITE;
                },
                .dark => {
                    t.bg = types.BLACK;
                    t.surface = types.BLACK;
                    t.surface_alt = 1;
                    t.fg = types.WHITE;
                    t.muted = 13;
                    t.accent = types.WHITE;
                    t.border = types.WHITE;
                    t.highlight_bg = types.WHITE;
                    t.highlight_fg = types.BLACK;
                },
            }
        }

        return t;
    }
};

// ---------------------------------------------------------------------------
// Internal Helpers
// ---------------------------------------------------------------------------

fn fontScaleStep(pct: u16) u8 {
    if (pct < 90) return 1;
    if (pct < 140) return 2;
    if (pct < 190) return 3;
    return 4;
}

fn pow10(exp: u8) u64 {
    const clamped = @min(exp, 19);
    var acc: u64 = 1;
    var i: u8 = 0;
    while (i < clamped) : (i += 1) acc *= 10;
    return acc;
}

fn appendByte(buf: []u8, pos: *usize, b: u8) void {
    if (pos.* < buf.len) {
        buf[pos.*] = b;
        pos.* += 1;
    }
}

fn appendStr(buf: []u8, pos: *usize, s: []const u8) void {
    const avail = if (buf.len > pos.*) buf.len - pos.* else 0;
    const n = @min(avail, s.len);
    @memcpy(buf[pos.* .. pos.* + n], s[0..n]);
    pos.* += n;
}

fn appendTwoDigit(buf: []u8, pos: *usize, value: u8) void {
    appendByte(buf, pos, '0' + (value / 10) % 10);
    appendByte(buf, pos, '0' + (value % 10));
}

fn appendU64(buf: []u8, pos: *usize, value: u64) void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        appendByte(buf, pos, '0');
        return;
    }
    while (v > 0 and n < tmp.len) : (n += 1) {
        tmp[n] = @intCast('0' + (v % 10));
        v /= 10;
    }
    while (n > 0) {
        n -= 1;
        appendByte(buf, pos, tmp[n]);
    }
}

fn appendGroupedU64(buf: []u8, pos: *usize, value: u64, sep: u8) void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        appendByte(buf, pos, '0');
        return;
    }
    while (v > 0 and n < tmp.len) : (n += 1) {
        tmp[n] = @intCast('0' + (v % 10));
        v /= 10;
    }
    var i: usize = n;
    while (i > 0) {
        i -= 1;
        appendByte(buf, pos, tmp[i]);
        if (i > 0 and i % 3 == 0) {
            appendByte(buf, pos, sep);
        }
    }
}

fn asciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn matchTag(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (asciiLower(ca) != asciiLower(cb)) return false;
    }
    return true;
}

fn hasLangPrefix(tag: []const u8, lang: []const u8) bool {
    if (tag.len < lang.len) return false;
    for (0..lang.len) |i| {
        if (asciiLower(tag[i]) != asciiLower(lang[i])) return false;
    }
    if (tag.len == lang.len) return true;
    return tag[lang.len] == '-' or tag[lang.len] == '_';
}

test "locale pow10, formatInt, formatFixed, and formatBytes handle extreme inputs safely" {
    try std.testing.expectEqual(@as(u64, 10_000_000_000_000_000_000), pow10(255));
    var buf: [48]u8 = undefined;
    const min_s = formatInt(.en_US, std.math.minInt(i64), &buf);
    try std.testing.expect(min_s.len > 0 and min_s[0] == '-');
    const max_b = formatBytes(.en_US, std.math.maxInt(u64), &buf);
    try std.testing.expect(std.mem.endsWith(u8, max_b, " GB"));
    const fx = formatFixed(.en_US, 1234567, 255, &buf);
    try std.testing.expectEqualStrings("1.234567", fx);
}

const os = @import("fw_os.zig");
const locale_mod = @This();

test "BCP-47 locale parsing and RTL direction metadata" {
    try std.testing.expectEqual(LocaleId.en_US, LocaleId.parseBcp47("en-US").?);
    try std.testing.expectEqual(LocaleId.de_DE, LocaleId.parseBcp47("de_de").?);
    try std.testing.expectEqual(LocaleId.ar_SA, LocaleId.parseBcp47("ar-EG").?);
    try std.testing.expectEqual(LocaleId.he_IL, LocaleId.parseBcp47("he").?);
    try std.testing.expectEqual(LocaleId.he_IL, LocaleId.parseBcp47("iw-IL").?);
    try std.testing.expectEqual(LocaleId.fa_IR, LocaleId.parseBcp47("fa-IR").?);
    try std.testing.expectEqual(@as(?LocaleId, null), LocaleId.parseBcp47("xx"));

    // RTL locales map to typography.TextDir.rtl; LTR locales map to .ltr.
    try std.testing.expect(LocaleId.ar_SA.isRtl());
    try std.testing.expect(LocaleId.he_IL.isRtl());
    try std.testing.expect(LocaleId.fa_IR.isRtl());
    try std.testing.expectEqual(os.TextDir.rtl, LocaleId.he_IL.textDir());

    try std.testing.expect(!LocaleId.en_US.isRtl());
    try std.testing.expect(!LocaleId.ja_JP.isRtl());
    try std.testing.expectEqual(os.TextDir.ltr, LocaleId.en_US.textDir());
    try std.testing.expectEqual(os.UnitSystem.imperial, LocaleId.en_US.info().default_units);
    try std.testing.expectEqual(os.UnitSystem.metric, LocaleId.de_DE.info().default_units);
}

test "locale integer, fixed-point, percent, temperature, byte, and sample-rate formatting" {
    var buf: [64]u8 = @splat(0);

    try std.testing.expectEqualStrings("1,234,567", locale_mod.formatInt(.en_US, 1_234_567, &buf));
    try std.testing.expectEqualStrings("1.234.567", locale_mod.formatInt(.de_DE, 1_234_567, &buf));
    try std.testing.expectEqualStrings("1 234 567", locale_mod.formatInt(.fr_FR, 1_234_567, &buf));
    try std.testing.expectEqualStrings("-42", locale_mod.formatInt(.en_US, -42, &buf));
    try std.testing.expectEqualStrings("0", locale_mod.formatInt(.en_US, 0, &buf));

    try std.testing.expectEqualStrings("1,234.50", locale_mod.formatFixed(.en_US, 123_450, 2, &buf));
    try std.testing.expectEqualStrings("1.234,50", locale_mod.formatFixed(.de_DE, 123_450, 2, &buf));
    try std.testing.expectEqualStrings("-0.05", locale_mod.formatFixed(.en_US, -5, 2, &buf));

    try std.testing.expectEqualStrings("84%", locale_mod.formatPercent(.en_US, 84, &buf));
    try std.testing.expectEqualStrings("84 %", locale_mod.formatPercent(.fr_FR, 84, &buf));
    try std.testing.expectEqualStrings("100%", locale_mod.formatPercent(.en_US, 180, &buf));

    // Temperature conversion (metric C vs imperial F, including freezing & sub-zero).
    try std.testing.expectEqualStrings("36.5 C", locale_mod.formatTemperature(.en_US, .metric, 365, &buf));
    try std.testing.expectEqualStrings("36,5 C", locale_mod.formatTemperature(.de_DE, .metric, 365, &buf));
    try std.testing.expectEqualStrings("97.7 F", locale_mod.formatTemperature(.en_US, .imperial, 365, &buf));
    try std.testing.expectEqualStrings("32.0 F", locale_mod.formatTemperature(.en_US, .imperial, 0, &buf));
    try std.testing.expectEqualStrings("-4.0 F", locale_mod.formatTemperature(.en_US, .imperial, -200, &buf));

    // Byte sizes and audio sample rates.
    try std.testing.expectEqualStrings("512 B", locale_mod.formatBytes(.en_US, 512, &buf));
    try std.testing.expectEqualStrings("1.5 KB", locale_mod.formatBytes(.en_US, 1536, &buf));
    try std.testing.expectEqualStrings("1,5 KB", locale_mod.formatBytes(.de_DE, 1536, &buf));
    try std.testing.expectEqualStrings("2.0 MB", locale_mod.formatBytes(.en_US, 2 * 1024 * 1024, &buf));
    try std.testing.expectEqualStrings("1.5 GB", locale_mod.formatBytes(.en_US, 1536 * 1024 * 1024, &buf));

    try std.testing.expectEqualStrings("44.1 kHz", locale_mod.formatSampleRate(.en_US, 44_100, &buf));
    try std.testing.expectEqualStrings("44,1 kHz", locale_mod.formatSampleRate(.de_DE, 44_100, &buf));
    try std.testing.expectEqualStrings("192 kHz", locale_mod.formatSampleRate(.en_US, 192_000, &buf));
}

test "duration formatting in clock and compact styles" {
    var buf: [32]u8 = @splat(0);

    try std.testing.expectEqualStrings("00:00", locale_mod.formatDuration(0, .clock, &buf));
    try std.testing.expectEqualStrings("03:45", locale_mod.formatDuration(225, .clock, &buf));
    try std.testing.expectEqualStrings("1:02:05", locale_mod.formatDuration(3725, .clock, &buf));

    try std.testing.expectEqualStrings("45s", locale_mod.formatDuration(45, .compact, &buf));
    try std.testing.expectEqualStrings("12m 30s", locale_mod.formatDuration(750, .compact, &buf));
    try std.testing.expectEqualStrings("2h 15m", locale_mod.formatDuration(8100, .compact, &buf));
    try std.testing.expectEqualStrings("1d 4h", locale_mod.formatDuration(100_800, .compact, &buf));
}

test "high-contrast and font-scale preference invariants clamp and satisfy contrast delta" {
    // Out-of-range preferences fail isValid() and are sanitized deterministically.
    const raw = DisplayPrefs{
        .locale = .ar_SA,
        .theme_mode = .light,
        .high_contrast = true,
        .font_scale_pct = 999,
        .line_height_pct = 100,
        .margin_px = 2,
    };
    try std.testing.expect(!raw.isValid());
    const clean = raw.sanitize();
    try std.testing.expect(clean.isValid());
    try std.testing.expectEqual(locale_mod.MAX_FONT_SCALE_PCT, clean.font_scale_pct);
    try std.testing.expectEqual(@as(u16, 120), clean.line_height_pct); // large-print guard
    try std.testing.expectEqual(locale_mod.MIN_MARGIN_PX, clean.margin_px);
    try std.testing.expect(clean.isRtl());
    try std.testing.expectEqual(os.UnitSystem.metric, clean.effectiveUnits());

    // Scaled font and line-height monotonicity & clamping.
    const px = clean.scaledFontPx(20);
    try std.testing.expectEqual(@as(u16, 50), px);
    try std.testing.expect(clean.scaledLineHeightPx(20) >= px);

    // High-contrast themes satisfy >= 12/14 grayscale separation in both Light and Dark modes.
    const hc_light = clean.effectiveTheme();
    try std.testing.expect(locale_mod.meetsHighContrast(&hc_light));
    try std.testing.expectEqual(@as(u8, 4), hc_light.font_scale);

    var dark_prefs = clean;
    dark_prefs.theme_mode = .dark;
    const hc_dark = dark_prefs.effectiveTheme();
    try std.testing.expect(locale_mod.meetsHighContrast(&hc_dark));
    try std.testing.expectEqual(os.BLACK, hc_dark.bg);
    try std.testing.expectEqual(os.WHITE, hc_dark.fg);
}
