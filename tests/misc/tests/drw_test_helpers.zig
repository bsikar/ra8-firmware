// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig DRW test helpers for `tests/misc/tests/ra8_drw*.zig`.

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
pub const ra8_mstp_init = hal.abi.ra8_mstp_init;

// ---- ra8_drw -------------------------------------------------------------
pub const Ra8DrwConfig = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: soc.drw.Ra8DrwWriteformat = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const Ra8DrwRect = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const Ra8DrwBlend = extern struct {
    use_alpha_channel: bool = false,
    src_factor: bool = false,
    dst_factor: bool = false,
    src_invert: bool = false,
    dst_invert: bool = false,
    src_factor_alpha: bool = false,
    dst_factor_alpha: bool = false,
    src_invert_alpha: bool = false,
    dst_invert_alpha: bool = false,
    use_color2_dst: bool = false,
    global_alpha: u8 = 0,
};

pub const Ra8DrwTexture = extern struct {
    base_addr: usize = 0,
    pitch_px: u16 = 0,
    u_mask: u16 = 0,
    v_mask: u32 = 0,
    format: soc.drw.Ra8DrwReadformat = 0,
    clamp_x: bool = false,
    clamp_y: bool = false,
    filter_x: bool = false,
    filter_y: bool = false,
    enable_clut: bool = false,
    clut_565: bool = false,
    enable_color_key: bool = false,
    color_key_rgb: u32 = 0,
    enable_rle: bool = false,
    rle_pixel_width: soc.drw.Ra8DrwRlepixel = 0,
    clut_offset: u8 = 0,
};

pub const Ra8DrwLine = extern struct {
    x0: i16 = 0,
    y0: i16 = 0,
    x1: i16 = 0,
    y1: i16 = 0,
    width_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const Ra8DrwTriangle = extern struct {
    x0: i16 = 0,
    y0: i16 = 0,
    x1: i16 = 0,
    y1: i16 = 0,
    x2: i16 = 0,
    y2: i16 = 0,
    color_argb8888: u32 = 0,
};

pub const Ra8DrwGradient = extern struct {
    color1_argb8888: u32 = 0,
    color2_argb8888: u32 = 0,
};

pub const Ra8DrwEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

// DFU, Decompression Limits, Comic, EPUB, and Miniz

pub const ra8_drw_attach_handler = hal.abi.ra8_drw_attach_handler;
pub const ra8_drw_blit_textured_rect = hal.abi.ra8_drw_blit_textured_rect;
pub const ra8_drw_blit_textured_subrect = hal.abi.ra8_drw_blit_textured_subrect;
pub const ra8_drw_cache_flush = hal.abi.ra8_drw_cache_flush;
pub const ra8_drw_clear_status = hal.abi.ra8_drw_clear_status;
pub const ra8_drw_clear_texture = hal.abi.ra8_drw_clear_texture;
pub const ra8_drw_deinit = hal.abi.ra8_drw_deinit;
pub const ra8_drw_dispatch = hal.abi.ra8_drw_dispatch;
pub const ra8_drw_draw_line = hal.abi.ra8_drw_draw_line;
pub const ra8_drw_draw_triangle = hal.abi.ra8_drw_draw_triangle;
pub const ra8_drw_enter_stop = hal.abi.ra8_drw_enter_stop;
pub const ra8_drw_exit_stop = hal.abi.ra8_drw_exit_stop;
pub const ra8_drw_fill_rect = hal.abi.ra8_drw_fill_rect;
pub const ra8_drw_get_hwrevision = hal.abi.ra8_drw_get_hwrevision;
pub const ra8_drw_get_status = hal.abi.ra8_drw_get_status;
pub const ra8_drw_init = hal.abi.ra8_drw_init;
pub const ra8_drw_load_clut = hal.abi.ra8_drw_load_clut;
pub const ra8_drw_perf_arm = hal.abi.ra8_drw_perf_arm;
pub const ra8_drw_perf_read = hal.abi.ra8_drw_perf_read;
pub const ra8_drw_perf_reset = hal.abi.ra8_drw_perf_reset;
pub const ra8_drw_reset = hal.abi.ra8_drw_reset;
pub const ra8_drw_run_dlist = hal.abi.ra8_drw_run_dlist;
pub const ra8_drw_set_blend = hal.abi.ra8_drw_set_blend;
pub const ra8_drw_set_color_key = hal.abi.ra8_drw_set_color_key;
pub const ra8_drw_set_gradient = hal.abi.ra8_drw_set_gradient;
pub const ra8_drw_set_irq_enables = hal.abi.ra8_drw_set_irq_enables;
pub const ra8_drw_set_pattern = hal.abi.ra8_drw_set_pattern;
pub const ra8_drw_set_pattern_enable = hal.abi.ra8_drw_set_pattern_enable;
pub const ra8_drw_set_texture = hal.abi.ra8_drw_set_texture;
pub const ra8_drw_wait_idle = hal.abi.ra8_drw_wait_idle;
