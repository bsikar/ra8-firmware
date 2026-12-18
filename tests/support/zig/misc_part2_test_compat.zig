//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for core, error/exception, fake-time,
//! fake-world, e-paper SPI bus, embedded fonts (EPUB/miniz), and face-select
//! (reflow/reflow_cache) tests in `misc_part2`.

const builtin = @import("builtin");
const common = @import("ui_common_compat");
const fw_epub = @import("fw_epub");
const fw_reflow = @import("fw_reflow");

// ---- Re-exports from ui_common_compat --------------------------------------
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
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_estop = common.k_ra8_err_estop;
pub const k_ra8_err_not_empty = common.k_ra8_err_not_empty;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;

pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_gpio_conflict = common.k_ra8_err_gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_hw_unmapped = common.k_ra8_err_hw_unmapped;

pub const k_ra8_err_comm_error = common.k_ra8_err_comm_error;
pub const k_ra8_err_spi_error = common.k_ra8_err_spi_error;
pub const k_ra8_err_uart_error = common.k_ra8_err_uart_error;
pub const k_ra8_err_i2c_error = common.k_ra8_err_i2c_error;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_protocol_error = common.k_ra8_err_protocol_error;
pub const k_ra8_err_nack = common.k_ra8_err_nack;
pub const k_ra8_err_conflict = common.k_ra8_err_conflict;
pub const k_ra8_err_retry_limit = common.k_ra8_err_retry_limit;

pub const k_ra8_err_validation_failed = common.k_ra8_err_validation_failed;
pub const k_ra8_err_checksum_mismatch = common.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_range_check_failed = common.k_ra8_err_range_check_failed;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

// ---- ra8_err.h helpers -----------------------------------------------------
pub inline fn ra8_err_is_error(err: ra8_err_t) bool {
    return err != k_ra8_ok;
}

pub extern fn ra8_err_to_str(err: ra8_err_t) callconv(.c) [*:0]const u8;

// ---- ra8_error_handler.h ---------------------------------------------------
pub extern fn ra8_fatal_error(tag: ?[*:0]const u8, message: ?[*:0]const u8, err: u32) callconv(.c) noreturn;

// ---- ra8_exception.h -------------------------------------------------------
pub const ra8_exception_frame_t = extern struct {
    r0: u32 = 0,
    r1: u32 = 0,
    r2: u32 = 0,
    r3: u32 = 0,
    r12: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = 0,
};

pub const ra8_exception_diagnostics_t = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    bfar: u32 = 0,
    mmfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

pub const k_ra8_exc_magic_valid: u32 = 0xFA17_DEAD;

pub const ra8_exception_last_t = extern struct {
    magic: u32 = 0,
    exc_number: u32 = 0,
    frame: ra8_exception_frame_t = .{},
    diag: ra8_exception_diagnostics_t = .{},
    frame_ptr: usize = 0,
    nmisr: u32 = 0,
};

pub extern var g_ra8_exception_last: ra8_exception_last_t;

pub extern fn ra8_exception_capture_diagnostics(out: ?*ra8_exception_diagnostics_t) callconv(.c) void;
pub extern fn ra8_exception_report(frame: ?*const ra8_exception_frame_t, exc_number: u32) callconv(.c) noreturn;
pub extern fn ra8_exception_report_nmi(frame: ?*const ra8_exception_frame_t, nmisr: u32) callconv(.c) noreturn;

// ---- ra8_time.h / ra8_fake_time.h ------------------------------------------
pub extern fn ra8_time_ms() callconv(.c) u32;
pub extern fn ra8_fake_time_reset() callconv(.c) void;
pub extern fn ra8_fake_time_advance_ms(n: u32) callconv(.c) void;

// ---- ra8_fake_world.h ------------------------------------------------------
pub const k_ra8_fake_world_max_regions: u8 = 16;

