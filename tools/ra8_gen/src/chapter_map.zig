//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build `docs/reference/CHAPTER_MAP.md` from the RA8D2 Hardware User's Manual TOC (`RA8FW-1579`).
//! Port of `scripts/gen/build_chapter_map.sh`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const pdf_rel = "docs/reference/ra8d2-hardware-user-manual.pdf";
pub const out_rel = "docs/reference/CHAPTER_MAP.md";
const last_page: u32 = 4291;

const Chapter = struct {
    num: u32,
    title: []const u8,
    start: u32,
};

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn isWs(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r';
}

fn collapseSpaces(alloc: std.mem.Allocator, raw_in: []const u8) ![]const u8 {
    var trimmed = std.mem.trim(u8, raw_in, " \t\r\n");
    trimmed = std.mem.trimEnd(u8, trimmed, ".");
    trimmed = std.mem.trim(u8, trimmed, " \t\r\n");
    var out: std.ArrayList(u8) = .empty;
    var in_ws = false;
    for (trimmed) |c| {
        if (c == ' ' or c == '\t' or c == '\r' or c == '\n' or c == 0x0b or c == 0x0c) {
            if (!in_ws and out.items.len > 0) {
                try out.append(alloc, ' ');
                in_ws = true;
            }
        } else {
            try out.append(alloc, c);
            in_ws = false;
        }
    }
    return out.toOwnedSlice(alloc);
}

fn parseChapterLine(alloc: std.mem.Allocator, line: []const u8) !?Chapter {
    var i: usize = 0;
    while (i < line.len and isWs(line[i])) : (i += 1) {}
    const num_start = i;
    while (i < line.len and isDigit(line[i])) : (i += 1) {}
    if (i == num_start or i - num_start > 2) return null;
    const num = std.fmt.parseInt(u32, line[num_start..i], 10) catch return null;
    if (num < 1 or num > 99) return null;
    if (i >= line.len or line[i] != '.') return null;
    i += 1;
    if (i >= line.len or !isWs(line[i])) return null;
    while (i < line.len and isWs(line[i])) : (i += 1) {}
    const rest = std.mem.trimEnd(u8, line[i..], " \t\r");
    if (rest.len < 3) return null;

    var j = rest.len;
    while (j > 0 and isDigit(rest[j - 1])) : (j -= 1) {}
    const page_digits = rest.len - j;
    if (page_digits < 1 or page_digits > 5) return null;
    if (j == 0 or (!isWs(rest[j - 1]) and rest[j - 1] != '.')) return null;

    // Try top_re first: `<title_no_dots> <ws> <dots>=2.. <ws>? <page>`
    var k = j;
    while (k > 0 and isWs(rest[k - 1])) : (k -= 1) {}
    var dots: usize = 0;
    while (k > 0 and rest[k - 1] == '.') : (k -= 1) dots += 1;
    const page = std.fmt.parseInt(u32, rest[j..], 10) catch return null;

    if (dots >= 2 and k > 0 and isWs(rest[k - 1])) {
        const prefix = rest[0..k];
        if (std.mem.indexOfScalar(u8, prefix, '.') == null) {
            const title = try collapseSpaces(alloc, prefix);
            if (title.len > 0) return .{ .num = num, .title = title, .start = page };
        }
    }

    // Fallback loose_re: requires 2..5 digit page number and whitespace before it
    if (page_digits >= 2 and j > 0 and isWs(rest[j - 1])) {
        const prefix = std.mem.trimEnd(u8, rest[0..j], " \t\r");
        if (prefix.len > 0) {
            const title = try collapseSpaces(alloc, prefix);
            if (title.len > 0) return .{ .num = num, .title = title, .start = page };
        }
    }
    return null;
}

fn replacePipes(alloc: std.mem.Allocator, title: []const u8) ![]const u8 {
    if (std.mem.indexOfScalar(u8, title, '|') == null) return title;
    var out: std.ArrayList(u8) = .empty;
    for (title) |c| {
        if (c == '|') try out.appendSlice(alloc, "\\|") else try out.append(alloc, c);
    }
    return out.toOwnedSlice(alloc);
}

