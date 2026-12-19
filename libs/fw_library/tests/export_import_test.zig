//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure in-memory Markdown and JSON export/import conformance tests (RA8FW-1785).

const std = @import("std");
const lib = @import("fw_library");

test "JSON import handles unicode surrogate pairs, shuffled keys, extra fields, and rejects malformed input" {
    // Surrogate pair \uD83D\uDCDA == U+1F4DA ("📚") + \u6771\u4EAC ("東京")
    const json =
        \\{
        \\  "extra_nested": {"a": [true, false, null, -12.5e2]},
        \\  "highlights": [
        \\    {
        \\      "note": "Emoji \uD83D\uDCDA and \u6771\u4EAC\t\"ok\"",
        \\      "quote": "LineA\nLineB\\C",
        \\      "color": "pink",
        \\      "length": 15,
        \\      "offset": 90,
        \\      "chapter": 2,
        \\      "id": 77,
        \\      "created_at": 100,
        \\      "updated_at": 200,
        \\      "unknown_tag": "ignored"
        \\    }
        \\  ],
        \\  "bookmarks": [],
        \\  "progress": null,
        \\  "book_id": 55
        \\}
    ;

    var anns: [4]lib.Annotation = undefined;
    var bms: [4]lib.Bookmark = undefined;
    var prog: ?lib.ReadingProgress = null;
    const sum = try lib.importJson(json, &anns, &bms, &prog);

    try std.testing.expectEqual(@as(u32, 55), sum.book_id);
    try std.testing.expectEqual(@as(usize, 1), sum.annotations_imported);
    try std.testing.expect(!sum.has_progress);
    try std.testing.expect(prog == null);
    try std.testing.expectEqual(@as(u32, 55), anns[0].book_id);
    try std.testing.expectEqual(@as(u32, 77), anns[0].id);
    try std.testing.expectEqual(lib.HighlightColor.pink, anns[0].color);
    try std.testing.expectEqualStrings("LineA\nLineB\\C", anns[0].quoteSlice());
    try std.testing.expectEqualStrings("Emoji \xf0\x9f\x93\x9a and 東京\t\"ok\"", anns[0].noteSlice());

    // Malformed JSON cases must fail cleanly.
    try std.testing.expectError(error.InvalidJson, lib.importJson("{", &anns, &bms, &prog));
    try std.testing.expectError(error.InvalidJson, lib.importJson("{} trailing", &anns, &bms, &prog));
    try std.testing.expectError(
        error.InvalidJson,
        lib.importJson("{\"highlights\":[{\"quote\":\"\\uD800\"}]}", &anns, &bms, &prog),
    );
    try std.testing.expectError(
        error.CapacityExceeded,
        lib.importJson(json, anns[0..0], &bms, &prog),
    );
}

test "Markdown import handles hand-authored notes and BufferTooSmall on tiny export buffer" {
    const hand_md =
        \\# Personal Reading Notes
        \\
        \\> First highlighted sentence
        \\> continued on line two.
        \\
        \\Note: Remember to cross-check chapter 5.
        \\
    ;
    var anns: [4]lib.Annotation = undefined;
    var bms: [4]lib.Bookmark = undefined;
    var prog: ?lib.ReadingProgress = null;
    const sum = try lib.importMarkdown(hand_md, &anns, &bms, &prog);

    try std.testing.expectEqual(@as(usize, 1), sum.annotations_imported);
    try std.testing.expectEqualStrings(
        "First highlighted sentence\ncontinued on line two.",
        anns[0].quoteSlice(),
    );
    try std.testing.expectEqualStrings(
        "Remember to cross-check chapter 5.",
        anns[0].noteSlice(),
    );

    // Export into too-small buffer returns error.BufferTooSmall cleanly.
    var tiny: [16]u8 = undefined;
    const meta = lib.BookMeta{ .book_id = 1, .title = "Book", .author = "Author" };
    try std.testing.expectError(
        error.BufferTooSmall,
        lib.exportJson(meta, anns[0..1], bms[0..0], null, &tiny),
    );
    try std.testing.expectError(
        error.BufferTooSmall,
        lib.exportMarkdown(meta, anns[0..1], bms[0..0], null, &tiny),
    );
}
