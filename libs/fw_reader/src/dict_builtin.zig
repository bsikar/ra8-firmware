//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compact built-in StarDict-style English and JMdict-style Japanese seed
//! dictionary tables for tests, host benchmarks, and freestanding verification.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");
const dt = @import("dict_trie.zig");

pub const DictEntry = dt.DictEntry;
pub const Dictionary = dt.Dictionary;
pub const DictError = dt.DictError;

/// Built-in StarDict-style English vocabulary subset (32 entries).
pub const en_entries = [_]DictEntry{
    .{ .headword = "algorithm", .reading = "/al-go-rithm/", .pos = .noun, .freq_rank = 320, .gloss = "a finite sequence of rigorous instructions" },
    .{ .headword = "algorithmic", .reading = "/al-go-rith-mik/", .pos = .adjective, .freq_rank = 610, .gloss = "relating to or using an algorithm" },
    .{ .headword = "annotation", .reading = "/an-o-tay-shun/", .pos = .noun, .freq_rank = 490, .gloss = "a note or highlight added to a book" },
    .{ .headword = "architecture", .reading = "/ar-ki-tek-cher/", .pos = .noun, .freq_rank = 240, .gloss = "the conceptual structure of a system" },
    .{ .headword = "archive", .reading = "/ar-kyv/", .pos = .noun, .freq_rank = 290, .gloss = "a collection of packaged files or records" },
    .{ .headword = "bookmark", .reading = "/buk-mark/", .pos = .noun, .freq_rank = 380, .gloss = "a saved position inside a document" },
    .{ .headword = "cache", .reading = "/kash/", .pos = .noun, .freq_rank = 260, .gloss = "a fast bounded store of recently used data" },
    .{ .headword = "chapter", .reading = "/chap-ter/", .pos = .noun, .freq_rank = 140, .gloss = "a main division of a book" },
    .{ .headword = "cortex", .reading = "/kor-teks/", .pos = .noun, .freq_rank = 540, .gloss = "outer layer or Arm Cortex processor core" },
    .{ .headword = "dictionary", .reading = "/dik-shu-ner-i/", .pos = .noun, .freq_rank = 210, .gloss = "a reference list of words with definitions" },
    .{ .headword = "document", .reading = "/dok-yu-ment/", .pos = .noun, .freq_rank = 120, .gloss = "a written or illustrated work" },
    .{ .headword = "ephemeral", .reading = "/i-fem-er-al/", .pos = .adjective, .freq_rank = 420, .gloss = "lasting for a very short time" },
    .{ .headword = "filter", .reading = "/fil-ter/", .pos = .noun, .freq_rank = 230, .gloss = "a stream decoder or signal stage" },
    .{ .headword = "firmware", .reading = "/ferm-wer/", .pos = .noun, .freq_rank = 310, .gloss = "embedded software stored in non-volatile memory" },
    .{ .headword = "glyph", .reading = "/glif/", .pos = .noun, .freq_rank = 580, .gloss = "a visual representation of a character" },
    .{ .headword = "hyphenation", .reading = "/hy-fe-nay-shun/", .pos = .noun, .freq_rank = 690, .gloss = "breaking words across lines with hyphens" },
    .{ .headword = "justification", .reading = "/jus-ti-fi-kay-shun/", .pos = .noun, .freq_rank = 410, .gloss = "aligning text cleanly to both margins" },
    .{ .headword = "kerning", .reading = "/ker-ning/", .pos = .noun, .freq_rank = 730, .gloss = "spacing adjustment between adjacent glyph pairs" },
    .{ .headword = "layer", .reading = "/lay-er/", .pos = .noun, .freq_rank = 190, .gloss = "a separated foreground or background plane" },
    .{ .headword = "library", .reading = "/lai-brer-i/", .pos = .noun, .freq_rank = 180, .gloss = "a curated collection of books or modules" },
    .{ .headword = "margin", .reading = "/mar-jin/", .pos = .noun, .freq_rank = 250, .gloss = "the blank border surrounding page content" },
    .{ .headword = "page", .reading = "/payj/", .pos = .noun, .freq_rank = 80, .gloss = "one side of a leaf in a publication" },
    .{ .headword = "parse", .reading = "/pars/", .pos = .verb, .freq_rank = 340, .gloss = "analyze structured text or binary bytes" },
    .{ .headword = "read", .reading = "/ri:d/", .pos = .verb, .freq_rank = 45, .gloss = "look at and comprehend written text" },
    .{ .headword = "reader", .reading = "/ri:-der/", .pos = .noun, .freq_rank = 200, .gloss = "a person or device for reading publications" },
    .{ .headword = "render", .reading = "/ren-der/", .pos = .verb, .freq_rank = 270, .gloss = "rasterize document elements into pixels" },
    .{ .headword = "scan", .reading = "/skan/", .pos = .verb, .freq_rank = 285, .gloss = "digitize printed pages into raster images" },
    .{ .headword = "stream", .reading = "/stri:m/", .pos = .noun, .freq_rank = 175, .gloss = "a sequential flow of encoded bytes" },
    .{ .headword = "text", .reading = "/tekst/", .pos = .noun, .freq_rank = 95, .gloss = "written words forming a body of content" },
    .{ .headword = "tile", .reading = "/tyl/", .pos = .noun, .freq_rank = 360, .gloss = "a rectangular sub-region of a rendered page" },
    .{ .headword = "typography", .reading = "/ty-pog-ra-fi/", .pos = .noun, .freq_rank = 510, .gloss = "the art and technique of arranging type" },
    .{ .headword = "vector", .reading = "/vek-ter/", .pos = .noun, .freq_rank = 305, .gloss = "resolution-independent geometric path data" },
    .{ .headword = "wavelet", .reading = "/wayv-let/", .pos = .noun, .freq_rank = 780, .gloss = "localized oscillatory basis function used in IW44" },
    .{ .headword = "write", .reading = "/ryt/", .pos = .verb, .freq_rank = 60, .gloss = "record characters onto a medium" },
};