const tail_text =
    \\
    \\## Security / TrustZone reference index
    \\
    \\The TrustZone partitioning work leans on the following
    \\HUM chapters. Each entry is hand-verified against the rendered TOC
    \\pages and the chapter body via the Read tool, not just pdftotext.
    \\
    \\- **SAU / IDAU and Armv8-M security extension**
    \\ - Ch 2 "CPU", subsection 2.3 "Implementation Options" -- declares Armv8-M Security Extension and the Cortex-M85 PMSAv8 / Secure MPU layout.
    \\ - Ch 16 "Memory Protection Unit (MPU)" -- Secure MPU (MPU_S) and Non-Secure MPU (MPU_NS) region rules; this is where `libs/hal/ra8_hal/src/boot/system_init.zig` / `libs/hal/ra8_hal/src/sau.zig` writes its SAU regions in tandem with the CPU's PMSAv8.
    \\- **Per-peripheral security attribution registers**
    \\ - Ch 6 "Resets", register 6.2.1 `RSTSAR` (Reset Security Attribution Register).
    \\ - Ch 8 "Programmable Voltage Detection (PVD)", register 8.2.1 `PVDSAR`.
    \\ - Ch 9 "Clock Generation Circuit", register 9.2.1 `CGFSAR` (Clock Generation Function Security Attribute Register).
    \\ - Ch 3 "Inter-Processor Communication (IPC)", registers 3.2.1 `IPCSAR` / 3.2.2 `IPCPAR`.
    \\ - Each peripheral chapter (SCI, IIC, SPI, GPT, ADC, CRC, USB, ETH, GLCDC, ...) carries its own `xxxSAR` register near the head of its register description block; cite_check picks these up by chapter rather than by exhaustive listing.
    \\- **Memory map and address-space partitioning**
    \\ - Ch 5 "Address Space", subsections 5.1 "Address Space", 5.2 "External Address Space", 5.3 "Peripheral I/O Register Address Space" -- the canonical Secure / Non-Secure address split lives here.
    \\ - Ch 15 "Buses" -- bus initiator security attribution and the bus-side filters that back the per-peripheral SAR registers.
    \\ - Ch 58 "SRAM" and Ch 59 "MRAM" -- the Secure / Non-Secure halves of MRAM and the SRAM-0 / SRAM-1 split that the linker script consumes.
    \\ - Ch 7 "Option-Setting Memory" -- FSBL secure boot path, anti-rollback counters, OEM root-key hashes; the boot trust anchor for the Secure world.
    \\- **NSC veneer placement**
    \\ - Ch 2 "CPU", subsection 2.3 "Implementation Options" and the Armv8-M security extension references therein -- the SG / BXNS / BLXNS instruction set used by `libs/security/ra8_nsc/`'s veneers.
    \\ - Ch 16 "Memory Protection Unit (MPU)" -- the `.gnu.sgstubs` linker section must land in a region the Secure MPU marks as Secure-execute-only and Non-Secure-callable; wires this up.
    \\- **Security feature overview (cross-cutting)**
    \\ - Ch 51 "Security Features" -- top-level security feature index; pointer to RSIP, secure debug, lifecycle.
    \\ - Ch 52 "Renesas Secure IP (RSIP-E50D)" -- key vault, AES, SHA, TRNG -- `libs/security/ra8_nsc/src/ra8_nsc_key_vault.zig` lives behind these.
    \\
    \\
;