pub extern fn ra8_fake_world_reset() callconv(.c) void;
pub extern fn ra8_fake_world_mark_ns(ptr: ?*const anyopaque, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_world_mark_s(ptr: ?*const anyopaque, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_world_check_ns_range(ptr: ?*const anyopaque, len: u32) callconv(.c) bool;

// ---- ra8_spi.h / ra8_spi_bus_ops.h / ra8_io_spi_bus.h ----------------------
pub const ra8_spi_mode_t = u8;
pub const k_ra8_spi_mode_0: ra8_spi_mode_t = 0;
pub const k_ra8_spi_mode_1: ra8_spi_mode_t = 1;
pub const k_ra8_spi_mode_2: ra8_spi_mode_t = 2;
pub const k_ra8_spi_mode_3: ra8_spi_mode_t = 3;

pub const ra8_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const ra8_spi_bus_ops_t = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, [*c]u8) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_io_spi_bus_t = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_spi_init(channel: u8, cfg: ?*const ra8_spi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_as_ops(bus: ?*const ra8_io_spi_bus_t, out: ?*ra8_spi_bus_ops_t) callconv(.c) ra8_err_t;

// ---- Ahem TTF fixture (tests/fixtures/ahem_fixture.zig) --------------------
extern const k_fixture_ahem: [1]u8;
pub extern const k_fixture_ahem_len: u32;

pub fn fixtureAhemPtr() [*]const u8 {
    return @ptrCast(&k_fixture_ahem);
}

pub fn fixtureAhemSlice() []const u8 {
    return fixtureAhemPtr()[0..k_fixture_ahem_len];
}

// ---- epub.h (backed by fw_epub module) -------------------------------------
pub const epub_mem_media_t = fw_epub.EpubMemMedia;
pub const epub_book_t = fw_epub.EpubBook;
pub const epub_open = fw_epub.epub_open;
pub const epub_close = fw_epub.epub_close;
pub const epub_get_embedded_font_count = fw_epub.epub_get_embedded_font_count;
pub const epub_get_embedded_font = fw_epub.epub_get_embedded_font;

// ---- reflow.h / reflow_cache.h (types/constants from fw_reflow) ------------
pub const reflow_t = fw_reflow.reflow_t;
pub const k_reflow_min_font_bytes = fw_reflow.k_reflow_min_font_bytes;
pub const k_reflow_face_shift = fw_reflow.k_reflow_face_shift;
pub const k_reflow_face_mask = fw_reflow.k_reflow_face_mask;
pub const k_reflow_max_faces = fw_reflow.k_reflow_max_faces;

pub extern fn reflow_init(
    viewport_w: u16,
    viewport_h: u16,
    font_data: ?[*]const u8,
    font_len: usize,
    font_px: u16,
    body_color: u32,
    link_color: u32,
    out_engine: ?*reflow_t,
) callconv(.c) ra8_err_t;

pub extern fn reflow_close(engine: ?*reflow_t) callconv(.c) ra8_err_t;
pub extern fn reflow_bind_font(engine: ?*reflow_t, font_data: ?[*]const u8, font_len: usize) callconv(.c) ra8_err_t;
pub extern fn reflow_layout_chapter(
    engine: ?*reflow_t,
    xhtml_buf: ?[*]const u8,
    xhtml_len: usize,
    out_total_pages: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn reflow_register_face(
    engine: ?*reflow_t,
    css_face_idx: u8,
    blob: ?[*]const u8,
    len: usize,
) callconv(.c) ra8_err_t;
pub extern fn reflow_cache_serialize(
    engine: ?*const reflow_t,
    content: ?[*]const u8,
    content_len: usize,
    out_buf: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn reflow_cache_load(
    engine: ?*reflow_t,
    content: ?[*]const u8,
    content_len: usize,
    buf: ?[*]const u8,
    len: usize,
) callconv(.c) ra8_err_t;

// ---- miniz.h (exact ABI matching fw_deflate/src/miniz_compat_archive.zig) --
pub const mz_uint = c_uint;
pub const mz_bool = c_int;
pub const MZ_FALSE: mz_bool = 0;
pub const MZ_TRUE: mz_bool = 1;
pub const MZ_NO_COMPRESSION: mz_uint = 0;
pub const MZ_DEFAULT_COMPRESSION: c_int = -1;

const mz_enum_t = if (builtin.target.cpu.arch.isArm() and builtin.os.tag == .freestanding) u8 else c_int;

pub const mz_alloc_func = *const fn (?*anyopaque, usize, usize) callconv(.c) ?*anyopaque;
pub const mz_free_func = *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void;
pub const mz_realloc_func = *const fn (?*anyopaque, ?*anyopaque, usize, usize) callconv(.c) ?*anyopaque;
pub const mz_file_read_func = *const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;
pub const mz_file_write_func = *const fn (?*anyopaque, u64, ?*const anyopaque, usize) callconv(.c) usize;
pub const mz_file_needs_keepalive = *const fn (?*anyopaque) callconv(.c) c_int;

pub const mz_zip_archive = extern struct {
    m_archive_size: u64 = 0,
    m_central_directory_file_ofs: u64 = 0,
    m_total_files: u32 = 0,
    m_zip_mode: mz_enum_t = 0,
    m_zip_type: mz_enum_t = 0,
    m_last_error: mz_enum_t = 0,
    m_file_offset_alignment: u64 = 0,
    m_pAlloc: ?mz_alloc_func = null,
    m_pFree: ?mz_free_func = null,
    m_pRealloc: ?mz_realloc_func = null,
    m_pAlloc_opaque: ?*anyopaque = null,
    m_pRead: ?mz_file_read_func = null,
    m_pWrite: ?mz_file_write_func = null,
    m_pNeeds_keepalive: ?mz_file_needs_keepalive = null,
    m_pIO_opaque: ?*anyopaque = null,
    m_pState: ?*anyopaque = null,
};

pub extern fn mz_zip_writer_init_heap(
    pZip: ?*mz_zip_archive,
    size_to_reserve_at_beginning: usize,
    initial_allocation_size: usize,
) callconv(.c) mz_bool;

pub extern fn mz_zip_writer_add_mem(
    pZip: ?*mz_zip_archive,
    pArchive_name: ?[*:0]const u8,
    pBuf: ?*const anyopaque,
    buf_size: usize,
    level_and_flags: mz_uint,
) callconv(.c) mz_bool;

pub extern fn mz_zip_writer_finalize_heap_archive(
    pZip: ?*mz_zip_archive,
    ppBuf: ?*?*anyopaque,
    pSize: ?*usize,
) callconv(.c) mz_bool;

pub extern fn mz_zip_writer_end(pZip: ?*mz_zip_archive) callconv(.c) mz_bool;