/// Built-in JMdict-style Japanese vocabulary subset (24 entries).
pub const ja_entries = [_]DictEntry{
    .{ .headword = "本", .reading = "ほん", .pos = .noun, .freq_rank = 15, .gloss = "book; volume" },
    .{ .headword = "読書", .reading = "どくしょ", .pos = .noun, .freq_rank = 120, .gloss = "reading (books)" },
    .{ .headword = "図書館", .reading = "としょかん", .pos = .noun, .freq_rank = 145, .gloss = "library" },
    .{ .headword = "文学", .reading = "ぶんがく", .pos = .noun, .freq_rank = 170, .gloss = "literature" },
    .{ .headword = "小説", .reading = "しょうせつ", .pos = .noun, .freq_rank = 130, .gloss = "novel; story" },
    .{ .headword = "漫画", .reading = "まんが", .pos = .noun, .freq_rank = 110, .gloss = "manga; comic" },
    .{ .headword = "辞書", .reading = "じしょ", .pos = .noun, .freq_rank = 160, .gloss = "dictionary" },
    .{ .headword = "縦書き", .reading = "たてがき", .pos = .noun, .freq_rank = 420, .gloss = "vertical writing (vertical-rl)" },
    .{ .headword = "振り仮名", .reading = "ふりがな", .pos = .noun, .freq_rank = 460, .gloss = "furigana; ruby reading aid" },
    .{ .headword = "禁則処理", .reading = "きんそくしょり", .pos = .noun, .freq_rank = 680, .gloss = "kinsoku shori line-breaking rules" },
    .{ .headword = "日本", .reading = "にほん", .pos = .noun, .freq_rank = 20, .gloss = "Japan" },
    .{ .headword = "日本語", .reading = "にほんご", .pos = .noun, .freq_rank = 65, .gloss = "Japanese language" },
    .{ .headword = "文字", .reading = "もじ", .pos = .noun, .freq_rank = 95, .gloss = "character; letter; glyph" },
    .{ .headword = "漢字", .reading = "かんじ", .pos = .noun, .freq_rank = 105, .gloss = "kanji; Chinese characters" },
    .{ .headword = "頁", .reading = "ページ", .pos = .noun, .freq_rank = 180, .gloss = "page" },
    .{ .headword = "章", .reading = "しょう", .pos = .noun, .freq_rank = 190, .gloss = "chapter; section" },
    .{ .headword = "栞", .reading = "しおり", .pos = .noun, .freq_rank = 380, .gloss = "bookmark" },
    .{ .headword = "読む", .reading = "よむ", .pos = .verb, .freq_rank = 85, .gloss = "to read" },
    .{ .headword = "書く", .reading = "かく", .pos = .verb, .freq_rank = 75, .gloss = "to write" },
    .{ .headword = "食べる", .reading = "たべる", .pos = .verb, .freq_rank = 90, .gloss = "to eat" },
    .{ .headword = "見る", .reading = "みる", .pos = .verb, .freq_rank = 50, .gloss = "to see; to look at" },
    .{ .headword = "美しい", .reading = "うつくしい", .pos = .adjective, .freq_rank = 140, .gloss = "beautiful" },
    .{ .headword = "速い", .reading = "はやい", .pos = .adjective, .freq_rank = 155, .gloss = "fast; quick" },
    .{ .headword = "電子書籍", .reading = "でんししょせき", .pos = .noun, .freq_rank = 340, .gloss = "e-book; electronic publication" },
};

/// Build the built-in English `RAD1` image into `out_blob`.
pub fn buildBuiltinEnglish(out_blob: []u8) DictError!usize {
    var builder: dt.TrieBuilder(256, 4096) = .{};
    return builder.build(.en, true, &en_entries, out_blob);
}

/// Build the built-in Japanese `RAD1` image into `out_blob`.
pub fn buildBuiltinJapanese(out_blob: []u8) DictError!usize {
    var builder: dt.TrieBuilder(256, 4096) = .{};
    return builder.build(.ja, false, &ja_entries, out_blob);
}

// --- tests ---

test "buildBuiltinEnglish and buildBuiltinJapanese open and resolve entries" {
    var en_blob: [8192]u8 = @splat(0);
    const en_len = try buildBuiltinEnglish(&en_blob);
    const en_dict = try Dictionary.open(en_blob[0..en_len]);

    var ja_blob: [8192]u8 = @splat(0);
    const ja_len = try buildBuiltinJapanese(&ja_blob);
    const ja_dict = try Dictionary.open(ja_blob[0..ja_len]);

    var def: dt.Definition = .{};
    try std.testing.expect(en_dict.lookupTap("Typography!", &def));
    try std.testing.expectEqualStrings("the art and technique of arranging type", def.gloss);

    try std.testing.expect(ja_dict.lookupTap("電子書籍を読む", &def));
    try std.testing.expectEqualStrings("でんししょせき", def.reading);
}
