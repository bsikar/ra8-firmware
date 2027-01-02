// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig DRW test helpers for `tests/misc/tests/ra8_drw*.zig`.

const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");

pub const Ra8Err = err.Err;
pub const ok = err.ok;
pub const no_mem = err.no_mem;
pub const invalid_arg = err.invalid_arg;
pub const invalid_state = err.invalid_state;
pub const invalid_size = err.invalid_size;
pub const hw_timeout = err.hw_timeout;
pub const null_ptr = err.null_ptr;

pub const ra8_board_sdram_base: usize = 0x68000000;
pub const ra8_fake_mmap_reset = mocks.ra8_fake_mmap_reset;
pub const ra8_mstp_init = hal.mstp.init;

// ---- ra8_drw -------------------------------------------------------------
pub const Ra8DrwConfig = hal.drw.Config;

pub const Ra8DrwRect = hal.drw.Rect;

pub const Ra8DrwBlend = hal.drw.Blend;

pub const Ra8DrwTexture = hal.drw.Texture;

pub const Ra8DrwLine = hal.drw.Line;

pub const Ra8DrwTriangle = hal.drw.Triangle;

pub const Ra8DrwGradient = hal.drw.Gradient;

pub const Ra8DrwEventFn = ?*const fn (?*anyopaque, u32) void;

// DFU, Decompression Limits, Comic, EPUB, and DEFLATE

pub const ra8_drw_attach_handler = hal.drw.attachHandler;
pub const ra8_drw_blit_textured_rect = hal.drw.blitTexturedRect;
pub const ra8_drw_blit_textured_subrect = hal.drw.blitTexturedSubrect;
pub const ra8_drw_cache_flush = hal.drw.cacheFlush;
pub const ra8_drw_clear_status = hal.drw.clearStatus;
pub const ra8_drw_clear_texture = hal.drw.clearTexture;
pub const ra8_drw_deinit = hal.drw.deinit;
pub const ra8_drw_dispatch = hal.drw.dispatch;
pub const ra8_drw_draw_line = hal.drw.drawLine;
pub const ra8_drw_draw_triangle = hal.drw.drawTriangle;
pub const ra8_drw_enter_stop = hal.drw.enterStop;
pub const ra8_drw_exit_stop = hal.drw.exitStop;
pub const ra8_drw_fill_rect = hal.drw.fillRect;
pub const ra8_drw_get_hwrevision = hal.drw.getHwRevision;
pub const ra8_drw_get_status = hal.drw.getStatus;
pub const ra8_drw_init = hal.drw.init;
pub const ra8_drw_load_clut = hal.drw.loadClut;
pub const ra8_drw_perf_arm = hal.drw.perfArm;
pub const ra8_drw_perf_read = hal.drw.perfRead;
pub const ra8_drw_perf_reset = hal.drw.perfReset;
pub const ra8_drw_reset = hal.drw.reset;
pub const ra8_drw_run_dlist = hal.drw.runDlist;
pub const ra8_drw_set_blend = hal.drw.setBlend;
pub const ra8_drw_set_color_key = hal.drw.setColorKey;
pub const ra8_drw_set_gradient = hal.drw.setGradient;
pub const ra8_drw_set_irq_enables = hal.drw.setIrqEnables;
pub const ra8_drw_set_pattern = hal.drw.setPattern;
pub const ra8_drw_set_pattern_enable = hal.drw.setPatternEnable;
pub const ra8_drw_set_texture = hal.drw.setTexture;
pub const ra8_drw_wait_idle = hal.drw.waitIdle;
