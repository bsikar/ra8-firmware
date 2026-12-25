//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Audio Player screen wired to AudioService: Now Playing, Queue, Artist/Album
//! browser, 10-band graphic EQ with presets, and ReplayGain controls.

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
const AudioService = services_mod.AudioService;

const body_top: i16 = @intCast(status_bar.bar_height);

pub const AudioTab = enum(u8) {
    now_playing = 0,
    queue = 1,
    browser = 2,
    eq = 3,

    pub fn label(self: AudioTab) []const u8 {
        return switch (self) {
            .now_playing => "Playing",
            .queue => "Queue",
            .browser => "Browse",
            .eq => "EQ / RG",
        };
    }

    pub fn next(self: AudioTab) AudioTab {
        return @fromBackingInt(@intCast((@backingInt(self) + 1) % 4));
    }

    pub fn prev(self: AudioTab) AudioTab {
        return @fromBackingInt(@intCast((@backingInt(self) + 3) % 4));
    }
};

pub const BrowserLevel = enum(u8) {
    artists,
    albums,
    tracks,
};

pub const AudioScreen = struct {
    tab: AudioTab = .now_playing,
    queue_selected: usize = 0,
    browser_level: BrowserLevel = .artists,
    artist_idx: usize = 0,
    album_idx: usize = 0,
    track_idx: usize = 0,
    eq_band_selected: usize = 0,

    pub fn handleEvent(
        self: *AudioScreen,
        event: InputEvent,
        services: *const ServiceBundle,
        dispatcher: *const InputDispatcher,
    ) ScreenOutcome {
        const aud = services.audio orelse {
            return switch (event) {
                .key => |k| if (k == .back) ScreenOutcome.pop else ScreenOutcome.ignored,
                else => ScreenOutcome.ignored,
            };
        };

        switch (event) {
            .touch => |t| {
                if (t.kind != .tap) return ScreenOutcome.ignored;
                if (dispatcher.hitTest(t.x, t.y)) |hit| {
                    return self.handleHit(hit.action_id, hit.param, aud);
                }
                return ScreenOutcome.ignored;
            },
            .key => |k| {
                if (k == .tab_next) {
                    self.tab = self.tab.next();
                    return ScreenOutcome.redraw;
                }
                if (k == .tab_prev) {
                    self.tab = self.tab.prev();
                    return ScreenOutcome.redraw;
                }
                return switch (self.tab) {
                    .now_playing => self.handleNowPlayingKey(k, aud),
                    .queue => self.handleQueueKey(k, aud),
                    .browser => self.handleBrowserKey(k, aud),
                    .eq => self.handleEqKey(k, aud),
                };
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleHit(self: *AudioScreen, action_id: u16, param: u16, aud: AudioService) ScreenOutcome {
        return switch (action_id) {
            500 => {
                if (param < 4) self.tab = @fromBackingInt(@intCast(param));
                return ScreenOutcome.redraw;
            },
            501 => {
                switch (param) {
                    0 => aud.prevTrack(),
                    1 => aud.playPause(),
                    2 => aud.nextTrack(),
                    3 => aud.toggleShuffle(),
                    4 => aud.cycleRepeat(),
                    else => {},
                }
                return ScreenOutcome.redraw;
            },
            502 => {
                _ = aud.playQueueIndex(param);
                self.queue_selected = param;
                return ScreenOutcome.redraw;
            },
            503 => {
                self.eq_band_selected = @min(param, 9);
                return ScreenOutcome.redraw;
            },
            else => ScreenOutcome.ignored,
        };
    }

    fn handleNowPlayingKey(self: *AudioScreen, k: input_mod.Key, aud: AudioService) ScreenOutcome {
        _ = self;
        switch (k) {
            .back => return ScreenOutcome.pop,
            .select => {
                aud.playPause();
                return ScreenOutcome.redraw;
            },
            .right => {
                aud.seekDelta(10);
                return ScreenOutcome.redraw;
            },
            .left => {
                aud.seekDelta(-10);
                return ScreenOutcome.redraw;
            },
            .down, .page_next => {
                aud.nextTrack();
                return ScreenOutcome.redraw;
            },
            .up, .page_prev => {
                aud.prevTrack();
                return ScreenOutcome.redraw;
            },
            .bookmark => {
                aud.toggleShuffle();
                return ScreenOutcome.redraw;
            },
            .menu => {
                aud.cycleRepeat();
                return ScreenOutcome.redraw;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleQueueKey(self: *AudioScreen, k: input_mod.Key, aud: AudioService) ScreenOutcome {
        const count = aud.queueCount();
        if (count == 0) {
            self.queue_selected = 0;
        } else if (self.queue_selected >= count) {
            self.queue_selected = count - 1;
        }
        switch (k) {
            .back => return ScreenOutcome.pop,
            .down => {
                if (self.queue_selected + 1 < count) self.queue_selected += 1;
                return ScreenOutcome.redraw;
            },
            .up => {
                if (self.queue_selected > 0) self.queue_selected -= 1;
                return ScreenOutcome.redraw;
            },
            .select => {
                if (count > 0) _ = aud.playQueueIndex(self.queue_selected);
                return ScreenOutcome.redraw;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    fn handleBrowserKey(self: *AudioScreen, k: input_mod.Key, aud: AudioService) ScreenOutcome {
        switch (self.browser_level) {
            .artists => {
                const count = aud.artistCount();
                switch (k) {
                    .back => return ScreenOutcome.pop,
                    .down => {
                        if (self.artist_idx + 1 < count) self.artist_idx += 1;
                        return ScreenOutcome.redraw;
                    },
                    .up => {
                        if (self.artist_idx > 0) self.artist_idx -= 1;
                        return ScreenOutcome.redraw;
                    },
                    .select, .right => {
                        if (count > 0) {
                            self.browser_level = .albums;
                            self.album_idx = 0;
                        }
                        return ScreenOutcome.redraw;
                    },
                    else => return ScreenOutcome.ignored,
                }
            },
            .albums => {
                const count = aud.albumCount(self.artist_idx);
                switch (k) {
                    .back, .left => {
                        self.browser_level = .artists;
                        return ScreenOutcome.redraw;
                    },
                    .down => {
                        if (self.album_idx + 1 < count) self.album_idx += 1;
                        return ScreenOutcome.redraw;
                    },
                    .up => {
                        if (self.album_idx > 0) self.album_idx -= 1;
                        return ScreenOutcome.redraw;
                    },
                    .select, .right => {
                        if (count > 0) {
                            self.browser_level = .tracks;
                            self.track_idx = 0;
                        }
                        return ScreenOutcome.redraw;
                    },
                    else => return ScreenOutcome.ignored,
                }
            },
            .tracks => {
                const count = aud.albumTrackCount(self.artist_idx, self.album_idx);
                switch (k) {
                    .back, .left => {
                        self.browser_level = .albums;
                        return ScreenOutcome.redraw;
                    },
                    .down => {
                        if (self.track_idx + 1 < count) self.track_idx += 1;
                        return ScreenOutcome.redraw;
                    },
                    .up => {
                        if (self.track_idx > 0) self.track_idx -= 1;
                        return ScreenOutcome.redraw;
                    },
                    .select => {
                        if (aud.getAlbumTrack(self.artist_idx, self.album_idx, self.track_idx)) |tr| {
                            _ = aud.playTrackId(tr.id);
                            self.tab = .now_playing;
                        }
                        return ScreenOutcome.redraw;
                    },
                    else => return ScreenOutcome.ignored,
                }
            },
        }
    }

    fn handleEqKey(self: *AudioScreen, k: input_mod.Key, aud: AudioService) ScreenOutcome {
        const st = aud.status();
        switch (k) {
            .back => return ScreenOutcome.pop,
            .left => {
                if (self.eq_band_selected > 0) self.eq_band_selected -= 1;
                return ScreenOutcome.redraw;
            },
            .right => {
                if (self.eq_band_selected < 9) self.eq_band_selected += 1;
                return ScreenOutcome.redraw;
            },
            .up => {
                const cur = st.eq_bands[self.eq_band_selected];
                aud.setEqBand(self.eq_band_selected, @min(cur + 1, 12));
                return ScreenOutcome.redraw;
            },
            .down => {
                const cur = st.eq_bands[self.eq_band_selected];
                aud.setEqBand(self.eq_band_selected, @max(cur - 1, -12));
                return ScreenOutcome.redraw;
            },
            .menu, .select => {
                aud.applyEqPreset(st.eq_preset.next());
                return ScreenOutcome.redraw;
            },
            .bookmark => {
                aud.cycleReplayGain();
                return ScreenOutcome.redraw;
            },
            .zoom_in => {
                aud.adjustPreamp(1);
                return ScreenOutcome.redraw;
            },
            .zoom_out => {
                aud.adjustPreamp(-1);
                return ScreenOutcome.redraw;
            },
            else => return ScreenOutcome.ignored,
        }
    }

    pub fn render(
        self: *const AudioScreen,
        canvas: *Canvas,
        theme: Theme,
        services: *const ServiceBundle,
        dispatcher: *InputDispatcher,
    ) void {
        const w = canvas.width;
        const aud = services.audio orelse {
            canvas.drawTextInRect(.{ .x = 12, .y = body_top + 60, .w = w -| 24, .h = 20 }, "Audio service unavailable", .center, theme.text_secondary, 1);
            return;
        };

        // Tab strip.
        canvas.fillRect(.{ .x = 0, .y = body_top, .w = w, .h = 20 }, theme.surface);
        canvas.drawHLine(0, body_top + 19, w, theme.border);
        const tab_w: u16 = (w -| 12) / 4;
        var ti: u8 = 0;
        while (ti < 4) : (ti += 1) {
            const tab: AudioTab = @fromBackingInt(@intCast(ti));
            const active = (tab == self.tab);
            const r = Rect{ .x = 6 + @as(i16, @intCast(ti * tab_w)) + 2, .y = body_top + 3, .w = tab_w -| 4, .h = 14 };
            canvas.fillRect(r, if (active) theme.audio_accent else theme.card);
            canvas.strokeRect(r, 1, if (active) theme.audio_accent else theme.border);
            canvas.drawTextInRect(r, tab.label(), .center, if (active) .pure_white else theme.text_primary, 1);
            dispatcher.registerHit(r, 500, ti);
        }

        switch (self.tab) {
            .now_playing => self.renderNowPlaying(canvas, theme, aud, dispatcher),
            .queue => self.renderQueue(canvas, theme, aud, dispatcher),
            .browser => self.renderBrowser(canvas, theme, aud),
            .eq => self.renderEq(canvas, theme, aud, dispatcher),
        }
    }

    fn renderNowPlaying(self: *const AudioScreen, canvas: *Canvas, theme: Theme, aud: AudioService, dispatcher: *InputDispatcher) void {
        _ = self;
        const w = canvas.width;
        const st = aud.status();
        const top = body_top + 26;

        // Album art box with stylized vinyl disc.
        const art = Rect{ .x = 10, .y = top, .w = 76, .h = 76 };
        canvas.fillRect(art, theme.surface);
        canvas.strokeRect(art, 1, theme.border);
        canvas.fillCircle(art.x + 38, art.y + 38, 28, theme.status_bg);
        canvas.fillCircle(art.x + 38, art.y + 38, 12, theme.audio_accent);
        canvas.fillCircle(art.x + 38, art.y + 38, 3, theme.card);

        // Track metadata.
        const tx: i16 = 96;
        const tw: u16 = w -| 106;
        canvas.drawTextInRect(.{ .x = tx, .y = top + 2, .w = tw, .h = 12 }, st.track.title, .left, theme.text_primary, 1);
        canvas.drawTextInRect(.{ .x = tx, .y = top + 16, .w = tw, .h = 11 }, st.track.artist, .left, theme.text_secondary, 1);
        canvas.drawTextInRect(.{ .x = tx, .y = top + 28, .w = tw, .h = 11 }, st.track.album, .left, theme.text_secondary, 1);

        var spec_buf: [32]u8 = undefined;
        const spec = std.fmt.bufPrint(&spec_buf, "{s} {d}k {d}Hz", .{
            st.track.codec,
            st.track.bitrate_kbps,
            st.track.sample_rate_hz,
        }) catch st.track.codec;
        _ = canvas.drawBadge(tx, top + 44, spec, theme.audio_accent, .pure_white);

        var rg_buf: [28]u8 = undefined;
        const rg_str = std.fmt.bufPrint(&rg_buf, "EQ:{s}  RG:{s}", .{
            st.eq_preset.label(),
            st.replay_gain.label(),
        }) catch "";
        canvas.drawText(tx, top + 62, rg_str, theme.text_secondary, 1);

        // Progress scrubber bar.
        const prog_y = top + 88;
        const pct: u8 = if (st.track.duration_sec > 0)
            @intCast(@min((@as(u32, st.position_sec) * 100) / st.track.duration_sec, 100))
        else
            0;
        canvas.drawProgressBar(.{ .x = 10, .y = prog_y, .w = w -| 20, .h = 10 }, pct, theme.surface, theme.audio_accent, theme.border);

        var t1: [8]u8 = undefined;
        var t2: [8]u8 = undefined;
        const cur_s = formatMmSs(&t1, st.position_sec);
        const tot_s = formatMmSs(&t2, st.track.duration_sec);
        canvas.drawText(10, prog_y + 13, cur_s, theme.text_secondary, 1);
        canvas.drawTextInRect(.{ .x = @as(i16, @intCast(w)) - 60, .y = prog_y + 13, .w = 50, .h = 10 }, tot_s, .right, theme.text_secondary, 1);

        // Transport controls row.
        const ctrl_y = prog_y + 30;
        const labels = [5][]const u8{
            "|<",
            if (st.state == .playing) "PAUSE" else "PLAY",
            ">|",
            if (st.shuffle) "SHUF*" else "SHUF",
            st.repeat.label(),
        };
        const bw: u16 = (w -| 20) / 5;
        var i: usize = 0;
        while (i < 5) : (i += 1) {
            const r = Rect{ .x = 10 + @as(i16, @intCast(i * bw)) + 2, .y = ctrl_y, .w = bw -| 4, .h = 24 };
            const hi = (i == 1 and st.state == .playing) or (i == 3 and st.shuffle) or (i == 4 and st.repeat != .off);
            canvas.fillRect(r, if (hi) theme.audio_accent else theme.card);
            canvas.strokeRect(r, 1, if (hi) theme.audio_accent else theme.border);
            canvas.drawTextInRect(r, labels[i], .center, if (hi) .pure_white else theme.text_primary, 1);
            dispatcher.registerHit(r, 501, @intCast(i));
        }

        // Volume footer bar.
        const vol_y = ctrl_y + 32;
        var vbuf: [16]u8 = undefined;
        const vstr = std.fmt.bufPrint(&vbuf, "Vol {d}%", .{st.volume_pct}) catch "Vol";
        canvas.drawText(10, vol_y + 1, vstr, theme.text_secondary, 1);
        canvas.drawProgressBar(.{ .x = 70, .y = vol_y, .w = w -| 80, .h = 9 }, st.volume_pct, theme.surface, theme.accent, theme.border);
    }

    fn renderQueue(self: *const AudioScreen, canvas: *Canvas, theme: Theme, aud: AudioService, dispatcher: *InputDispatcher) void {
        const w = canvas.width;
        const st = aud.status();
        const count = @min(aud.queueCount(), 6);
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const tr = aud.getQueueTrack(i) orelse continue;
            const ry: i16 = body_top + 26 + @as(i16, @intCast(i * 30));
            const r = Rect{ .x = 8, .y = ry, .w = w -| 16, .h = 27 };
            const sel = (i == self.queue_selected);
            const active = (i == st.queue_index);
            canvas.fillRect(r, if (sel) theme.accent_soft else theme.card);
            canvas.strokeRect(r, if (sel) 2 else 1, if (active) theme.audio_accent else theme.border);
            dispatcher.registerHit(r, 502, @intCast(i));

            if (active) canvas.drawText(r.x + 5, r.y + 5, ">", theme.audio_accent, 1);
            canvas.drawTextInRect(.{ .x = r.x + 16, .y = r.y + 4, .w = r.w -| 70, .h = 10 }, tr.title, .left, theme.text_primary, 1);
            canvas.drawTextInRect(.{ .x = r.x + 16, .y = r.y + 15, .w = r.w -| 70, .h = 10 }, tr.artist, .left, theme.text_secondary, 1);
            var dbuf: [8]u8 = undefined;
            canvas.drawTextInRect(.{ .x = r.x + @as(i16, @intCast(r.w)) - 50, .y = r.y + 8, .w = 44, .h = 12 }, formatMmSs(&dbuf, tr.duration_sec), .right, theme.text_secondary, 1);
        }
    }

    fn renderBrowser(self: *const AudioScreen, canvas: *Canvas, theme: Theme, aud: AudioService) void {
        const w = canvas.width;
        const header: []const u8 = switch (self.browser_level) {
            .artists => "Artists",
            .albums => aud.getArtist(self.artist_idx) orelse "Albums",
            .tracks => aud.getAlbum(self.artist_idx, self.album_idx) orelse "Tracks",
        };
        canvas.drawText(10, body_top + 26, header, theme.audio_accent, 1);
        canvas.drawHLine(8, body_top + 37, w -| 16, theme.border);

        const count: usize = switch (self.browser_level) {
            .artists => @min(aud.artistCount(), 6),
            .albums => @min(aud.albumCount(self.artist_idx), 6),
            .tracks => @min(aud.albumTrackCount(self.artist_idx, self.album_idx), 6),
        };
        const sel_idx: usize = switch (self.browser_level) {
            .artists => self.artist_idx,
            .albums => self.album_idx,
            .tracks => self.track_idx,
        };
        var i: usize = 0;
        while (i < count) : (i += 1) {
            const ry: i16 = body_top + 42 + @as(i16, @intCast(i * 28));
            const r = Rect{ .x = 8, .y = ry, .w = w -| 16, .h = 25 };
            const sel = (i == sel_idx);
            canvas.fillRect(r, if (sel) theme.accent_soft else theme.card);
            canvas.strokeRect(r, if (sel) 2 else 1, if (sel) theme.audio_accent else theme.border);
            const label: []const u8 = switch (self.browser_level) {
                .artists => aud.getArtist(i) orelse "",
                .albums => aud.getAlbum(self.artist_idx, i) orelse "",
                .tracks => if (aud.getAlbumTrack(self.artist_idx, self.album_idx, i)) |t| t.title else "",
            };
            canvas.drawTextInRect(.{ .x = r.x + 8, .y = r.y + 6, .w = r.w -| 28, .h = 13 }, label, .left, theme.text_primary, 1);
            if (self.browser_level != .tracks) {
                canvas.drawText(r.x + @as(i16, @intCast(r.w)) - 14, r.y + 8, ">", theme.text_secondary, 1);
            }
        }
    }

    fn renderEq(self: *const AudioScreen, canvas: *Canvas, theme: Theme, aud: AudioService, dispatcher: *InputDispatcher) void {
        const w = canvas.width;
        const st = aud.status();

        // Top EQ Preset & ReplayGain summary card.
        const top_card = Rect{ .x = 8, .y = body_top + 25, .w = w -| 16, .h = 28 };
        canvas.fillRect(top_card, theme.card);
        canvas.strokeRect(top_card, 1, theme.border);
        var pbuf: [32]u8 = undefined;
        const pstr = std.fmt.bufPrint(&pbuf, "Preset: {s}", .{st.eq_preset.label()}) catch "";
        canvas.drawText(top_card.x + 6, top_card.y + 5, pstr, theme.text_primary, 1);
        var rg_buf: [36]u8 = undefined;
        const rg_str = std.fmt.bufPrint(&rg_buf, "RG: {s} ({d}dB)", .{ st.replay_gain.label(), st.preamp_db }) catch "";
        canvas.drawTextInRect(.{ .x = top_card.x + 120, .y = top_card.y + 5, .w = top_card.w -| 128, .h = 10 }, rg_str, .right, theme.audio_accent, 1);
        canvas.drawText(top_card.x + 6, top_card.y + 16, "OK:Preset  Fav:RG  Up/Dn:dB  +/-:Preamp", theme.text_secondary, 1);

        // 10-band graphic EQ area.
        const eq_box = Rect{ .x = 8, .y = body_top + 58, .w = w -| 16, .h = 148 };
        canvas.fillRect(eq_box, theme.card);
        canvas.strokeRect(eq_box, 1, theme.border);

        const zero_y: i16 = eq_box.y + 68;
        canvas.drawHLine(eq_box.x + 4, zero_y, eq_box.w -| 8, theme.border);

        const col_w: u16 = (eq_box.w -| 12) / 10;
        var b: usize = 0;
        while (b < 10) : (b += 1) {
            const db = st.eq_bands[b];
            const cx: i16 = eq_box.x + 6 + @as(i16, @intCast(b * col_w));
            const col_rect = Rect{ .x = cx, .y = eq_box.y + 6, .w = col_w -| 2, .h = eq_box.h -| 12 };
            const sel = (b == self.eq_band_selected);
            if (sel) {
                canvas.fillRect(col_rect, theme.accent_soft);
                canvas.strokeRect(col_rect, 1, theme.accent);
            }
            dispatcher.registerHit(col_rect, 503, @intCast(b));

            // Bar height: 4px per dB (max 48px above/below zero_y).
            const bar_w: u16 = @max(col_w -| 10, 6);
            const bar_x: i16 = cx + @as(i16, @intCast((col_w -| 2 -| bar_w) / 2));
            if (db >= 0) {
                const bh: u16 = @intCast(@as(u16, @intCast(db)) * 4);
                if (bh > 0) {
                    canvas.fillRect(.{ .x = bar_x, .y = zero_y - @as(i16, @intCast(bh)), .w = bar_w, .h = bh }, theme.audio_accent);
                }
            } else {
                const bh: u16 = @intCast(@as(u16, @intCast(-db)) * 4);
                canvas.fillRect(.{ .x = bar_x, .y = zero_y + 1, .w = bar_w, .h = bh }, theme.warn);
            }

            // dB value at top and frequency label at bottom.
            var dbbuf: [6]u8 = undefined;
            const db_str = std.fmt.bufPrint(&dbbuf, "{d}", .{db}) catch "";
            canvas.drawTextInRect(.{ .x = cx, .y = eq_box.y + 8, .w = col_w -| 2, .h = 9 }, db_str, .center, if (sel) theme.accent else theme.text_secondary, 1);
            canvas.drawTextInRect(.{ .x = cx, .y = eq_box.y + 130, .w = col_w -| 2, .h = 10 }, services_mod.eq_band_labels[b], .center, theme.text_primary, 1);
        }
    }
};

fn formatMmSs(buf: *[8]u8, secs: u16) []const u8 {
    return std.fmt.bufPrint(buf, "{d:0>2}:{d:0>2}", .{ secs / 60, secs % 60 }) catch "00:00";
}

test "audio time formatter and tab cycling behave deterministically" {
    var buf: [8]u8 = undefined;
    try std.testing.expectEqualStrings("03:45", formatMmSs(&buf, 225));
    try std.testing.expectEqual(AudioTab.queue, AudioTab.now_playing.next());
    try std.testing.expectEqual(AudioTab.eq, AudioTab.now_playing.prev());
}

test "inline screen_audio formatMmSs handles zero, minute rollover, and long durations" {
    var buf: [8]u8 = undefined;
    try std.testing.expectEqualStrings("00:00", formatMmSs(&buf, 0));
    try std.testing.expectEqualStrings("00:59", formatMmSs(&buf, 59));
    try std.testing.expectEqualStrings("01:00", formatMmSs(&buf, 60));
    try std.testing.expectEqualStrings("60:05", formatMmSs(&buf, 3605));
}
