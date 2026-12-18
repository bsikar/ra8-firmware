//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for Flash (`ra8_flash*.h`,
//! `flash_test_util.h`), Host (`ra8_host.h`), Arena (`fw_arena.h`), and
//! Imgdec (`fw_imgdec*.h`) tests in `tests/misc/tests/`.

const std = @import("std");
const common = @import("ui_common_compat");
const fw_mem = @import("fw_mem");
const fw_imgdec = @import("fw_imgdec");
const ra8_io = @import("ra8_io");

// ---- fw_core.err (via ui_common_compat) ------------------------------------
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

// ---- Host fake MMAP / MMIO / Logging (via ui_common_compat) ----------------
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_log_byte_sink_fn_t = common.ra8_log_byte_sink_fn_t;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// ---- Flash (`ra8_flash_types.h`, `ra8_flash_core.h`, `ra8_flash_fsp.h`) ----
pub const ra8_flash_world_t = u8;
pub const k_ra8_flash_world_ns: ra8_flash_world_t = 0;
pub const k_ra8_flash_world_s: ra8_flash_world_t = 1;

pub const ra8_flash_irq_src_t = u8;
pub const k_ra8_flash_irq_code_ecc_ted: ra8_flash_irq_src_t = 0;
pub const k_ra8_flash_irq_code_ecc_dec: ra8_flash_irq_src_t = 1;
pub const k_ra8_flash_irq_extra_ecc_ted: ra8_flash_irq_src_t = 2;
pub const k_ra8_flash_irq_extra_ecc_dec: ra8_flash_irq_src_t = 3;
pub const k_ra8_flash_irq_program_err: ra8_flash_irq_src_t = 4;
pub const k_ra8_flash_irq_extra_err: ra8_flash_irq_src_t = 5;
pub const k_ra8_flash_irq_extra_cmdlk: ra8_flash_irq_src_t = 6;
pub const k_ra8_flash_irq_extra_ready: ra8_flash_irq_src_t = 7;
pub const k_ra8_flash_irq_count: ra8_flash_irq_src_t = 8;

pub const ra8_flash_startup_t = u8;
pub const k_ra8_flash_startup_default: ra8_flash_startup_t = 0;
pub const k_ra8_flash_startup_alternate: ra8_flash_startup_t = 1;
pub const k_ra8_flash_startup_btflg: ra8_flash_startup_t = 2;

pub const ra8_flash_arc_id_t = u8;
pub const k_ra8_flash_arc_sec: ra8_flash_arc_id_t = 0;
pub const k_ra8_flash_arc_oembl: ra8_flash_arc_id_t = 1;
pub const k_ra8_flash_arc_nsec_0: ra8_flash_arc_id_t = 2;
pub const k_ra8_flash_arc_nsec_1: ra8_flash_arc_id_t = 3;
pub const k_ra8_flash_arc_nsec_2: ra8_flash_arc_id_t = 4;
pub const k_ra8_flash_arc_nsec_3: ra8_flash_arc_id_t = 5;
pub const k_ra8_flash_arc_count: ra8_flash_arc_id_t = 6;

pub const ra8_flash_cfg_t = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

pub const ra8_flash_status_ext_t = extern struct {
    mrcps: u8 = 0,
    mastat: u8 = 0,
    mrezs: u8 = 0,
    mcmdr: u16 = 0,
    mstatr: u32 = 0,
};

pub const ra8_flash_status_t = extern struct {
    programming_busy: bool = false,
    erase_busy: bool = false,
    illegal_command: bool = false,
    voltage_error: bool = false,
    sector_protected: bool = false,
    program_error: bool = false,
    ecc_error: bool = false,
};

pub const ra8_flash_isr_event_t = extern struct {
    src: ra8_flash_irq_src_t = 0,
    fault_addr: u32 = 0,
    status_word: u32 = 0,
    user_ctx: ?*anyopaque = null,
};

pub const ra8_flash_callback_t = ?*const fn ([*c]const ra8_flash_isr_event_t) callconv(.c) void;

