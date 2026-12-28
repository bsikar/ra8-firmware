//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for Flash (`ra8_flash*.h`,
//! `flash_test_util.h`), Host (`ra8_host.h`), Arena (`fw_arena.h`), and
//! Imgdec (`fw_imgdec*.h`) tests in `tests/misc/tests/`.

const std = @import("std");
const common = @import("host_common_api");
const fw_mem = @import("fw_mem");
const fw_imgdec = @import("fw_imgdec");
const ra8_io = @import("ra8_io");

// ---- fw_core.err (via host_common_api) ------------------------------------
pub const Ra8Err = common.Ra8Err;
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

// ---- Host fake MMAP / MMIO / Logging (via host_common_api) ----------------
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const Ra8LogByteSinkFn = common.Ra8LogByteSinkFn;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// ---- Flash (`ra8_flash_types.h`, `ra8_flash_core.h`, `ra8_flash_fsp.h`) ----
pub const Ra8FlashWorld = u8;
pub const k_ra8_flash_world_ns: Ra8FlashWorld = 0;
pub const k_ra8_flash_world_s: Ra8FlashWorld = 1;

pub const Ra8FlashIrqSrc = u8;
pub const k_ra8_flash_irq_code_ecc_ted: Ra8FlashIrqSrc = 0;
pub const k_ra8_flash_irq_code_ecc_dec: Ra8FlashIrqSrc = 1;
pub const k_ra8_flash_irq_extra_ecc_ted: Ra8FlashIrqSrc = 2;
pub const k_ra8_flash_irq_extra_ecc_dec: Ra8FlashIrqSrc = 3;
pub const k_ra8_flash_irq_program_err: Ra8FlashIrqSrc = 4;
pub const k_ra8_flash_irq_extra_err: Ra8FlashIrqSrc = 5;
pub const k_ra8_flash_irq_extra_cmdlk: Ra8FlashIrqSrc = 6;
pub const k_ra8_flash_irq_extra_ready: Ra8FlashIrqSrc = 7;
pub const k_ra8_flash_irq_count: Ra8FlashIrqSrc = 8;

pub const Ra8FlashStartup = u8;
pub const k_ra8_flash_startup_default: Ra8FlashStartup = 0;
pub const k_ra8_flash_startup_alternate: Ra8FlashStartup = 1;
pub const k_ra8_flash_startup_btflg: Ra8FlashStartup = 2;

pub const Ra8FlashArcId = u8;
pub const k_ra8_flash_arc_sec: Ra8FlashArcId = 0;
pub const k_ra8_flash_arc_oembl: Ra8FlashArcId = 1;
pub const k_ra8_flash_arc_nsec_0: Ra8FlashArcId = 2;
pub const k_ra8_flash_arc_nsec_1: Ra8FlashArcId = 3;
pub const k_ra8_flash_arc_nsec_2: Ra8FlashArcId = 4;
pub const k_ra8_flash_arc_nsec_3: Ra8FlashArcId = 5;
pub const k_ra8_flash_arc_count: Ra8FlashArcId = 6;

pub const Ra8FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 0,
    mrefreq_mhz: u8 = 0,
    prefetch_en: bool = false,
    ecc_encoder_enable: bool = false,
    ecc_decoder_enable: bool = false,
};

pub const Ra8FlashStatusExt = extern struct {
    mrcps: u8 = 0,
    mastat: u8 = 0,
    mrezs: u8 = 0,
    mcmdr: u16 = 0,
    mstatr: u32 = 0,
};

pub const Ra8FlashStatus = extern struct {
    programming_busy: bool = false,
    erase_busy: bool = false,
    illegal_command: bool = false,
    voltage_error: bool = false,
    sector_protected: bool = false,
    program_error: bool = false,
    ecc_error: bool = false,
};

pub const Ra8FlashIsrEvent = extern struct {
    src: Ra8FlashIrqSrc = 0,
    fault_addr: u32 = 0,
    status_word: u32 = 0,
    user_ctx: ?*anyopaque = null,
};

pub const Ra8FlashCallback = ?*const fn (?*const Ra8FlashIsrEvent) callconv(.c) void;