pub fn generateMarkdown(alloc: std.mem.Allocator, io: std.Io, root: []const u8) ![]u8 {
    const pdf = try fs_util.joinRel(alloc, root, pdf_rel);
    if (!fs_util.fileExists(io, pdf)) return error.PdfMissing;

    const res = try fs_util.runCmd(alloc, io, &.{ "pdftotext", "-f", "10", "-l", "67", "-layout", pdf, "-" }, null);
    if (res.term != .exited or res.term.exited != 0) return error.PdftotextFailed;

    var seen: [100]?Chapter = @splat(null);
    var it = std.mem.splitScalar(u8, res.stdout, '\n');
    while (it.next()) |line| {
        if (try parseChapterLine(alloc, line)) |ch| {
            if (seen[ch.num] == null) seen[ch.num] = ch;
        }
    }

    var rows: std.ArrayList(Chapter) = .empty;
    for (seen[1..]) |slot| {
        if (slot) |ch| try rows.append(alloc, ch);
    }

    var aw: std.Io.Writer.Allocating = .init(alloc);
    const w = &aw.writer;
    try w.writeAll(
        \\# RA8D2 Hardware User's Manual -- Chapter Map
        \\
        \\Source document: docs/reference/ra8d2-hardware-user-manual.pdf (Rev. 1.30, Feb 2026)
        \\
        \\Total PDF pages: 4291
        \\
        \\This file is the page-range source of truth for HUM citations.
        \\Generated by `scripts/gen/build_chapter_map.sh`. Citations in
        \\source code use the form
        \\`/* HUM Ch X.Y "section name", p NNNN */` and should fall
        \\within the page ranges below.
        \\
        \\Page numbers below are PDF page numbers, which match the printed
        \\page numbers in this manual revision.
        \\
        \\## Chapters
        \\
        \\| Ch | Title | Start | End |
        \\|---:|-------|------:|----:|
        \\
    );

    for (rows.items, 0..) |ch, idx| {
        const end = if (idx + 1 < rows.items.len) rows.items[idx + 1].start - 1 else last_page;
        const safe = try replacePipes(alloc, ch.title);
        try w.print("| {d} | {s} | {d} | {d} |\n", .{ ch.num, safe, ch.start, end });
    }
    try w.writeAll(tail_text);
    return aw.toOwnedSlice();
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();

    var check_only = false;
    var out_override: ?[]const u8 = null;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--check")) {
            check_only = true;
        } else if (std.mem.eql(u8, args[i], "--output")) {
            i += 1;
            if (i >= args.len or args[i].len == 0) {
                try err_out.print("usage: ra8_gen chapter-map [--check] [--output PATH]\n", .{});
                return 2;
            }
            out_override = args[i];
        } else {
            try err_out.print("usage: ra8_gen chapter-map [--check] [--output PATH]\n", .{});
            return 2;
        }
    }

    const root = try fs_util.findRepoRoot(a, io);
    const target = out_override orelse try fs_util.joinRel(a, root, out_rel);
    const pdf = try fs_util.joinRel(a, root, pdf_rel);
    if (check_only and !fs_util.fileExists(io, pdf)) {
        const cur = fs_util.readFileAlloc(a, io, target, 4 * 1024 * 1024) catch {
            try err_out.print("chapter-map: {s} missing\n", .{target});
            return 1;
        };
        if (cur.len == 0) {
            try err_out.print("chapter-map: {s} is empty\n", .{target});
            return 1;
        }
        try out.print("chapter-map: SKIP ({s} not present locally; committed {s} verified present)\n", .{ pdf_rel, out_rel });
        return 0;
    }
    const md = generateMarkdown(a, io, root) catch |err| {
        try err_out.print("chapter-map: {s}\n", .{@errorName(err)});
        return 1;
    };

    if (check_only) {
        const cur = fs_util.readFileAlloc(a, io, target, 4 * 1024 * 1024) catch {
            try err_out.print("chapter-map: {s} missing\n", .{target});
            return 1;
        };
        if (!std.mem.eql(u8, cur, md)) {
            try err_out.print("chapter-map: {s} is stale\n", .{target});
            return 1;
        }
        try out.print("chapter-map: {s} matches fresh parse\n", .{out_rel});
        return 0;
    }

    try fs_util.writeFile(io, target, md);
    try out.print("Wrote {s}\n", .{target});
    return 0;
}
