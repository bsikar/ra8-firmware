//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Home dashboard, Library Shelf, and File Browser screens wired to pluggable
//! FsService, LibraryService, BookService, and AudioService traits.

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
const ScreenId = router_mod.ScreenId;
const ScreenOutcome = router_mod.ScreenOutcome;
const ServiceBundle = services_mod.ServiceBundle;
const BookFormat = services_mod.BookFormat;
const BookMeta = services_mod.BookMeta;

const body_top: i16 = @intCast(status_bar.bar_height);

// --- Home Screen ---

pub const HomeScreen = struct {
    pub const tile_count: usize = 6;
    /// 0 = Continue Reading card, 1 = Mini Audio bar, 2..7 = 6 quick-launch tiles.
    focus_idx: usize = 0,

    const tile_labels = [tile_count][]const u8{
        "Library",
        "Files",
        "Reader",
        "Audio",
        "Wi-Fi/OPDS",
        "Settings",
    };

    const tile_targets = [tile_count]ScreenId{
        .library,
        .file_browser,
        .reader,
        .audio,
        .sync,
        .settings,
    };

    pub fn handleEvent(
        self: *HomeScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        switch (event) {
            .key => |k| switch (k) {
                .down => {
                    self.focus_idx = if (self.focus_idx == 0) 1 else if (self.focus_idx == 1) 2 else if (self.focus_idx < 5) self.focus_idx + 3 else self.focus_idx;
                    return ScreenOutcome.redraw;
                },
                .up => {
                    self.focus_idx = if (self.focus_idx >= 5) self.focus_idx - 3 else if (self.focus_idx >= 2) 1 else 0;
                    return ScreenOutcome.redraw;
                },
                .right => {
                    if (self.focus_idx + 1 < 2 + tile_count) {
                        self.focus_idx += 1;
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.ignored;
                },
                .left => {
                    if (self.focus_idx > 0) {
                        self.focus_idx -= 1;
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.ignored;
                },
                .select => return self.activateFocus(services),
                else => return ScreenOutcome.ignored,
            },
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    if (hit.action_id == 100) {
                        self.focus_idx = hit.param;
                        return self.activateFocus(services);
                    }
                }
                return ScreenOutcome.ignored;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn activateFocus(self: *const HomeScreen, services: *const ServiceBundle) ScreenOutcome {
        if (self.focus_idx == 0) {
            if (services.library) |lib| {
                if (lib.lastOpenedBookId()) |bid| {
                    if (services.book) |book| _ = book.openBook(bid);
                }
            }
            return ScreenOutcome.navigate(.reader);
        }
        if (self.focus_idx == 1) {
            return ScreenOutcome.navigate(.audio);
        }
        const tile_idx = self.focus_idx - 2;
        if (tile_idx < tile_count) {
            return ScreenOutcome.navigate(tile_targets[tile_idx]);
        }
        return ScreenOutcome.ignored;
    }

    pub fn render(
        self: *const HomeScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const margin: i16 = 8;
        const content_w: u16 = w -| 16;

        // 1. Continue Reading hero card.
        const hero = Rect{ .x = margin, .y = body_top + 6, .w = content_w, .h = 58 };
        canvas.fillRect(hero, theme.card);
        canvas.strokeRect(hero, if (self.focus_idx == 0) 2 else 1, if (self.focus_idx == 0) theme.accent else theme.border);
        dispatcher.registerHit(hero, 100, 0);

        canvas.drawText(hero.x + 8, hero.y + 6, "CONTINUE READING", theme.text_secondary, 1);
        if (self.findRecentBook(services)) |book| {
            const bw = canvas.drawBadge(hero.x + @as(i16, @intCast(hero.w)) - 44, hero.y + 5, book.format.badge(), book.format.color(), .pure_white);
            _ = bw;
            canvas.drawTextInRect(.{ .x = hero.x + 8, .y = hero.y + 18, .w = hero.w -| 60, .h = 11 }, book.title, .left, theme.text_primary, 1);
            canvas.drawTextInRect(.{ .x = hero.x + 8, .y = hero.y + 30, .w = hero.w -| 16, .h = 10 }, book.author, .left, theme.text_secondary, 1);
            canvas.drawProgressBar(.{ .x = hero.x + 8, .y = hero.y + 44, .w = hero.w -| 64, .h = 8 }, book.progress_pct, theme.surface, theme.accent, theme.border);
            var pct_buf: [16]u8 = undefined;
            const pct_txt = std.fmt.bufPrint(&pct_buf, "{d}%", .{book.progress_pct}) catch "0%";
            canvas.drawTextInRect(.{ .x = hero.x + @as(i16, @intCast(hero.w)) - 52, .y = hero.y + 43, .w = 44, .h = 10 }, pct_txt, .right, theme.text_secondary, 1);
        } else {
            canvas.drawText(hero.x + 8, hero.y + 24, "No books in library yet", theme.text_secondary, 1);
        }

        // 2. Mini Now-Playing audio bar.
        const audio_bar = Rect{ .x = margin, .y = body_top + 69, .w = content_w, .h = 22 };
        canvas.fillRect(audio_bar, theme.surface);
        canvas.strokeRect(audio_bar, if (self.focus_idx == 1) 2 else 1, if (self.focus_idx == 1) theme.audio_accent else theme.border);
        dispatcher.registerHit(audio_bar, 100, 1);
        canvas.drawMusicIcon(audio_bar.x + 6, audio_bar.y + 6, theme.audio_accent);
        if (services.audio) |aud| {
            const st = aud.status();
            var line_buf: [64]u8 = undefined;
            const summary = std.fmt.bufPrint(&line_buf, "[{s}] {s} - {s}", .{
                st.state.label(),
                st.track.title,
                st.track.artist,
            }) catch st.track.title;
            canvas.drawTextInRect(.{ .x = audio_bar.x + 22, .y = audio_bar.y + 2, .w = audio_bar.w -| 28, .h = 18 }, summary, .left, theme.text_primary, 1);
        } else {
            canvas.drawTextInRect(.{ .x = audio_bar.x + 22, .y = audio_bar.y + 2, .w = audio_bar.w -| 28, .h = 18 }, "Audio service unavailable", .left, theme.text_secondary, 1);
        }

        // 3. 3x2 quick-launch tile grid.
        const grid_top: i16 = body_top + 98;
        const gap: u16 = 6;
        const tile_w: u16 = (content_w -| gap * 2) / 3;
        const tile_h: u16 = 52;
        var idx: usize = 0;
        while (idx < tile_count) : (idx += 1) {
            const col: u16 = @intCast(idx % 3);
            const row: u16 = @intCast(idx / 3);
            const tx: i16 = margin + @as(i16, @intCast(col * (tile_w + gap)));
            const ty: i16 = grid_top + @as(i16, @intCast(row * (tile_h + gap)));
            const rect = Rect{ .x = tx, .y = ty, .w = tile_w, .h = tile_h };
            const focused = (self.focus_idx == idx + 2);
            canvas.fillRect(rect, if (focused) theme.accent else theme.card);
            canvas.strokeRect(rect, if (focused) 2 else 1, if (focused) theme.accent else theme.border);
            dispatcher.registerHit(rect, 100, @intCast(idx + 2));

            const badge_bg: canvas_mod.Color = if (focused) theme.accent_fg else switch (idx) {
                0 => .accent_blue,
                1 => .accent_amber,
                2 => .accent_purple,
                3 => .accent_teal,
                4 => .accent_green,
                else => .paper_muted,
            };
            const badge_fg: canvas_mod.Color = if (focused) theme.accent else .pure_white;
            var num_buf: [4]u8 = undefined;
            const num_str = std.fmt.bufPrint(&num_buf, "{d}", .{idx + 1}) catch "?";
            _ = canvas.drawBadge(tx + 6, ty + 6, num_str, badge_bg, badge_fg);

            canvas.drawTextInRect(
                .{ .x = tx + 4, .y = ty + 24, .w = tile_w -| 8, .h = 20 },
                tile_labels[idx],
                .center,
                if (focused) theme.accent_fg else theme.text_primary,
                1,
            );
        }
    }

    fn findRecentBook(self: *const HomeScreen, services: *const ServiceBundle) ?BookMeta {
        _ = self;
        const lib = services.library orelse return null;
        const count = lib.bookCount();
        if (count == 0) return null;
        if (lib.lastOpenedBookId()) |last_id| {
            var i: usize = 0;
            while (i < count) : (i += 1) {
                if (lib.getBook(i)) |b| {
                    if (b.id == last_id) return b;
                }
            }
        }
        return lib.getBook(0);
    }
};

// --- Library Shelf Screen ---

pub const LibraryFilter = enum(u8) {
    all,
    favorites,
    epub,
    pdf,
    cbz,
    rabook,

    pub fn label(self: LibraryFilter) []const u8 {
        return switch (self) {
            .all => "All",
            .favorites => "Fav",
            .epub => "EPUB",
            .pdf => "PDF",
            .cbz => "CBZ",
            .rabook => "RAB",
        };
    }

    pub fn next(self: LibraryFilter) LibraryFilter {
        return @fromBackingInt(@intCast((@backingInt(self) + 1) % 6));
    }

    pub fn matches(self: LibraryFilter, b: BookMeta) bool {
        return switch (self) {
            .all => true,
            .favorites => b.favorite,
            .epub => b.format == .epub,
            .pdf => b.format == .pdf,
            .cbz => b.format == .cbz,
            .rabook => b.format == .rabook,
        };
    }
};

pub const LibrarySort = enum(u8) {
    recent,
    title,

    pub fn label(self: LibrarySort) []const u8 {
        return switch (self) {
            .recent => "Recent",
            .title => "Title",
        };
    }

    pub fn next(self: LibrarySort) LibrarySort {
        return switch (self) {
            .recent => .title,
            .title => .recent,
        };
    }
};

pub const LibraryScreen = struct {
    filter: LibraryFilter = .all,
    sort_mode: LibrarySort = .recent,
    selected: usize = 0,
    scroll: usize = 0,

    pub const max_items: usize = 32;
    const visible_rows: usize = 5;

    fn collectBooks(self: *const LibraryScreen, services: *const ServiceBundle, out: *[max_items]BookMeta) usize {
        const lib = services.library orelse return 0;
        var n: usize = 0;
        const total = lib.bookCount();
        var i: usize = 0;
        while (i < total and n < max_items) : (i += 1) {
            if (lib.getBook(i)) |b| {
                if (self.filter.matches(b)) {
                    out[n] = b;
                    n += 1;
                }
            }
        }
        // Deterministic insertion sort by recent_rank or title.
        var a: usize = 1;
        while (a < n) : (a += 1) {
            const key = out[a];
            var j: usize = a;
            while (j > 0 and self.comesBefore(key, out[j - 1])) : (j -= 1) {
                out[j] = out[j - 1];
            }
            out[j] = key;
        }
        return n;
    }

    fn comesBefore(self: *const LibraryScreen, lhs: BookMeta, rhs: BookMeta) bool {
        return switch (self.sort_mode) {
            .recent => lhs.recent_rank < rhs.recent_rank,
            .title => std.mem.order(u8, lhs.title, rhs.title) == .lt,
        };
    }

    pub fn handleEvent(
        self: *LibraryScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        var books: [max_items]BookMeta = undefined;
        const count = self.collectBooks(services, &books);
        if (count == 0) {
            self.selected = 0;
            self.scroll = 0;
        } else if (self.selected >= count) {
            self.selected = count - 1;
        }

        switch (event) {
            .key => |k| switch (k) {
                .back => return ScreenOutcome.pop,
                .tab_next, .right => {
                    self.filter = self.filter.next();
                    self.selected = 0;
                    self.scroll = 0;
                    return ScreenOutcome.redraw;
                },
                .left, .tab_prev => {
                    const idx = (@backingInt(self.filter) + 5) % 6;
                    self.filter = @fromBackingInt(@intCast(idx));
                    self.selected = 0;
                    self.scroll = 0;
                    return ScreenOutcome.redraw;
                },
                .menu => {
                    self.sort_mode = self.sort_mode.next();
                    return ScreenOutcome.redraw;
                },
                .bookmark => {
                    if (count > 0) {
                        if (services.library) |lib| _ = lib.toggleFavorite(books[self.selected].id);
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.ignored;
                },
                .down => {
                    if (self.selected + 1 < count) {
                        self.selected += 1;
                        if (self.selected >= self.scroll + visible_rows) self.scroll = self.selected - visible_rows + 1;
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.ignored;
                },
                .up => {
                    if (self.selected > 0) {
                        self.selected -= 1;
                        if (self.selected < self.scroll) self.scroll = self.selected;
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.ignored;
                },
                .select => {
                    if (count > 0) return self.openBookMeta(books[self.selected], services);
                    return ScreenOutcome.ignored;
                },
                else => return ScreenOutcome.ignored,
            },
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    if (hit.action_id == 200 and hit.param < 6) {
                        self.filter = @fromBackingInt(@intCast(hit.param));
                        self.selected = 0;
                        self.scroll = 0;
                        return ScreenOutcome.redraw;
                    }
                    if (hit.action_id == 201) {
                        self.sort_mode = self.sort_mode.next();
                        return ScreenOutcome.redraw;
                    }
                    if (hit.action_id == 202 and hit.param < count) {
                        self.selected = hit.param;
                        return self.openBookMeta(books[hit.param], services);
                    }
                }
                return ScreenOutcome.ignored;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn openBookMeta(self: *const LibraryScreen, book: BookMeta, services: *const ServiceBundle) ScreenOutcome {
        _ = self;
        if (services.library) |lib| lib.markOpened(book.id);
        if (services.book) |bk| _ = bk.openBook(book.id);
        return ScreenOutcome.navigate(.reader);
    }

    pub fn render(
        self: *const LibraryScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        // Filter strip.
        const strip = Rect{ .x = 0, .y = body_top, .w = w, .h = 20 };
        canvas.fillRect(strip, theme.surface);
        canvas.drawHLine(0, body_top + 19, w, theme.border);

        var tx: i16 = 6;
        var f_idx: u8 = 0;
        while (f_idx < 6) : (f_idx += 1) {
            const flt: LibraryFilter = @fromBackingInt(@intCast(f_idx));
            const active = (flt == self.filter);
            const pill_w = canvas.drawBadge(
                tx,
                body_top + 3,
                flt.label(),
                if (active) theme.accent else theme.card,
                if (active) theme.accent_fg else theme.text_primary,
            );
            dispatcher.registerHit(.{ .x = tx, .y = body_top + 2, .w = pill_w, .h = 16 }, 200, f_idx);
            tx += @as(i16, @intCast(pill_w)) + 4;
        }

        const sort_rect = Rect{ .x = @as(i16, @intCast(w)) - 58, .y = body_top + 3, .w = 52, .h = 13 };
        canvas.fillRect(sort_rect, theme.card);
        canvas.strokeRect(sort_rect, 1, theme.border);
        canvas.drawTextInRect(sort_rect, self.sort_mode.label(), .center, theme.text_secondary, 1);
        dispatcher.registerHit(sort_rect, 201, 0);

        // Book list rows.
        var books: [max_items]BookMeta = undefined;
        const count = self.collectBooks(services, &books);
        if (count == 0) {
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 50, .w = w -| 24, .h = 20 }, "No matching books", .center, theme.text_secondary, 1);
        } else {
            var row: usize = 0;
            while (row < visible_rows and self.scroll + row < count) : (row += 1) {
                const idx = self.scroll + row;
                const b = books[idx];
                const ry: i16 = body_top + 24 + @as(i16, @intCast(row * 34));
                const r = Rect{ .x = 8, .y = ry, .w = w -| 16, .h = 31 };
                const sel = (idx == self.selected);
                canvas.fillRect(r, if (sel) theme.accent_soft else theme.card);
                canvas.strokeRect(r, if (sel) 2 else 1, if (sel) theme.accent else theme.border);
                dispatcher.registerHit(r, 202, @intCast(idx));

                _ = canvas.drawBadge(r.x + 5, r.y + 4, b.format.badge(), b.format.color(), .pure_white);
                canvas.drawTextInRect(.{ .x = r.x + 42, .y = r.y + 4, .w = r.w -| 96, .h = 10 }, b.title, .left, theme.text_primary, 1);
                if (b.favorite) {
                    canvas.drawText(r.x + @as(i16, @intCast(r.w)) - 14, r.y + 5, "*", .accent_amber, 1);
                }
                canvas.drawTextInRect(.{ .x = r.x + 42, .y = r.y + 17, .w = r.w -| 116, .h = 10 }, b.author, .left, theme.text_secondary, 1);
                canvas.drawProgressBar(.{ .x = r.x + @as(i16, @intCast(r.w)) - 70, .y = r.y + 18, .w = 46, .h = 7 }, b.progress_pct, theme.surface, theme.accent, theme.border);
                var pbuf: [8]u8 = undefined;
                const pstr = std.fmt.bufPrint(&pbuf, "{d}%", .{b.progress_pct}) catch "";
                canvas.drawTextInRect(.{ .x = r.x + @as(i16, @intCast(r.w)) - 22, .y = r.y + 16, .w = 18, .h = 10 }, pstr, .right, theme.text_secondary, 1);
            }
        }

        // Footer hint.
        const fy: i16 = @as(i16, @intCast(canvas.height)) - 16;
        canvas.fillRect(.{ .x = 0, .y = fy, .w = w, .h = 16 }, theme.surface);
        canvas.drawHLine(0, fy, w, theme.border);
        canvas.drawTextInRect(.{ .x = 6, .y = fy + 2, .w = w -| 12, .h = 12 }, "Tab:Filter  Menu:Sort  Fav:Star  OK:Read", .center, theme.text_secondary, 1);
    }
};

// --- File Browser Screen ---

pub const FileBrowserScreen = struct {
    selected: usize = 0,
    scroll: usize = 0,

    const visible_rows: usize = 7;

    pub fn handleEvent(
        self: *FileBrowserScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        const fs = services.fs orelse {
            return switch (event) {
                .key => |k| if (k == .back) ScreenOutcome.pop else ScreenOutcome.ignored,
                else => ScreenOutcome.ignored,
            };
        };
        const count = fs.entryCount();
        if (count == 0) {
            self.selected = 0;
            self.scroll = 0;
        } else if (self.selected >= count) {
            self.selected = count - 1;
        }

        switch (event) {
            .key => |k| switch (k) {
                .back => {
                    if (fs.goParent()) {
                        self.selected = 0;
                        self.scroll = 0;
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.pop;
                },
                .down => {
                    if (self.selected + 1 < count) {
                        self.selected += 1;
                        if (self.selected >= self.scroll + visible_rows) self.scroll = self.selected - visible_rows + 1;
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.ignored;
                },
                .up => {
                    if (self.selected > 0) {
                        self.selected -= 1;
                        if (self.selected < self.scroll) self.scroll = self.selected;
                        return ScreenOutcome.redraw;
                    }
                    return ScreenOutcome.ignored;
                },
                .select => return self.activateEntry(services, self.selected),
                else => return ScreenOutcome.ignored,
            },
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    if (hit.action_id == 300) {
                        if (fs.goParent()) {
                            self.selected = 0;
                            self.scroll = 0;
                            return ScreenOutcome.redraw;
                        }
                        return ScreenOutcome.pop;
                    }
                    if (hit.action_id == 301 and hit.param < count) {
                        self.selected = hit.param;
                        return self.activateEntry(services, hit.param);
                    }
                }
                return ScreenOutcome.ignored;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn activateEntry(self: *FileBrowserScreen, services: *const ServiceBundle, idx: usize) ScreenOutcome {
        const fs = services.fs orelse return ScreenOutcome.ignored;
        const entry = fs.getEntry(idx) orelse return ScreenOutcome.ignored;
        if (entry.is_dir) {
            if (fs.enterDir(entry.name)) {
                self.selected = 0;
                self.scroll = 0;
                return ScreenOutcome.redraw;
            }
            return ScreenOutcome.ignored;
        }
        if (entry.is_audio) {
            if (services.audio) |aud| _ = aud.playPath(entry.path);
            return ScreenOutcome.navigate(.audio);
        }
        if (entry.book_format != .unknown) {
            if (services.book) |bk| _ = bk.openPath(entry.path);
            return ScreenOutcome.navigate(.reader);
        }
        return ScreenOutcome.redraw;
    }

    pub fn render(
        self: *const FileBrowserScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const fs = services.fs orelse {
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 60, .w = w -| 24, .h = 20 }, "Filesystem service unavailable", .center, theme.text_secondary, 1);
            return;
        };

        // Path breadcrumb bar.
        const bar = Rect{ .x = 0, .y = body_top, .w = w, .h = 20 };
        canvas.fillRect(bar, theme.surface);
        canvas.drawHLine(0, body_top + 19, w, theme.border);
        const up_btn = Rect{ .x = 6, .y = body_top + 3, .w = 24, .h = 14 };
        canvas.fillRect(up_btn, theme.card);
        canvas.strokeRect(up_btn, 1, theme.border);
        canvas.drawTextInRect(up_btn, "..", .center, theme.text_primary, 1);
        dispatcher.registerHit(up_btn, 300, 0);
        canvas.drawTextInRect(.{ .x = 36, .y = body_top + 4, .w = w -| 44, .h = 12 }, fs.currentPath(), .left, theme.text_primary, 1);

        // File rows.
        const count = fs.entryCount();
        var row: usize = 0;
        while (row < visible_rows and self.scroll + row < count) : (row += 1) {
            const idx = self.scroll + row;
            const entry = fs.getEntry(idx) orelse continue;
            const ry: i16 = body_top + 23 + @as(i16, @intCast(row * 24));
            const r = Rect{ .x = 6, .y = ry, .w = w -| 12, .h = 22 };
            const sel = (idx == self.selected);
            canvas.fillRect(r, if (sel) theme.accent_soft else theme.card);
            canvas.strokeRect(r, if (sel) 2 else 1, if (sel) theme.accent else theme.border);
            dispatcher.registerHit(r, 301, @intCast(idx));

            const badge_txt: []const u8 = if (entry.is_dir)
                "DIR"
            else if (entry.is_audio)
                "AUD"
            else
                entry.book_format.badge();
            const badge_col: canvas_mod.Color = if (entry.is_dir)
                .accent_amber
            else if (entry.is_audio)
                .accent_teal
            else
                entry.book_format.color();
            _ = canvas.drawBadge(r.x + 4, r.y + 4, badge_txt, badge_col, .pure_white);
            canvas.drawTextInRect(.{ .x = r.x + 40, .y = r.y + 4, .w = r.w -| 96, .h = 14 }, entry.name, .left, theme.text_primary, 1);

            if (!entry.is_dir) {
                var sbuf: [16]u8 = undefined;
                const sstr = std.fmt.bufPrint(&sbuf, "{d}KB", .{entry.size_kb}) catch "";
                canvas.drawTextInRect(.{ .x = r.x + @as(i16, @intCast(r.w)) - 54, .y = r.y + 4, .w = 48, .h = 14 }, sstr, .right, theme.text_secondary, 1);
            }
        }

        // Storage usage footer.
        const fy: i16 = @as(i16, @intCast(canvas.height)) - 20;
        canvas.fillRect(.{ .x = 0, .y = fy, .w = w, .h = 20 }, theme.surface);
        canvas.drawHLine(0, fy, w, theme.border);
        const st = fs.storageStats();
        const pct: u8 = if (st.total_mb > 0) @intCast(@min((st.used_mb * 100) / st.total_mb, 100)) else 0;
        canvas.drawProgressBar(.{ .x = 8, .y = fy + 6, .w = 110, .h = 8 }, pct, theme.card, theme.accent, theme.border);
        var mb_buf: [32]u8 = undefined;
        const mb_str = std.fmt.bufPrint(&mb_buf, "Storage: {d}/{d} MB", .{ st.used_mb, st.total_mb }) catch "";
        canvas.drawTextInRect(.{ .x = 124, .y = fy + 4, .w = w -| 132, .h = 12 }, mb_str, .right, theme.text_secondary, 1);
    }
};

// --- tests ---

test "library filter matches expected book formats" {
    const sample = BookMeta{
        .id = 1,
        .title = "Test",
        .author = "Auth",
        .format = .cbz,
        .page_cur = 1,
        .page_total = 10,
        .progress_pct = 10,
        .favorite = true,
        .recent_rank = 1,
    };
    try std.testing.expect(LibraryFilter.all.matches(sample));
    try std.testing.expect(LibraryFilter.favorites.matches(sample));
    try std.testing.expect(LibraryFilter.cbz.matches(sample));
    try std.testing.expect(!LibraryFilter.epub.matches(sample));
}