pub extern fn ra8_flash_init(cfg: [*c]const ra8_flash_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_get_status(out_status: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_get_extended_status(out: [*c]ra8_flash_status_ext_t) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_clear_status(mask: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_write_block(mram_addr: u32, src: [*c]const u8, len: u32, world: ra8_flash_world_t) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_erase_block(mram_addr: u32, world: ra8_flash_world_t) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_set_rww_disable(disable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_block_protect_set(world: ra8_flash_world_t, lock: bool, permanent: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_set_startup_area(target: ra8_flash_startup_t, temporary: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_get_startup_area(out_btflg: [*c]u8, out_fspr: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_arc_increment(counter: ra8_flash_arc_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_arc_read(counter: ra8_flash_arc_id_t, out_count: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_config_set_write(target_addr: u32, words: [*c]const u16) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_zeroize_huk() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_force_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_set_security_attribution(new_msar: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_set_irq_enable(src: ra8_flash_irq_src_t, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_callback_set(cb: ra8_flash_callback_t, user_ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_dispatch_isr() callconv(.c) u32;
pub extern fn ra8_flash_set_ecc_encoder_enable(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_set_ecc_decoder_enable(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_get_ecc_error_addr(
    out_code_ted: [*c]u32,
    out_code_dec: [*c]u32,
    out_extra_ted: [*c]u32,
    out_extra_dec: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_get_program_error_addr(out_addr: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_update_clock_freq(mrcfreq_mhz: u16, mrefreq_mhz: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_msuinitr_kick() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_set_update_transfer(list_select: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_get_update_status(out_busy: [*c]u8, out_done: [*c]u8, out_err: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_extra_mram_write(mram_addr: u32, src: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_extra_mram_erase(mram_addr: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_enter_pe_mode() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_exit_pe_mode() callconv(.c) ra8_err_t;

pub extern fn ra8_flash_open(cfg: [*c]const ra8_flash_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_close() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_erase(address: usize, num_blocks: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_write(address: usize, src: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_blank_check(address: usize, len: u32, out_blank: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_status(out: [*c]ra8_flash_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_suspend() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_resume() callconv(.c) ra8_err_t;
pub extern fn ra8_flash_lock_set(addr: usize, lock_bits: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_flash_set_window(low: usize, high: usize) callconv(.c) ra8_err_t;

// ---- Flash test fixture (`flash_test_util.h`) ------------------------------
pub const ra8_flash_test_const_t = u32;
pub const k_test_mrcfreq_mhz: ra8_flash_test_const_t = 200;
pub const k_test_mrefreq_mhz: ra8_flash_test_const_t = 100;
pub const k_test_bad_freq: ra8_flash_test_const_t = 0xFFFF;
pub const k_test_bad_efreq: ra8_flash_test_const_t = 0x0200;

pub const ra8_flash_test_addr_t = u32;
pub const k_test_addr_below_mram: ra8_flash_test_addr_t = 0x01FFFFF0;
pub const k_test_addr_in_mram: ra8_flash_test_addr_t = 0x02000020;
pub const k_test_addr_misaligned: ra8_flash_test_addr_t = 0x02000005;
pub const k_test_addr_above_mram: ra8_flash_test_addr_t = 0x02100000;
pub const k_test_addr_extra_in: ra8_flash_test_addr_t = 0x02C9F040;
pub const k_test_addr_extra_bad: ra8_flash_test_addr_t = 0x03100000;

pub fn make_cfg() ra8_flash_cfg_t {
    return .{
        .mrcfreq_mhz = @intCast(k_test_mrcfreq_mhz),
        .mrefreq_mhz = @intCast(k_test_mrefreq_mhz),
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}

// ---- Arena (`fw_arena.h`) --------------------------------------------------
pub const fw_arena_t = fw_mem.arena.Arena;

pub extern fn fw_arena_init(arena: [*c]fw_arena_t, base: ?*anyopaque, size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_carve(arena: [*c]fw_arena_t, bytes: u32, alignment: u32, out_ptr: [*c]?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_arena_remaining(arena: [*c]const fw_arena_t, out_remaining: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_high_water(arena: [*c]const fw_arena_t, out_high_water: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_reset(arena: [*c]fw_arena_t) callconv(.c) ra8_err_t;

// ---- Host composition root (`ra8_host.h`, `fw_if_fs_types.h`) --------------
pub const fw_fs_caps_t = extern struct {
    max_file_bytes: u64 = 0,
    flags: u32 = 0,
    file_workspace_bytes: u32 = 0,
    directory_workspace_bytes: u32 = 0,
    transaction_workspace_bytes: u32 = 0,
    path_max_bytes: u16 = 0,
    name_max_bytes: u16 = 0,
    max_open_files: u16 = 0,
    max_open_directories: u16 = 0,
    file_workspace_align: u8 = 0,
    directory_workspace_align: u8 = 0,
    transaction_workspace_align: u8 = 0,
};

pub const fw_fs_namespace_t = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_stream_port_t = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_transaction_port_t = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_t = extern struct {
    names: fw_fs_namespace_t = .{},
    streams: fw_fs_stream_port_t = .{},
    transactions: fw_fs_transaction_port_t = .{},
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_posix_state_t = extern struct {
    root_fd: c_int = -1,
    transaction_id: u32 = 0,
    removable_media: bool = false,
    atomic_noreplace: bool = false,
    initialized: bool = false,
};

pub const ra8_io_stream_t = ra8_io.Stream;

pub const ra8_io_stream_posix_state_t = extern struct {
    fd: c_int = -1,
};

pub const ra8_host_cfg_t = extern struct {
    root_path: [*c]const u8 = null,
    arena_base: ?*anyopaque = null,
    arena_bytes: u32 = 0,
    bind_filesystem: bool = false,
    bind_streams: bool = false,
    removable_media: bool = false,
};

pub const ra8_host_t = extern struct {
    fs: [*c]fw_fs_t = null,
    output: [*c]ra8_io_stream_t = null,
    diagnostic: [*c]ra8_io_stream_t = null,
    arena: fw_arena_t = .{},
    fs_storage: fw_fs_t = .{},
    fs_state: fw_fs_posix_state_t = .{},
    out_storage: ra8_io_stream_t = .{ .iface = null, .ctx = null },
    err_storage: ra8_io_stream_t = .{ .iface = null, .ctx = null },
    out_state: ra8_io_stream_posix_state_t = .{},
    err_state: ra8_io_stream_posix_state_t = .{},
    fs_bound: bool = false,
    opened: bool = false,
};

pub extern fn ra8_host_open(host: [*c]ra8_host_t, cfg: [*c]const ra8_host_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_host_close(host: [*c]ra8_host_t) callconv(.c) ra8_err_t;

// ---- Imgdec (`fw_imgdec.h`, `fw_imgdec_backend.h`, `fw_imgdec_name.h`, `fw_imgdec_scratch.h`)
pub const fw_imgdec_format_t = u32;
pub const k_ra8_imgdec_format_none: fw_imgdec_format_t = fw_imgdec.Format.none;
pub const k_ra8_imgdec_format_jpeg: fw_imgdec_format_t = fw_imgdec.Format.jpeg;
pub const k_ra8_imgdec_format_png: fw_imgdec_format_t = fw_imgdec.Format.png;
pub const k_ra8_imgdec_format_webp: fw_imgdec_format_t = fw_imgdec.Format.webp;
pub const k_ra8_imgdec_format_gif: fw_imgdec_format_t = fw_imgdec.Format.gif;
pub const k_ra8_imgdec_format_bmp: fw_imgdec_format_t = fw_imgdec.Format.bmp;
pub const k_ra8_imgdec_format_tga: fw_imgdec_format_t = fw_imgdec.Format.tga;

pub const fw_imgdec_pixel_t = u32;
pub const k_ra8_imgdec_pixel_none: fw_imgdec_pixel_t = fw_imgdec.Pixel.none;
pub const k_ra8_imgdec_pixel_grey8: fw_imgdec_pixel_t = fw_imgdec.Pixel.grey8;
pub const k_ra8_imgdec_pixel_rgb888: fw_imgdec_pixel_t = fw_imgdec.Pixel.rgb888;
pub const k_ra8_imgdec_pixel_rgba8888: fw_imgdec_pixel_t = fw_imgdec.Pixel.rgba8888;

pub const fw_imgdec_limits_t = u32;
pub const k_ra8_imgdec_dim_max: fw_imgdec_limits_t = fw_imgdec.Limits.dim_max;
pub const k_ra8_imgdec_format_mask: fw_imgdec_limits_t = fw_imgdec.Format.mask;
pub const k_ra8_imgdec_pixel_mask: fw_imgdec_limits_t = fw_imgdec.Pixel.mask;
pub const k_ra8_imgdec_sniff_bytes: fw_imgdec_limits_t = fw_imgdec.Limits.sniff_bytes;
pub const k_ra8_imgdec_dims_bytes: fw_imgdec_limits_t = fw_imgdec.Limits.dims_bytes;

pub const fw_imgdec_scratch_limits_t = u32;
pub const k_ra8_imgdec_scratch_align: fw_imgdec_scratch_limits_t = 16;

pub const fw_imgdec_caps_t = fw_imgdec.Caps;
pub const fw_imgdec_image_t = fw_imgdec.Image;
pub const fw_imgdec_geom_t = fw_imgdec.Geom;
pub const fw_imgdec_scratch_t = fw_imgdec.Scratch;

pub const fw_imgdec_req_t = extern struct {
    bytes: [*c]const u8 = null,
    byte_count: u32 = 0,
    arena: [*c]fw_arena_t = null,
    dst: [*c]u8 = null,
    dst_bytes: u32 = 0,
    dst_stride: u32 = 0,
    format: fw_imgdec_format_t = 0,
    want: fw_imgdec_pixel_t = 0,
};

pub const fw_imgdec_caps_fn = ?*const fn (?*anyopaque, [*c]fw_imgdec_caps_t) callconv(.c) ra8_err_t;
pub const fw_imgdec_decode_fn = ?*const fn (?*anyopaque, [*c]const fw_imgdec_req_t, [*c]fw_imgdec_image_t) callconv(.c) ra8_err_t;

pub const fw_imgdec_iface_t = extern struct {
    get_caps: fw_imgdec_caps_fn = null,
    decode: fw_imgdec_decode_fn = null,
};

pub const fw_imgdec_t = extern struct {
    iface: [*c]const fw_imgdec_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const fw_imgdec_name_t = extern struct {
    format: fw_imgdec_format_t = 0,
    ext: [*c]const u8 = null,
    mime: [*c]const u8 = null,
};

pub extern fn fw_imgdec_pixel_bytes(pixel: fw_imgdec_pixel_t) callconv(.c) u32;
pub extern fn fw_imgdec_sniff(bytes: [*c]const u8, byte_count: u32, out: [*c]fw_imgdec_format_t) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_get_caps(dec: [*c]const fw_imgdec_t, out: [*c]fw_imgdec_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_supports(dec: [*c]const fw_imgdec_t, format: fw_imgdec_format_t, pixel: fw_imgdec_pixel_t, out_ok: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_decode(dec: [*c]const fw_imgdec_t, req: [*c]const fw_imgdec_req_t, out: [*c]fw_imgdec_image_t) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_dims(bytes: [*c]const u8, byte_count: u32, out: [*c]fw_imgdec_geom_t) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_probe(dec: [*c]const fw_imgdec_t, bytes: [*c]const u8, byte_count: u32, out: [*c]fw_imgdec_geom_t) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_name(format: fw_imgdec_format_t, out: [*c]fw_imgdec_name_t) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_identify(bytes: [*c]const u8, byte_count: u32, out: [*c]fw_imgdec_name_t) callconv(.c) ra8_err_t;

pub extern fn fw_imgdec_scratch_init(scratch: [*c]fw_imgdec_scratch_t, base: ?*anyopaque, cap: usize) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_scratch_reset(scratch: [*c]fw_imgdec_scratch_t) callconv(.c) void;
pub extern fn fw_imgdec_scratch_alloc(scratch: [*c]fw_imgdec_scratch_t, bytes: usize) callconv(.c) ?*anyopaque;
pub extern fn fw_imgdec_scratch_calloc(scratch: [*c]fw_imgdec_scratch_t, count: usize, size: usize) callconv(.c) ?*anyopaque;
pub extern fn fw_imgdec_scratch_realloc(scratch: [*c]fw_imgdec_scratch_t, ptr: ?*anyopaque, old_bytes: usize, new_bytes: usize) callconv(.c) ?*anyopaque;
pub extern fn fw_imgdec_scratch_free(scratch: [*c]fw_imgdec_scratch_t, ptr: ?*anyopaque) callconv(.c) void;
pub extern fn fw_imgdec_scratch_carve(scratch: [*c]fw_imgdec_scratch_t, arena: [*c]fw_arena_t, bytes: u32, alignment: u32) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_scratch_high_water(scratch: [*c]const fw_imgdec_scratch_t) callconv(.c) usize;

comptime {
    std.debug.assert(@sizeOf(ra8_flash_cfg_t) == 6 and @alignOf(ra8_flash_cfg_t) == 2);
    std.debug.assert(@sizeOf(ra8_flash_status_ext_t) == 12);
    std.debug.assert(@offsetOf(ra8_flash_status_ext_t, "mcmdr") == 4);
    std.debug.assert(@offsetOf(ra8_flash_status_ext_t, "mstatr") == 8);
    std.debug.assert(@sizeOf(ra8_flash_status_t) == 7);
    std.debug.assert(@offsetOf(ra8_flash_isr_event_t, "fault_addr") == 4);
    std.debug.assert(@offsetOf(ra8_flash_isr_event_t, "status_word") == 8);
    std.debug.assert(@sizeOf(fw_fs_caps_t) == 40);
    std.debug.assert(@sizeOf(fw_imgdec_req_t) == @sizeOf(fw_imgdec.Req));
    std.debug.assert(@offsetOf(fw_imgdec_req_t, "arena") == @offsetOf(fw_imgdec.Req, "arena"));
    std.debug.assert(@offsetOf(fw_imgdec_req_t, "dst") == @offsetOf(fw_imgdec.Req, "dst"));
    std.debug.assert(@sizeOf(fw_imgdec_iface_t) == @sizeOf(fw_imgdec.Iface));
    std.debug.assert(@sizeOf(fw_imgdec_t) == @sizeOf(fw_imgdec.Handle));
    std.debug.assert(@sizeOf(fw_imgdec_name_t) == @sizeOf(fw_imgdec.Name));
    std.debug.assert(@offsetOf(fw_imgdec_name_t, "ext") == @offsetOf(fw_imgdec.Name, "ext"));
    std.debug.assert(@offsetOf(fw_imgdec_name_t, "mime") == @offsetOf(fw_imgdec.Name, "mime"));
    if (@sizeOf(usize) == 8) {
        std.debug.assert(@sizeOf(ra8_host_cfg_t) == 24);
        std.debug.assert(@sizeOf(ra8_host_t) == 320);
        std.debug.assert(@offsetOf(ra8_host_t, "arena") == 24);
        std.debug.assert(@offsetOf(ra8_host_t, "fs_storage") == 48);
        std.debug.assert(@offsetOf(ra8_host_t, "fs_state") == 256);
        std.debug.assert(@offsetOf(ra8_host_t, "out_storage") == 272);
        std.debug.assert(@offsetOf(ra8_host_t, "err_storage") == 288);
        std.debug.assert(@offsetOf(ra8_host_t, "out_state") == 304);
        std.debug.assert(@offsetOf(ra8_host_t, "err_state") == 308);
        std.debug.assert(@offsetOf(ra8_host_t, "fs_bound") == 312);
        std.debug.assert(@offsetOf(ra8_host_t, "opened") == 313);
    }
}