pub extern fn ra8_flash_init(cfg: ?*const Ra8FlashCfg) callconv(.c) Ra8Err;
pub extern fn ra8_flash_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_flash_get_status(out_status: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_flash_get_extended_status(out: ?*Ra8FlashStatusExt) callconv(.c) Ra8Err;
pub extern fn ra8_flash_clear_status(mask: u8) callconv(.c) Ra8Err;
pub extern fn ra8_flash_write_block(mram_addr: u32, src: ?[*]const u8, len: u32, world: Ra8FlashWorld) callconv(.c) Ra8Err;
pub extern fn ra8_flash_erase_block(mram_addr: u32, world: Ra8FlashWorld) callconv(.c) Ra8Err;
pub extern fn ra8_flash_set_rww_disable(disable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_flash_block_protect_set(world: Ra8FlashWorld, lock: bool, permanent: bool) callconv(.c) Ra8Err;
pub extern fn ra8_flash_set_startup_area(target: Ra8FlashStartup, temporary: bool) callconv(.c) Ra8Err;
pub extern fn ra8_flash_get_startup_area(out_btflg: ?*u8, out_fspr: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_flash_arc_increment(counter: Ra8FlashArcId) callconv(.c) Ra8Err;
pub extern fn ra8_flash_arc_read(counter: Ra8FlashArcId, out_count: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_flash_config_set_write(target_addr: u32, words: ?[*]const u16) callconv(.c) Ra8Err;
pub extern fn ra8_flash_zeroize_huk() callconv(.c) Ra8Err;
pub extern fn ra8_flash_force_stop() callconv(.c) Ra8Err;
pub extern fn ra8_flash_reset() callconv(.c) Ra8Err;
pub extern fn ra8_flash_set_security_attribution(new_msar: u16) callconv(.c) Ra8Err;
pub extern fn ra8_flash_set_irq_enable(src: Ra8FlashIrqSrc, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_flash_callback_set(cb: Ra8FlashCallback, user_ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_flash_dispatch_isr() callconv(.c) u32;
pub extern fn ra8_flash_set_ecc_encoder_enable(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_flash_set_ecc_decoder_enable(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_flash_get_ecc_error_addr(
    out_code_ted: ?*u32,
    out_code_dec: ?*u32,
    out_extra_ted: ?*u32,
    out_extra_dec: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_flash_get_program_error_addr(out_addr: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_flash_update_clock_freq(mrcfreq_mhz: u16, mrefreq_mhz: u8) callconv(.c) Ra8Err;
pub extern fn ra8_flash_msuinitr_kick() callconv(.c) Ra8Err;
pub extern fn ra8_flash_set_update_transfer(list_select: u8) callconv(.c) Ra8Err;
pub extern fn ra8_flash_get_update_status(out_busy: ?*u8, out_done: ?*u8, out_err: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_flash_extra_mram_write(mram_addr: u32, src: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_flash_extra_mram_erase(mram_addr: u32) callconv(.c) Ra8Err;
pub extern fn ra8_flash_enter_pe_mode() callconv(.c) Ra8Err;
pub extern fn ra8_flash_exit_pe_mode() callconv(.c) Ra8Err;

pub extern fn ra8_flash_open(cfg: ?*const Ra8FlashCfg) callconv(.c) Ra8Err;
pub extern fn ra8_flash_close() callconv(.c) Ra8Err;
pub extern fn ra8_flash_erase(address: usize, num_blocks: u32) callconv(.c) Ra8Err;
pub extern fn ra8_flash_write(address: usize, src: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_flash_blank_check(address: usize, len: u32, out_blank: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_flash_status(out: ?*Ra8FlashStatus) callconv(.c) Ra8Err;
pub extern fn ra8_flash_suspend() callconv(.c) Ra8Err;
pub extern fn ra8_flash_resume() callconv(.c) Ra8Err;
pub extern fn ra8_flash_lock_set(addr: usize, lock_bits: u16) callconv(.c) Ra8Err;
pub extern fn ra8_flash_set_window(low: usize, high: usize) callconv(.c) Ra8Err;

// ---- Flash test fixture (`flash_test_util.h`) ------------------------------
pub const Ra8FlashTestConst = u32;
pub const k_test_mrcfreq_mhz: Ra8FlashTestConst = 200;
pub const k_test_mrefreq_mhz: Ra8FlashTestConst = 100;
pub const k_test_bad_freq: Ra8FlashTestConst = 0xFFFF;
pub const k_test_bad_efreq: Ra8FlashTestConst = 0x0200;

pub const Ra8FlashTestAddr = u32;
pub const k_test_addr_below_mram: Ra8FlashTestAddr = 0x01FFFFF0;
pub const k_test_addr_in_mram: Ra8FlashTestAddr = 0x02000020;
pub const k_test_addr_misaligned: Ra8FlashTestAddr = 0x02000005;
pub const k_test_addr_above_mram: Ra8FlashTestAddr = 0x02100000;
pub const k_test_addr_extra_in: Ra8FlashTestAddr = 0x02C9F040;
pub const k_test_addr_extra_bad: Ra8FlashTestAddr = 0x03100000;

pub fn make_cfg() Ra8FlashCfg {
    return .{
        .mrcfreq_mhz = @intCast(k_test_mrcfreq_mhz),
        .mrefreq_mhz = @intCast(k_test_mrefreq_mhz),
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}

// ---- Arena (`fw_arena.h`) --------------------------------------------------
pub const FwArena = fw_mem.arena.Arena;

pub extern fn fw_arena_init(arena: ?*FwArena, base: ?*anyopaque, size: u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_carve(arena: ?*FwArena, bytes: u32, alignment: u32, out_ptr: ?*?*anyopaque) callconv(.c) Ra8Err;
pub extern fn fw_arena_remaining(arena: ?*const FwArena, out_remaining: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_high_water(arena: ?*const FwArena, out_high_water: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_reset(arena: ?*FwArena) callconv(.c) Ra8Err;

// ---- Host composition root (`ra8_host.h`, `fw_if_fs_types.h`) --------------
pub const FwFsCaps = extern struct {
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

pub const FwFsNamespace = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    caps: FwFsCaps = .{},
};

pub const FwFsStreamPort = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    caps: FwFsCaps = .{},
};

pub const FwFsTransactionPort = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
    caps: FwFsCaps = .{},
};

pub const FwFs = extern struct {
    names: FwFsNamespace = .{},
    streams: FwFsStreamPort = .{},
    transactions: FwFsTransactionPort = .{},
    caps: FwFsCaps = .{},
};

pub const FwFsPosixState = extern struct {
    root_fd: c_int = -1,
    transaction_id: u32 = 0,
    removable_media: bool = false,
    atomic_noreplace: bool = false,
    initialized: bool = false,
};

pub const Ra8IoStream = ra8_io.Stream;

pub const Ra8IoStreamPosixState = extern struct {
    fd: c_int = -1,
};

pub const Ra8HostCfg = extern struct {
    root_path: ?[*:0]const u8 = null,
    arena_base: ?*anyopaque = null,
    arena_bytes: u32 = 0,
    bind_filesystem: bool = false,
    bind_streams: bool = false,
    removable_media: bool = false,
};

pub const Ra8Host = extern struct {
    fs: ?*FwFs = null,
    output: ?*Ra8IoStream = null,
    diagnostic: ?*Ra8IoStream = null,
    arena: FwArena = .{},
    fs_storage: FwFs = .{},
    fs_state: FwFsPosixState = .{},
    out_storage: Ra8IoStream = .{ .iface = null, .ctx = null },
    err_storage: Ra8IoStream = .{ .iface = null, .ctx = null },
    out_state: Ra8IoStreamPosixState = .{},
    err_state: Ra8IoStreamPosixState = .{},
    fs_bound: bool = false,
    opened: bool = false,
};

pub extern fn ra8_host_open(host: ?*Ra8Host, cfg: ?*const Ra8HostCfg) callconv(.c) Ra8Err;
pub extern fn ra8_host_close(host: ?*Ra8Host) callconv(.c) Ra8Err;

// ---- Imgdec (`fw_imgdec.h`, `fw_imgdec_backend.h`, `fw_imgdec_name.h`, `fw_imgdec_scratch.h`)
pub const FwImgdecFormat = u32;
pub const k_ra8_imgdec_format_none: FwImgdecFormat = fw_imgdec.Format.none;
pub const k_ra8_imgdec_format_jpeg: FwImgdecFormat = fw_imgdec.Format.jpeg;
pub const k_ra8_imgdec_format_png: FwImgdecFormat = fw_imgdec.Format.png;
pub const k_ra8_imgdec_format_webp: FwImgdecFormat = fw_imgdec.Format.webp;
pub const k_ra8_imgdec_format_gif: FwImgdecFormat = fw_imgdec.Format.gif;
pub const k_ra8_imgdec_format_bmp: FwImgdecFormat = fw_imgdec.Format.bmp;
pub const k_ra8_imgdec_format_tga: FwImgdecFormat = fw_imgdec.Format.tga;

pub const FwImgdecPixel = u32;
pub const k_ra8_imgdec_pixel_none: FwImgdecPixel = fw_imgdec.Pixel.none;
pub const k_ra8_imgdec_pixel_grey8: FwImgdecPixel = fw_imgdec.Pixel.grey8;
pub const k_ra8_imgdec_pixel_rgb888: FwImgdecPixel = fw_imgdec.Pixel.rgb888;
pub const k_ra8_imgdec_pixel_rgba8888: FwImgdecPixel = fw_imgdec.Pixel.rgba8888;

pub const FwImgdecLimits = u32;
pub const k_ra8_imgdec_dim_max: FwImgdecLimits = fw_imgdec.Limits.dim_max;
pub const k_ra8_imgdec_format_mask: FwImgdecLimits = fw_imgdec.Format.mask;
pub const k_ra8_imgdec_pixel_mask: FwImgdecLimits = fw_imgdec.Pixel.mask;
pub const k_ra8_imgdec_sniff_bytes: FwImgdecLimits = fw_imgdec.Limits.sniff_bytes;
pub const k_ra8_imgdec_dims_bytes: FwImgdecLimits = fw_imgdec.Limits.dims_bytes;

pub const FwImgdecScratchLimits = u32;
pub const k_ra8_imgdec_scratch_align: FwImgdecScratchLimits = 16;

pub const FwImgdecCaps = fw_imgdec.Caps;
pub const FwImgdecImage = fw_imgdec.Image;
pub const FwImgdecGeom = fw_imgdec.Geom;
pub const FwImgdecScratch = fw_imgdec.Scratch;

pub const FwImgdecReq = extern struct {
    bytes: ?[*]const u8 = null,
    byte_count: u32 = 0,
    arena: ?*FwArena = null,
    dst: ?[*]u8 = null,
    dst_bytes: u32 = 0,
    dst_stride: u32 = 0,
    format: FwImgdecFormat = 0,
    want: FwImgdecPixel = 0,
};

pub const fw_imgdec_caps_fn = ?*const fn (?*anyopaque, ?*FwImgdecCaps) callconv(.c) Ra8Err;
pub const fw_imgdec_decode_fn = ?*const fn (?*anyopaque, ?*const FwImgdecReq, ?*FwImgdecImage) callconv(.c) Ra8Err;

pub const FwImgdecIface = extern struct {
    get_caps: fw_imgdec_caps_fn = null,
    decode: fw_imgdec_decode_fn = null,
};

pub const FwImgdec = extern struct {
    iface: ?*const FwImgdecIface = null,
    ctx: ?*anyopaque = null,
};

pub const FwImgdecName = extern struct {
    format: FwImgdecFormat = 0,
    ext: ?[*:0]const u8 = null,
    mime: ?[*:0]const u8 = null,
};

pub fn fw_imgdec_pixel_bytes(pixel: FwImgdecPixel) u32 {
    return fw_imgdec.pixelBytes(pixel);
}

pub fn fw_imgdec_sniff(bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecFormat) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    slot.* = k_ra8_imgdec_format_none;
    const raw = bytes orelse return k_ra8_err_null_ptr;
    slot.* = fw_imgdec.sniffBytes(raw[0..byte_count]) catch |fault| {
        slot.* = k_ra8_imgdec_format_none;
        return fw_imgdec.vocab.faultCode(fault);
    };
    return k_ra8_ok;
}

pub fn fw_imgdec_get_caps(dec: ?*const FwImgdec, out: ?*FwImgdecCaps) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    const handle = dec orelse return k_ra8_err_null_ptr;
    return fw_imgdec.fabric.fetchCaps(@ptrCast(handle), @ptrCast(slot));
}

pub fn fw_imgdec_supports(dec: ?*const FwImgdec, format: FwImgdecFormat, pixel: FwImgdecPixel, out_ok: ?*bool) Ra8Err {
    const slot = out_ok orelse return k_ra8_err_null_ptr;
    const handle = dec orelse {
        slot.* = false;
        return k_ra8_err_null_ptr;
    };
    return fw_imgdec.fabric.supports(@ptrCast(handle), format, pixel, slot);
}

pub fn fw_imgdec_decode(dec: ?*const FwImgdec, req: ?*const FwImgdecReq, out: ?*FwImgdecImage) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    const handle = dec orelse return k_ra8_err_null_ptr;
    const request = req orelse {
        slot.* = .{};
        return k_ra8_err_null_ptr;
    };
    return fw_imgdec.fabric.decode(@ptrCast(handle), @ptrCast(request), @ptrCast(slot), fw_imgdec.arena_ops);
}

pub fn fw_imgdec_dims(bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecGeom) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    slot.* = .{};
    const raw = bytes orelse return k_ra8_err_null_ptr;
    const geom = fw_imgdec.probeDims(raw[0..byte_count]) catch |fault| {
        slot.* = .{};
        return fw_imgdec.vocab.faultCode(fault);
    };
    slot.* = geom;
    return k_ra8_ok;
}

pub fn fw_imgdec_probe(dec: ?*const FwImgdec, bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecGeom) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    const handle = dec orelse return k_ra8_err_null_ptr;
    const raw = bytes orelse return k_ra8_err_null_ptr;
    slot.* = .{};
    return fw_imgdec.fabric.probe(@ptrCast(handle), raw[0..byte_count], @ptrCast(slot));
}

pub fn fw_imgdec_name(format: FwImgdecFormat, out: ?*FwImgdecName) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    slot.* = .{};
    const row = fw_imgdec.name.name(format) catch |fault| return fw_imgdec.vocab.faultCode(fault);
    const abi_name = fw_imgdec.name.toAbi(row);
    slot.* = .{ .format = abi_name.format, .ext = abi_name.ext, .mime = abi_name.mime };
    return k_ra8_ok;
}

pub fn fw_imgdec_identify(bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecName) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    slot.* = .{};
    const raw = bytes orelse return k_ra8_err_null_ptr;
    const row = fw_imgdec.name.identify(raw[0..byte_count]) catch |fault| return fw_imgdec.vocab.faultCode(fault);
    const abi_name = fw_imgdec.name.toAbi(row);
    slot.* = .{ .format = abi_name.format, .ext = abi_name.ext, .mime = abi_name.mime };
    return k_ra8_ok;
}

pub fn fw_imgdec_scratch_init(scratch: ?*FwImgdecScratch, base: ?*anyopaque, cap: usize) Ra8Err {
    const slot = scratch orelse return k_ra8_err_invalid_arg;
    if (base == null) {
        slot.* = .{};
        return k_ra8_err_invalid_arg;
    }
    const raw: [*]u8 = @ptrCast(base.?);
    return fw_imgdec.scratch.init(slot, raw[0..cap]);
}

pub fn fw_imgdec_scratch_reset(scratch: ?*FwImgdecScratch) void {
    const slot = scratch orelse return;
    fw_imgdec.scratch.reset(slot);
}

pub fn fw_imgdec_scratch_alloc(scratch: ?*FwImgdecScratch, bytes: usize) ?*anyopaque {
    const slot = scratch orelse return null;
    return @ptrCast(fw_imgdec.scratch.alloc(slot, bytes));
}

pub fn fw_imgdec_scratch_calloc(scratch: ?*FwImgdecScratch, count: usize, size: usize) ?*anyopaque {
    const slot = scratch orelse return null;
    return @ptrCast(fw_imgdec.scratch.calloc(slot, count, size));
}

pub fn fw_imgdec_scratch_realloc(scratch: ?*FwImgdecScratch, ptr: ?*anyopaque, old_bytes: usize, new_bytes: usize) ?*anyopaque {
    const slot = scratch orelse return null;
    const old_ptr: ?[*]u8 = if (ptr) |raw| @ptrCast(raw) else null;
    return @ptrCast(fw_imgdec.scratch.realloc(slot, old_ptr, old_bytes, new_bytes));
}

pub fn fw_imgdec_scratch_free(scratch: ?*FwImgdecScratch, ptr: ?*anyopaque) void {
    const slot = scratch orelse return;
    const block: ?[*]u8 = if (ptr) |raw| @ptrCast(raw) else null;
    fw_imgdec.scratch.free(slot, block);
}

pub fn fw_imgdec_scratch_carve(scratch: ?*FwImgdecScratch, arena: ?*FwArena, bytes: u32, alignment: u32) Ra8Err {
    const slot = scratch orelse return k_ra8_err_invalid_arg;
    slot.* = .{};
    const arena_handle = arena orelse return k_ra8_err_invalid_arg;
    return fw_imgdec.scratchCarve(slot, arena_handle, bytes, alignment);
}

pub fn fw_imgdec_scratch_high_water(scratch: ?*const FwImgdecScratch) usize {
    const slot = scratch orelse return 0;
    return fw_imgdec.scratch.highWater(slot);
}

comptime {
    std.debug.assert(@sizeOf(Ra8FlashCfg) == 6 and @alignOf(Ra8FlashCfg) == 2);
    std.debug.assert(@sizeOf(Ra8FlashStatusExt) == 12);
    std.debug.assert(@offsetOf(Ra8FlashStatusExt, "mcmdr") == 4);
    std.debug.assert(@offsetOf(Ra8FlashStatusExt, "mstatr") == 8);
    std.debug.assert(@sizeOf(Ra8FlashStatus) == 7);
    std.debug.assert(@offsetOf(Ra8FlashIsrEvent, "fault_addr") == 4);
    std.debug.assert(@offsetOf(Ra8FlashIsrEvent, "status_word") == 8);
    std.debug.assert(@sizeOf(FwFsCaps) == 40);
    std.debug.assert(@sizeOf(FwImgdecReq) == @sizeOf(fw_imgdec.Req));
    std.debug.assert(@offsetOf(FwImgdecReq, "arena") == @offsetOf(fw_imgdec.Req, "arena"));
    std.debug.assert(@offsetOf(FwImgdecReq, "dst") == @offsetOf(fw_imgdec.Req, "dst"));
    std.debug.assert(@sizeOf(FwImgdecIface) == @sizeOf(fw_imgdec.Iface));
    std.debug.assert(@sizeOf(FwImgdec) == @sizeOf(fw_imgdec.Handle));
    std.debug.assert(@sizeOf(FwImgdecName) == @sizeOf(fw_imgdec.Name));
    std.debug.assert(@offsetOf(FwImgdecName, "ext") == @offsetOf(fw_imgdec.Name, "ext"));
    std.debug.assert(@offsetOf(FwImgdecName, "mime") == @offsetOf(fw_imgdec.Name, "mime"));
    if (@sizeOf(usize) == 8) {
        std.debug.assert(@sizeOf(Ra8HostCfg) == 24);
        std.debug.assert(@sizeOf(Ra8Host) == 320);
        std.debug.assert(@offsetOf(Ra8Host, "arena") == 24);
        std.debug.assert(@offsetOf(Ra8Host, "fs_storage") == 48);
        std.debug.assert(@offsetOf(Ra8Host, "fs_state") == 256);
        std.debug.assert(@offsetOf(Ra8Host, "out_storage") == 272);
        std.debug.assert(@offsetOf(Ra8Host, "err_storage") == 288);
        std.debug.assert(@offsetOf(Ra8Host, "out_state") == 304);
        std.debug.assert(@offsetOf(Ra8Host, "err_state") == 308);
        std.debug.assert(@offsetOf(Ra8Host, "fs_bound") == 312);
        std.debug.assert(@offsetOf(Ra8Host, "opened") == 313);
    }
}
