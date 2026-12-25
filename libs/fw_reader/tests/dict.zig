//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1797 integration tests: StarDict/JMdict-style compressed prefix trie,
//! EN/JA tap-to-define resolution, prefix autocomplete, and session integration.

const std = @import("std");
const fw_reader = @import("fw_reader");

const facade = fw_reader.facade;
const adapters = fw_reader.adapters;
const dt = fw_reader.dict_trie;
const builtin_dict = fw_reader.dict_builtin;

test "end-to-end tap-to-define from DocumentSession word hit-test into EN and JA dictionaries" {
    var en_blob: [8192]u8 = @splat(0);
    const en_len = try builtin_dict.buildBuiltinEnglish(&en_blob);
    const en_dict = try dt.Dictionary.open(en_blob[0..en_len]);

    var ja_blob: [8192]u8 = @splat(0);
    const ja_len = try builtin_dict.buildBuiltinJapanese(&ja_blob);
    const ja_dict = try dt.Dictionary.open(ja_blob[0..ja_len]);

    var epub = adapters.EpubAdapter.init(.{
        .title = "Bilingual Reader",
        .page_count = 4,
        .sample_text = "ephemeral typography 日本語 reading",
    });
    var session: facade.DocumentSession = .{};
    try session.attach(11, epub.provider());

    var word_buf: [64]u8 = undefined;
    var def: dt.Definition = .{};

    // Tap grid index 0 -> "ephemeral"
    const w0 = try session.wordAtTap(0, 0, &word_buf);
    try std.testing.expect(en_dict.lookupTap(word_buf[0..w0], &def));
    try std.testing.expectEqual(dt.PartOfSpeech.adjective, def.pos);

    // Tap grid index 2 -> "日本語"
    const w2 = try session.wordAtTap(160, 0, &word_buf);
    try std.testing.expect(ja_dict.lookupTap(word_buf[0..w2], &def));
    try std.testing.expectEqualStrings("にほんご", def.reading);

    // Tap grid index 3 -> "reading" (de-inflects to "read")
    const w3 = try session.wordAtTap(240, 0, &word_buf);
    try std.testing.expect(en_dict.lookupTap(word_buf[0..w3], &def));
    try std.testing.expectEqual(dt.PartOfSpeech.verb, def.pos);
}

test "RAD1 prefixSearch returns sorted completions and handles mid-edge prefixes" {
    var en_blob: [8192]u8 = @splat(0);
    const en_len = try builtin_dict.buildBuiltinEnglish(&en_blob);
    const en_dict = try dt.Dictionary.open(en_blob[0..en_len]);

    var matches: [8]dt.PrefixMatch = undefined;
    const count = en_dict.prefixSearch("algor", &matches);
    try std.testing.expectEqual(@as(usize, 2), count);
    try std.testing.expectEqualStrings("algorithm", matches[0].headword());
    try std.testing.expectEqualStrings("algorithmic", matches[1].headword());

    const none = en_dict.prefixSearch("zzzz", &matches);
    try std.testing.expectEqual(@as(usize, 0), none);
}

test "RAD1 JA longest-prefix and polite/past/adjective stemming" {
    var ja_blob: [8192]u8 = @splat(0);
    const ja_len = try builtin_dict.buildBuiltinJapanese(&ja_blob);
    const ja_dict = try dt.Dictionary.open(ja_blob[0..ja_len]);

    var def: dt.Definition = .{};
    try std.testing.expect(ja_dict.lookupTap("「電子書籍の時代」", &def));
    try std.testing.expectEqualStrings("でんししょせき", def.reading);

    try std.testing.expect(ja_dict.lookupTap("書きました", &def));
    try std.testing.expectEqualStrings("かく", def.reading);

    try std.testing.expect(ja_dict.lookupTap("速かった", &def));
    try std.testing.expectEqualStrings("はやい", def.reading);
}

test "prefixSearch preserves distinct headwords across multi-branch sibling subtrees" {
    const entries = [_]fw_reader.dict_trie.DictEntry{
        .{ .headword = "apple", .gloss = "fruit" },
        .{ .headword = "apricot", .gloss = "stone fruit" },
        .{ .headword = "banana", .gloss = "yellow fruit" },
        .{ .headword = "band", .gloss = "group" },
        .{ .headword = "cherry", .gloss = "red fruit" },
    };
    var builder: fw_reader.dict_trie.TrieBuilder(128, 2048) = .{};
    var blob: [4096]u8 = @splat(0);
    const len = try builder.build(.en, true, &entries, &blob);
    const dict = try fw_reader.dict_trie.Dictionary.open(blob[0..len]);

    var matches: [8]fw_reader.dict_trie.PrefixMatch = undefined;
    const count = dict.prefixSearch("", &matches);
    try std.testing.expectEqual(@as(usize, 5), count);
    try std.testing.expectEqualStrings("apple", matches[0].headword());
    try std.testing.expectEqualStrings("apricot", matches[1].headword());
    try std.testing.expectEqualStrings("banana", matches[2].headword());
    try std.testing.expectEqualStrings("band", matches[3].headword());
    try std.testing.expectEqualStrings("cherry", matches[4].headword());
}

test "lookupTap safely rejects >96-byte English tokens without stack buffer overflow" {
    const entries = [_]fw_reader.dict_trie.DictEntry{
        .{ .headword = "read", .gloss = "look at text" },
    };
    var builder: fw_reader.dict_trie.TrieBuilder(32, 512) = .{};
    var blob: [1024]u8 = @splat(0);
    const len = try builder.build(.en, true, &entries, &blob);
    const dict = try fw_reader.dict_trie.Dictionary.open(blob[0..len]);

    const huge_word: [140]u8 = @splat('A');
    const stem_prefix: [100]u8 = @splat('A');
    const huge_ies = stem_prefix ++ "ies".*;
    var def: fw_reader.dict_trie.Definition = .{};
    try std.testing.expect(!dict.lookupTap(&huge_word, &def));
    try std.testing.expect(!dict.lookupTap(&huge_ies, &def));
}
