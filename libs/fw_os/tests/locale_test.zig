//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os.locale`: BCP-47 parsing & RTL direction metadata,
//! locale number/unit/byte/sample-rate/duration formatting, and high-contrast /
//! font-scale preference invariants.

const std = @import("std");
const os = @import("fw_os");

const LocaleId = os.LocaleId;
const DisplayPrefs = os.DisplayPrefs;
const locale = os.locale;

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

    try std.testing.expectEqualStrings("1,234,567", locale.formatInt(.en_US, 1_234_567, &buf));
    try std.testing.expectEqualStrings("1.234.567", locale.formatInt(.de_DE, 1_234_567, &buf));
    try std.testing.expectEqualStrings("1 234 567", locale.formatInt(.fr_FR, 1_234_567, &buf));
    try std.testing.expectEqualStrings("-42", locale.formatInt(.en_US, -42, &buf));
    try std.testing.expectEqualStrings("0", locale.formatInt(.en_US, 0, &buf));

    try std.testing.expectEqualStrings("1,234.50", locale.formatFixed(.en_US, 123_450, 2, &buf));
    try std.testing.expectEqualStrings("1.234,50", locale.formatFixed(.de_DE, 123_450, 2, &buf));
    try std.testing.expectEqualStrings("-0.05", locale.formatFixed(.en_US, -5, 2, &buf));

    try std.testing.expectEqualStrings("84%", locale.formatPercent(.en_US, 84, &buf));
    try std.testing.expectEqualStrings("84 %", locale.formatPercent(.fr_FR, 84, &buf));
    try std.testing.expectEqualStrings("100%", locale.formatPercent(.en_US, 180, &buf));

    // Temperature conversion (metric C vs imperial F, including freezing & sub-zero).
    try std.testing.expectEqualStrings("36.5 C", locale.formatTemperature(.en_US, .metric, 365, &buf));
    try std.testing.expectEqualStrings("36,5 C", locale.formatTemperature(.de_DE, .metric, 365, &buf));
    try std.testing.expectEqualStrings("97.7 F", locale.formatTemperature(.en_US, .imperial, 365, &buf));
    try std.testing.expectEqualStrings("32.0 F", locale.formatTemperature(.en_US, .imperial, 0, &buf));
    try std.testing.expectEqualStrings("-4.0 F", locale.formatTemperature(.en_US, .imperial, -200, &buf));

    // Byte sizes and audio sample rates.
    try std.testing.expectEqualStrings("512 B", locale.formatBytes(.en_US, 512, &buf));
    try std.testing.expectEqualStrings("1.5 KB", locale.formatBytes(.en_US, 1536, &buf));
    try std.testing.expectEqualStrings("1,5 KB", locale.formatBytes(.de_DE, 1536, &buf));
    try std.testing.expectEqualStrings("2.0 MB", locale.formatBytes(.en_US, 2 * 1024 * 1024, &buf));
    try std.testing.expectEqualStrings("1.5 GB", locale.formatBytes(.en_US, 1536 * 1024 * 1024, &buf));

    try std.testing.expectEqualStrings("44.1 kHz", locale.formatSampleRate(.en_US, 44_100, &buf));
    try std.testing.expectEqualStrings("44,1 kHz", locale.formatSampleRate(.de_DE, 44_100, &buf));
    try std.testing.expectEqualStrings("192 kHz", locale.formatSampleRate(.en_US, 192_000, &buf));
}

test "duration formatting in clock and compact styles" {
    var buf: [32]u8 = @splat(0);

    try std.testing.expectEqualStrings("00:00", locale.formatDuration(0, .clock, &buf));
    try std.testing.expectEqualStrings("03:45", locale.formatDuration(225, .clock, &buf));
    try std.testing.expectEqualStrings("1:02:05", locale.formatDuration(3725, .clock, &buf));

    try std.testing.expectEqualStrings("45s", locale.formatDuration(45, .compact, &buf));
    try std.testing.expectEqualStrings("12m 30s", locale.formatDuration(750, .compact, &buf));
    try std.testing.expectEqualStrings("2h 15m", locale.formatDuration(8100, .compact, &buf));
    try std.testing.expectEqualStrings("1d 4h", locale.formatDuration(100_800, .compact, &buf));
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
    try std.testing.expectEqual(locale.MAX_FONT_SCALE_PCT, clean.font_scale_pct);
    try std.testing.expectEqual(@as(u16, 120), clean.line_height_pct); // large-print guard
    try std.testing.expectEqual(locale.MIN_MARGIN_PX, clean.margin_px);
    try std.testing.expect(clean.isRtl());
    try std.testing.expectEqual(os.UnitSystem.metric, clean.effectiveUnits());

    // Scaled font and line-height monotonicity & clamping.
    const px = clean.scaledFontPx(20);
    try std.testing.expectEqual(@as(u16, 50), px);
    try std.testing.expect(clean.scaledLineHeightPx(20) >= px);

    // High-contrast themes satisfy >= 12/14 grayscale separation in both Light and Dark modes.
    const hc_light = clean.effectiveTheme();
    try std.testing.expect(locale.meetsHighContrast(&hc_light));
    try std.testing.expectEqual(@as(u8, 4), hc_light.font_scale);

    var dark_prefs = clean;
    dark_prefs.theme_mode = .dark;
    const hc_dark = dark_prefs.effectiveTheme();
    try std.testing.expect(locale.meetsHighContrast(&hc_dark));
    try std.testing.expectEqual(os.BLACK, hc_dark.bg);
    try std.testing.expectEqual(os.WHITE, hc_dark.fg);
}
