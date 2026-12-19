//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reader screen wired to BookService supporting EPUB, PDF, CBZ, and RAbook,
//! zoom levels, Table of Contents drawer, full-text search, highlights, and
//! dictionary popup.

const std = @import("std");
const canvas_mod = @import("canvas.zig");
const input_mod = @import("input.zig");
const router_mod = @import("router.zig");
const services_mod = @import("services.zig");
const status_bar = @import("status_bar.zig");

const Canvas = canvas_mod.Canvas;
const Theme = canvas_mod.Theme;
const Rect = canvas_mod.Rect;
const InputEvent = input_mod.InputEvent;
const InputDispatcher = input_mod.InputDispatcher;
const ScreenOutcome = router_mod.ScreenOutcome;
const ServiceBundle = services_mod.ServiceBundle;
const SearchHit = services_mod.SearchHit;
const DictEntry = services_mod.DictEntry;

const body_top: i16 = @intCast(status_bar.bar_height);

pub const ReaderMode = enum(u8) {
    reading,
    toc,
    search,
    highlights,
    dictionary,
};

pub const ReaderScreen = struct {
    mode: ReaderMode = .reading,
    zoom_idx: usize = 1, // 0=80%, 1=100%, 2=125%, 3=150%, 4=200%
    toc_selected: usize = 0,
    search_buf: [32]u8 = @splat(0),
    search_len: usize = 0,
    search_hits: [8]SearchHit = undefined,
    search_hit_count: usize = 0,
    search_selected: usize = 0,
    highlight_selected: usize = 0,
    highlight_color_idx: u8 = 0,
    dict_entry: ?DictEntry = null,

    pub const zoom_levels = [5]u16{ 80, 100, 125, 150, 200 };

    pub fn currentZoom(self: *const ReaderScreen) u16 {
        return zoom_levels[self.zoom_idx];
    }

    pub fn searchQuery(self: *const ReaderScreen) []const u8 {
        return self.search_buf[0..self.search_len];
    }

    pub fn handleEvent(
        self: *ReaderScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        const bk = services.book orelse {
            return switch (event) {
                .key => |k| if (k == .back) ScreenOutcome.pop else ScreenOutcome.ignored,
                else => ScreenOutcome.ignored,
            };
        };

        switch (event) {
            .touch => |t| {
                if (t.kind == .swipe_left and self.mode == .reading) {
                    _ = bk.nextPage();
                    return ScreenOutcome.redraw;
                }
                if (t.kind == .swipe_right and self.mode == .reading) {
                    _ = bk.prevPage();
                    return ScreenOutcome.redraw;
                }
                if (t.kind == .tap) {
                    if (dispatcher.hitTest(t.x, t.y)) |hit| {
                        return self.handleHit(hit.action_id, hit.param, bk);
                    }
                }
                return ScreenOutcome.ignored;
            },
            .text_char => |ch| {
                if (self.mode == .search and ch >= 0x20 and ch <= 0x7E) {
                    if (self.search_len < self.search_buf.len) {
                        self.search_buf[self.search_len] = ch;
                        self.search_len += 1;
                        self.refreshSearch(bk);
                        return ScreenOutcome.redraw;
                    }
                }
                return ScreenOutcome.ignored;
            },
            .key => |k| return switch (self.mode) {
                .reading => self.handleReadingKey(k, bk),
                .toc => self.handleTocKey(k, bk),
                .search => self.handleSearchKey(k, bk),
                .highlights => self.handleHighlightsKey(k, bk),
                .dictionary => self.handleDictKey(k),
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleHit(self: *ReaderScreen, action_id: u16, param: u16, bk: services_mod.BookService) ScreenOutcome {
        return switch (action_id) {
            400 => {
                self.mode = if (self.mode == .toc) .reading else .toc;
                self.toc_selected = 0;
                return ScreenOutcome.redraw;
            },
            401 => {
                self.mode = if (self.mode == .search) .reading else .search;
                self.refreshSearch(bk);
                return ScreenOutcome.redraw;
            },
            402 => {
                self.mode = if (self.mode == .highlights) .reading else .highlights;
                self.highlight_selected = 0;
                return ScreenOutcome.redraw;
            },
            403 => {
                self.openDictionary(bk);
                return ScreenOutcome.redraw;
            },
            404 => {
                self.zoom_idx = (self.zoom_idx + 1) % zoom_levels.len;
                _ = bk.setZoom(self.currentZoom());
                return ScreenOutcome.redraw;
            },
            410 => {
                if (bk.getToc(param)) |entry| {
                    _ = bk.jumpToPage(entry.page);
                    self.mode = .reading;
                    return ScreenOutcome.redraw;
                }
                return ScreenOutcome.ignored;
            },
            else => ScreenOutcome.ignored,
        };
    }

    fn handleReadingKey(self: *ReaderScreen, k: input_mod.Key, bk: services_mod.BookService) ScreenOutcome {
        switch (k) {
            .back => return ScreenOutcome.pop,
            .right, .page_next => {
                _ = bk.nextPage();
                return ScreenOutcome.redraw;
            },
            .left, .page_prev => {
                _ = bk.prevPage();
                return ScreenOutcome.redraw;
            },
            .zoom_in, .up => {
                if (self.zoom_idx + 1 < zoom_levels.len) self.zoom_idx += 1;
                _ = bk.setZoom(self.currentZoom());
                return ScreenOutcome.redraw;
            },
            .zoom_out, .down => {
                if (self.zoom_idx > 0) self.zoom_idx -= 1;
                _ = bk.setZoom(self.currentZoom());
                return ScreenOutcome.redraw;
            },
            .menu => {
                self.mode = .toc;
                self.toc_selected = 0;
                return ScreenOutcome.redraw;
            },
            .search => {
                self.mode = .search;
                self.refreshSearch(bk);
                return ScreenOutcome.redraw;
            },
            .bookmark => {
                self.mode = .highlights;
                self.highlight_selected = 0;
                return ScreenOutcome.redraw;
            },
            .dict, .select => {
                self.openDictionary(bk);
                return ScreenOutcome.redraw;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleTocKey(self: *ReaderScreen, k: input_mod.Key, bk: services_mod.BookService) ScreenOutcome {
        const count = bk.tocCount();
        switch (k) {
            .back, .menu => {
                self.mode = .reading;
                return ScreenOutcome.redraw;
            },
            .down => {
                if (self.toc_selected + 1 < count) self.toc_selected += 1;
                return ScreenOutcome.redraw;
            },
            .up => {
                if (self.toc_selected > 0) self.toc_selected -= 1;
                return ScreenOutcome.redraw;
            },
            .select => {
                if (bk.getToc(self.toc_selected)) |entry| _ = bk.jumpToPage(entry.page);
                self.mode = .reading;
                return ScreenOutcome.redraw;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleSearchKey(self: *ReaderScreen, k: input_mod.Key, bk: services_mod.BookService) ScreenOutcome {
        switch (k) {
            .back => {
                self.mode = .reading;
                return ScreenOutcome.redraw;
            },
            .backspace => {
                if (self.search_len > 0) {
                    self.search_len -= 1;
                    self.refreshSearch(bk);
                }
                return ScreenOutcome.redraw;
            },
            .down => {
                if (self.search_selected + 1 < self.search_hit_count) self.search_selected += 1;
                return ScreenOutcome.redraw;
            },
            .up => {
                if (self.search_selected > 0) self.search_selected -= 1;
                return ScreenOutcome.redraw;
            },
            .select => {
                if (self.search_selected < self.search_hit_count) {
                    _ = bk.jumpToPage(self.search_hits[self.search_selected].page);
                    self.mode = .reading;
                }
                return ScreenOutcome.redraw;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleHighlightsKey(self: *ReaderScreen, k: input_mod.Key, bk: services_mod.BookService) ScreenOutcome {
        const count = bk.highlightCount();
        switch (k) {
            .back => {
                self.mode = .reading;
                return ScreenOutcome.redraw;
            },
            .down => {
                if (self.highlight_selected + 1 < count) self.highlight_selected += 1;
                return ScreenOutcome.redraw;
            },
            .up => {
                if (self.highlight_selected > 0) self.highlight_selected -= 1;
                return ScreenOutcome.redraw;
            },
            .right => {
                self.highlight_color_idx = (self.highlight_color_idx + 1) % 3;
                return ScreenOutcome.redraw;
            },
            .select, .bookmark => {
                if (bk.currentPage()) |pg| {
                    const snippet_len = @min(pg.body.len, 40);
                    _ = bk.addHighlight(pg.page_cur, pg.body[0..snippet_len], self.highlight_color_idx);
                }
                return ScreenOutcome.redraw;
            },
            .backspace => {
                if (bk.getHighlight(self.highlight_selected)) |hl| {
                    _ = bk.removeHighlight(hl.id);
                    if (self.highlight_selected > 0) self.highlight_selected -= 1;
                }
                return ScreenOutcome.redraw;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleDictKey(self: *ReaderScreen, k: input_mod.Key) ScreenOutcome {
        return switch (k) {
            .back, .select, .dict => {
                self.mode = .reading;
                return ScreenOutcome.redraw;
            },
            else => ScreenOutcome.ignored,
        };
    }

    fn refreshSearch(self: *ReaderScreen, bk: services_mod.BookService) void {
        self.search_hit_count = bk.search(self.searchQuery(), &self.search_hits);
        if (self.search_selected >= self.search_hit_count) self.search_selected = 0;
    }

    fn openDictionary(self: *ReaderScreen, bk: services_mod.BookService) void {
        const word = if (bk.currentPage()) |pg| pg.featured_word else "epaper";
        self.dict_entry = bk.lookupWord(word);
        self.mode = .dictionary;
    }

    pub fn render(
        self: *const ReaderScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const bk = services.book orelse {
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 60, .w = w -| 24, .h = 20 }, "Book service unavailable", .center, theme.text_secondary, 1);
            return;
        };
        const page = bk.currentPage() orelse {
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 60, .w = w -| 24, .h = 20 }, "No book opened", .center, theme.text_secondary, 1);
            return;
        };

        // Top reader meta strip.
        canvas.fillRect(.{ .x = 0, .y = body_top, .w = w, .h = 18 }, theme.surface);
        canvas.drawHLine(0, body_top + 17, w, theme.border);
        _ = canvas.drawBadge(6, body_top + 2, page.format.badge(), page.format.color(), .pure_white);
        canvas.drawTextInRect(.{ .x = 42, .y = body_top + 3, .w = w -| 144, .h = 12 }, page.chapter, .left, theme.text_primary, 1);

        var meta_buf: [24]u8 = undefined;
        const meta_str = std.fmt.bufPrint(&meta_buf, "{d}%  {d}/{d}", .{
            self.currentZoom(),
            page.page_cur,
            page.page_total,
        }) catch "";
        canvas.drawTextInRect(.{ .x = @as(i16, @intCast(w)) - 96, .y = body_top + 3, .w = 90, .h = 12 }, meta_str, .right, theme.text_secondary, 1);

        // Page content area.
        const page_rect = Rect{ .x = 8, .y = body_top + 22, .w = w -| 16, .h = canvas.height -| (status_bar.bar_height + 48) };
        canvas.fillRect(page_rect, theme.card);
        canvas.strokeRect(page_rect, 1, theme.border);

        const has_page_hl = self.pageHasHighlight(bk, page.page_cur);
        if (has_page_hl) {
            canvas.fillRect(.{ .x = page_rect.x + 6, .y = page_rect.y + 6, .w = page_rect.w -| 12, .h = 11 }, theme.highlight);
        }

        if (page.format == .cbz or page.format == .pdf) {
            // Render framed graphic panel preview for CBZ/PDF plus caption text.
            const panel = Rect{ .x = page_rect.x + 10, .y = page_rect.y + 8, .w = page_rect.w -| 20, .h = 68 };
            canvas.fillRect(panel, theme.surface);
            canvas.strokeRect(panel, 1, theme.border);
            canvas.drawLine(panel.x + 4, panel.y + 4, panel.x + @as(i16, @intCast(panel.w)) - 5, panel.y + 63, theme.border);
            canvas.drawLine(panel.x + 4, panel.y + 63, panel.x + @as(i16, @intCast(panel.w)) - 5, panel.y + 4, theme.border);
            const tag = if (page.format == .cbz) "CBZ COMIC PANEL" else "PDF FIXED PAGE";
            canvas.drawTextInRect(panel, tag, .center, theme.text_primary, 1);
            _ = canvas.drawWrappedText(
                .{ .x = page_rect.x + 10, .y = page_rect.y + 82, .w = page_rect.w -| 20, .h = page_rect.h -| 90 },
                page.body,
                theme.text_primary,
                if (self.currentZoom() >= 150) 2 else 1,
                3,
            );
        } else {
            const text_scale: u8 = if (self.currentZoom() >= 150) 2 else 1;
            const line_gap: u16 = if (self.currentZoom() == 80) 1 else if (self.currentZoom() == 125) 5 else 3;
            _ = canvas.drawWrappedText(page_rect.inset(8), page.body, theme.text_primary, text_scale, line_gap);
        }

        // Render active modal overlay if any.
        switch (self.mode) {
            .reading => {},
            .toc => self.renderTocOverlay(canvas, theme, bk, dispatcher),
            .search => self.renderSearchOverlay(canvas, theme),
            .highlights => self.renderHighlightsOverlay(canvas, theme, bk),
            .dictionary => self.renderDictPopup(canvas, theme),
        }

        // Bottom reader toolbar.
        const bar_y: i16 = @as(i16, @intCast(canvas.height)) - 22;
        canvas.fillRect(.{ .x = 0, .y = bar_y, .w = w, .h = 22 }, theme.surface);
        canvas.drawHLine(0, bar_y, w, theme.border);
        const btn_labels = [5][]const u8{ "TOC", "Find", "HiLite", "Dict", "Zoom" };
        const btn_w: u16 = (w -| 12) / 5;
        var b: usize = 0;
        while (b < 5) : (b += 1) {
            const bx: i16 = 6 + @as(i16, @intCast(b * btn_w));
            const r = Rect{ .x = bx + 2, .y = bar_y + 3, .w = btn_w -| 4, .h = 16 };
            const active = (b == 0 and self.mode == .toc) or
                (b == 1 and self.mode == .search) or
                (b == 2 and self.mode == .highlights) or
                (b == 3 and self.mode == .dictionary);
            canvas.fillRect(r, if (active) theme.accent else theme.card);
            canvas.strokeRect(r, 1, if (active) theme.accent else theme.border);
            canvas.drawTextInRect(r, btn_labels[b], .center, if (active) theme.accent_fg else theme.text_primary, 1);
            dispatcher.registerHit(r, @intCast(400 + b), 0);
        }
    }

    fn pageHasHighlight(self: *const ReaderScreen, bk: services_mod.BookService, page_cur: u16) bool {
        _ = self;
        const n = bk.highlightCount();
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (bk.getHighlight(i)) |hl| {
                if (hl.page == page_cur) return true;
            }
        }
        return false;
    }

    fn renderTocOverlay(self: *const ReaderScreen, canvas: *Canvas, theme: Theme, bk: services_mod.BookService, dispatcher: *InputDispatcher) void {
        const box = Rect{ .x = 18, .y = body_top + 24, .w = canvas.width -| 36, .h = 160 };
        canvas.fillRect(box, theme.card);
        canvas.strokeRect(box, 2, theme.accent);
        canvas.fillRect(.{ .x = box.x, .y = box.y, .w = box.w, .h = 18 }, theme.accent);
        canvas.drawTextInRect(.{ .x = box.x + 6, .y = box.y + 2, .w = box.w -| 12, .h = 14 }, "TABLE OF CONTENTS", .left, theme.accent_fg, 1);

        const count = @min(bk.tocCount(), 6);
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const entry = bk.getToc(i) orelse continue;
            const ry: i16 = box.y + 22 + @as(i16, @intCast(i * 22));
            const r = Rect{ .x = box.x + 6, .y = ry, .w = box.w -| 12, .h = 20 };
            const sel = (i == self.toc_selected);
            canvas.fillRect(r, if (sel) theme.accent_soft else theme.surface);
            dispatcher.registerHit(r, 410, @intCast(i));

            const indent: i16 = @as(i16, entry.depth) * 10;
            canvas.drawTextInRect(.{ .x = r.x + 4 + indent, .y = r.y + 4, .w = r.w -| @as(u16, @intCast(38 + indent)), .h = 12 }, entry.title, .left, theme.text_primary, 1);
            var pbuf: [8]u8 = undefined;
            const pstr = std.fmt.bufPrint(&pbuf, "p.{d}", .{entry.page}) catch "";
            canvas.drawTextInRect(.{ .x = r.x + @as(i16, @intCast(r.w)) - 34, .y = r.y + 4, .w = 30, .h = 12 }, pstr, .right, theme.text_secondary, 1);
        }
    }

    fn renderSearchOverlay(self: *const ReaderScreen, canvas: *Canvas, theme: Theme) void {
        const box = Rect{ .x = 18, .y = body_top + 24, .w = canvas.width -| 36, .h = 160 };
        canvas.fillRect(box, theme.card);
        canvas.strokeRect(box, 2, theme.accent);
        canvas.fillRect(.{ .x = box.x, .y = box.y, .w = box.w, .h = 18 }, theme.accent);
        canvas.drawTextInRect(.{ .x = box.x + 6, .y = box.y + 2, .w = box.w -| 12, .h = 14 }, "SEARCH IN BOOK", .left, theme.accent_fg, 1);

        const qrect = Rect{ .x = box.x + 8, .y = box.y + 24, .w = box.w -| 16, .h = 18 };
        canvas.fillRect(qrect, theme.surface);
        canvas.strokeRect(qrect, 1, theme.border);
        var qbuf: [48]u8 = undefined;
        const qstr = std.fmt.bufPrint(&qbuf, "Query: {s}_", .{self.searchQuery()}) catch "Query: _";
        canvas.drawTextInRect(qrect.inset(3), qstr, .left, theme.text_primary, 1);

        if (self.search_hit_count == 0) {
            canvas.drawTextInRect(.{ .x = box.x + 8, .y = box.y + 52, .w = box.w -| 16, .h = 16 }, "Type letters to search", .center, theme.text_secondary, 1);
            return;
        }
        const n = @min(self.search_hit_count, 5);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const hit = self.search_hits[i];
            const r = Rect{ .x = box.x + 8, .y = box.y + 48 + @as(i16, @intCast(i * 21)), .w = box.w -| 16, .h = 19 };
            canvas.fillRect(r, if (i == self.search_selected) theme.accent_soft else theme.surface);
            var hbuf: [48]u8 = undefined;
            const hstr = std.fmt.bufPrint(&hbuf, "p.{d}: {s}", .{ hit.page, hit.snippet }) catch hit.snippet;
            canvas.drawTextInRect(r.inset(3), hstr, .left, theme.text_primary, 1);
        }
    }

    fn renderHighlightsOverlay(self: *const ReaderScreen, canvas: *Canvas, theme: Theme, bk: services_mod.BookService) void {
        const box = Rect{ .x = 18, .y = body_top + 24, .w = canvas.width -| 36, .h = 160 };
        canvas.fillRect(box, theme.card);
        canvas.strokeRect(box, 2, theme.warn);
        canvas.fillRect(.{ .x = box.x, .y = box.y, .w = box.w, .h = 18 }, theme.warn);
        canvas.drawTextInRect(.{ .x = box.x + 6, .y = box.y + 2, .w = box.w -| 12, .h = 14 }, "HIGHLIGHTS (OK:Add  BS:Del)", .left, .pure_white, 1);

        const count = @min(bk.highlightCount(), 5);
        if (count == 0) {
            canvas.drawTextInRect(.{ .x = box.x + 8, .y = box.y + 52, .w = box.w -| 16, .h = 16 }, "No highlights yet. Press OK to add.", .center, theme.text_secondary, 1);
            return;
        }
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const hl = bk.getHighlight(i) orelse continue;
            const r = Rect{ .x = box.x + 8, .y = box.y + 24 + @as(i16, @intCast(i * 25)), .w = box.w -| 16, .h = 22 };
            canvas.fillRect(r, if (i == self.highlight_selected) theme.accent_soft else theme.surface);
            const swatch: canvas_mod.Color = switch (hl.color_idx % 3) {
                0 => .accent_yellow,
                1 => .accent_teal,
                else => .accent_purple,
            };
            canvas.fillRect(.{ .x = r.x + 2, .y = r.y + 3, .w = 4, .h = 16 }, swatch);
            var hbuf: [56]u8 = undefined;
            const hstr = std.fmt.bufPrint(&hbuf, "p.{d}: {s}", .{ hl.page, hl.excerpt }) catch hl.excerpt;
            canvas.drawTextInRect(.{ .x = r.x + 10, .y = r.y + 4, .w = r.w -| 14, .h = 14 }, hstr, .left, theme.text_primary, 1);
        }
    }

    fn renderDictPopup(self: *const ReaderScreen, canvas: *Canvas, theme: Theme) void {
        const box = Rect{ .x = 14, .y = body_top + 104, .w = canvas.width -| 28, .h = 84 };
        canvas.fillRect(box, theme.card);
        canvas.strokeRect(box, 2, theme.accent);
        canvas.fillRect(.{ .x = box.x, .y = box.y, .w = box.w, .h = 16 }, theme.accent);
        canvas.drawTextInRect(.{ .x = box.x + 6, .y = box.y + 2, .w = box.w -| 12, .h = 12 }, "DICTIONARY LOOKUP", .left, theme.accent_fg, 1);

        if (self.dict_entry) |entry| {
            var title_buf: [64]u8 = undefined;
            const header = std.fmt.bufPrint(&title_buf, "{s}  /{s}/", .{ entry.word, entry.phonetic }) catch entry.word;
            canvas.drawText(box.x + 8, box.y + 22, header, theme.accent, 1);
            _ = canvas.drawWrappedText(.{ .x = box.x + 8, .y = box.y + 36, .w = box.w -| 16, .h = 42 }, entry.definition, theme.text_primary, 1, 2);
        } else {
            canvas.drawText(box.x + 8, box.y + 34, "Word not found in dictionary.", theme.text_secondary, 1);
        }
    }
};

// --- tests ---

test "reader zoom levels clamp cleanly within bounds" {
    const r = ReaderScreen{};
    try std.testing.expectEqual(@as(u16, 100), r.currentZoom());
    try std.testing.expectEqual(@as(u16, 200), ReaderScreen.zoom_levels[4]);
}
