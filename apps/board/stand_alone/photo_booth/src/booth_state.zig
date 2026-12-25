//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure state machine for the EK-RA8D2 photo_booth application (photo + video + effects).

pub const effects = @import("effects.zig");

pub const CaptureMode = enum(u8) {
    photo = 0,
    video = 1,

    pub fn toggle(self: CaptureMode) CaptureMode {
        return if (self == .photo) .video else .photo;
    }

    pub fn label(self: CaptureMode) [*:0]const u8 {
        return if (self == .photo) "PHOTO" else "VIDEO";
    }
};

pub const RunState = enum(u8) {
    viewfinder = 0,
    countdown = 1,
    capturing = 2,
    recording = 3,
    review = 4,

    pub fn label(self: RunState) [*:0]const u8 {
        return switch (self) {
            .viewfinder => "VIEWFINDER",
            .countdown => "COUNTDOWN",
            .capturing => "CAPTURE",
            .recording => "REC",
            .review => "REVIEW",
        };
    }
};

pub const InputEvent = enum {
    none,
    next_effect,
    toggle_mode,
    shutter,
    tick,
};

pub const TickAction = enum {
    none,
    capture_photo,
    record_video_frame,
    finish_review,
};

pub const k_countdown_ticks: u8 = 3;
pub const k_review_ticks: u8 = 12;

pub const BoothState = struct {
    mode: CaptureMode = .photo,
    run_state: RunState = .viewfinder,
    effect: effects.Effect = .normal,
    countdown_remaining: u8 = 0,
    review_remaining: u8 = 0,
    photo_count: u32 = 0,
    video_clip_count: u32 = 0,
    video_frames_in_clip: u32 = 0,
    total_encoded_bytes: u32 = 0,
    last_jpeg_bytes: u32 = 0,
    camera_ready: bool = false,
    tick_counter: u32 = 0,

    pub fn handleInput(self: *BoothState, ev: InputEvent) TickAction {
        return switch (ev) {
            .none => .none,
            .next_effect => blk: {
                self.effect = self.effect.next();
                break :blk .none;
            },
            .toggle_mode => blk: {
                if (self.run_state == .recording or self.run_state == .countdown) {
                    self.run_state = .viewfinder;
                }
                self.mode = self.mode.toggle();
                self.countdown_remaining = 0;
                break :blk .none;
            },
            .shutter => self.handleShutter(),
            .tick => self.handleTick(),
        };
    }

    fn handleShutter(self: *BoothState) TickAction {
        if (self.mode == .photo) {
            if (self.run_state == .viewfinder or self.run_state == .review) {
                self.run_state = .countdown;
                self.countdown_remaining = k_countdown_ticks;
                return .none;
            }
            if (self.run_state == .countdown) {
                self.run_state = .capturing;
                self.countdown_remaining = 0;
                return .capture_photo;
            }
            return .none;
        }
        if (self.run_state == .recording) {
            self.run_state = .review;
            self.review_remaining = k_review_ticks;
            return .none;
        }
        self.run_state = .recording;
        self.video_clip_count +%= 1;
        self.video_frames_in_clip = 0;
        return .record_video_frame;
    }

    fn handleTick(self: *BoothState) TickAction {
        self.tick_counter +%= 1;
        return switch (self.run_state) {
            .countdown => blk: {
                if (self.countdown_remaining > 1) {
                    self.countdown_remaining -= 1;
                    break :blk .none;
                }
                self.countdown_remaining = 0;
                self.run_state = .capturing;
                break :blk .capture_photo;
            },
            .recording => blk: {
                self.video_frames_in_clip +%= 1;
                break :blk .record_video_frame;
            },
            .review => blk: {
                if (self.review_remaining > 1) {
                    self.review_remaining -= 1;
                    break :blk .none;
                }
                self.review_remaining = 0;
                self.run_state = .viewfinder;
                break :blk .finish_review;
            },
            else => .none,
        };
    }

    pub fn recordEncodedPhoto(self: *BoothState, jpeg_bytes: u32) void {
        self.photo_count +%= 1;
        self.last_jpeg_bytes = jpeg_bytes;
        self.total_encoded_bytes +%= jpeg_bytes;
        self.run_state = .review;
        self.review_remaining = k_review_ticks;
    }

    pub fn recordEncodedVideoFrame(self: *BoothState, jpeg_bytes: u32) void {
        self.last_jpeg_bytes = jpeg_bytes;
        self.total_encoded_bytes +%= jpeg_bytes;
    }
};
