// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `examples/ek_ra8d2/hw_validated/hil/dtc_coherency_hil/src/main.c`.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_hw_timeout: ra8_err_t = 0x0203;
const k_ra8_err_hw_error: ra8_err_t = 0x0204;

const k_dtc_coh_baud: u32 = 115200;
const k_dtc_coh_buf_words: usize = 256;
const k_dtc_coh_poll_limit: u32 = 100000;
const k_dtc_coh_sentinel: u32 = 0xA5A5A5A5;
const k_dtc_coh_byte_sh: u5 = 8;
const k_dtc_coh_align: usize = 32;
const k_dtc_coh_isr_prio: u8 = 12;

const k_dtc_coh_event_swevt0: u16 = 0x0CC;
const k_dtc_coh_swevt_index: u8 = 0;

const k_dtc_coh_md_block: u32 = 0x2;
const k_dtc_coh_sz_word: u32 = 0x2;
const k_dtc_coh_sm_inc: u32 = 0x2;
const k_dtc_coh_dm_inc: u32 = 0x2;
const k_dtc_coh_cra_block_256: u16 = 0x0000;
const k_dtc_coh_crb_one_block: u16 = 0x0001;
const k_dtc_coh_vt_entries: usize = 96;
const k_dtc_coh_vt_align: usize = 1024;

const k_ra8_icu_base_addr: usize = 0x40006000;
const k_ra8_icu_off_ielsr0: usize = 0x6300;
const k_ra8_icu_num_ielsr: u16 = 96;
const k_ra8_ielsr_dtce_mask: u32 = 0x01000000;

const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const r_dtc_xfer_info_t = extern struct {
    MR: u32 = 0,
    SAR: u32 = 0,
    DAR: u32 = 0,
    CRB: u16 = 0,
    CRA: u16 = 0,
};

const ra8_dtc_event_fn_t = *const fn (?*anyopaque, u16) callconv(.c) void;
const ra8_isr_fn_t = *const fn (?*anyopaque) callconv(.c) void;

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_init(baud: u32) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(buf, len));
}
inline fn ra8_board_uart_console_flush() ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_init() callconv(.c) ra8_err_t;
extern fn ra8_elc_init() callconv(.c) ra8_err_t;
extern fn ra8_elc_software_trigger(index: u8) callconv(.c) ra8_err_t;
extern fn ra8_isr_register(event: u16, handler: ra8_isr_fn_t, ctx: ?*anyopaque, prio: u8, out_slot: *u16) callconv(.c) ra8_err_t;
extern fn ra8_dtc_init(vector_base: *anyopaque) callconv(.c) ra8_err_t;
extern fn ra8_dtc_enable() callconv(.c) ra8_err_t;
extern fn ra8_dtc_attach_handler(fn_ptr: ra8_dtc_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
extern fn ra8_dtc_dispatch() callconv(.c) void;
extern fn ra8_cache_dcache_clean_by_addr(addr: *const anyopaque, size: u32) callconv(.c) ra8_err_t;
extern fn ra8_cache_dcache_invalidate_by_addr(addr: *const anyopaque, size: u32) callconv(.c) ra8_err_t;

const k_dtc_coh_pass_banner = "dtc_coherency_hil: dtc coherent PASS\r\n";
const k_dtc_coh_fail_banner = "dtc_coherency_hil: dtc coherent FAIL\r\n";

var s_src: [k_dtc_coh_buf_words]u32 align(k_dtc_coh_align) = @splat(0);
var s_dst: [k_dtc_coh_buf_words]u32 align(k_dtc_coh_align) = @splat(0);
var s_dtc_vt: [k_dtc_coh_vt_entries]u32 align(k_dtc_coh_vt_align) = @splat(0);
var s_dtc_ti: r_dtc_xfer_info_t align(k_dtc_coh_align) = .{};
var s_dtc_slot: u16 = 0;

fn dtc_coh_park() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn dtc_coh_complete_cb(ctx: ?*anyopaque, status: u16) callconv(.c) void {
    _ = ctx;
    _ = status;
}

fn dtc_coh_swevt_isr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    ra8_dtc_dispatch();
}

fn ra8_icu_ielsr(index: u16) ?*volatile u32 {
    if (index >= k_ra8_icu_num_ielsr) return null;
    return @ptrFromInt(k_ra8_icu_base_addr + k_ra8_icu_off_ielsr0 + (@as(usize, index) * @sizeOf(u32)));
}

fn dtc_coh_setup_or_halt() void {
    const cfg = ra8_board_bringup_cfg_t{};
    var out = ra8_board_bringup_out_t{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) dtc_coh_park();
    if (ra8_isr_init() != k_ra8_ok) dtc_coh_park();
    if (ra8_elc_init() != k_ra8_ok) dtc_coh_park();
    if (ra8_board_uart_console_init(k_dtc_coh_baud) != k_ra8_ok) dtc_coh_park();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) dtc_coh_park();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) dtc_coh_park();
}

fn dtc_coh_bringup_or_halt() void {
    if (ra8_dtc_init(&s_dtc_vt) != k_ra8_ok) dtc_coh_park();
    if (ra8_dtc_attach_handler(&dtc_coh_complete_cb, null) != k_ra8_ok) dtc_coh_park();
    if (ra8_isr_register(k_dtc_coh_event_swevt0, &dtc_coh_swevt_isr, null, k_dtc_coh_isr_prio, &s_dtc_slot) != k_ra8_ok) {
        dtc_coh_park();
    }
    if (s_dtc_slot >= k_dtc_coh_vt_entries) dtc_coh_park();
}

fn dtc_coh_fill_buffers() void {
    for (0..k_dtc_coh_buf_words) |i| {
        const idx: u32 = @intCast(i);
        s_src[i] = idx ^ (idx >> k_dtc_coh_byte_sh);
        s_dst[i] = k_dtc_coh_sentinel;
    }
}

fn dtc_coh_program_ti() void {
    const mra: u32 = (k_dtc_coh_md_block << 6) | (k_dtc_coh_sz_word << 4) | (k_dtc_coh_sm_inc << 2);
    const mrb: u32 = (k_dtc_coh_dm_inc << 2);
    s_dtc_ti.MR = (mra << 24) | (mrb << 16);
    s_dtc_ti.SAR = @intCast(@intFromPtr(&s_src[0]));
    s_dtc_ti.DAR = @intCast(@intFromPtr(&s_dst[0]));
    s_dtc_ti.CRB = k_dtc_coh_crb_one_block;
    s_dtc_ti.CRA = k_dtc_coh_cra_block_256;
    s_dtc_vt[s_dtc_slot] = @intCast(@intFromPtr(&s_dtc_ti));
}

fn dtc_coh_arm_slot() ra8_err_t {
    const slot_reg = ra8_icu_ielsr(s_dtc_slot) orelse return k_ra8_err_hw_error;
    slot_reg.* |= k_ra8_ielsr_dtce_mask;
    return k_ra8_ok;
}

fn dtc_coh_verify() u8 {
    for (0..k_dtc_coh_buf_words) |i| {
        if (s_dst[i] != s_src[i]) return 0;
    }
    return 1;
}

fn dtc_coh_run_once(out_ok: *u8) ra8_err_t {
    out_ok.* = 0;
    if (ra8_cache_dcache_clean_by_addr(&s_src, @intCast(@sizeOf(@TypeOf(s_src)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    if (ra8_cache_dcache_clean_by_addr(&s_dtc_ti, @intCast(@sizeOf(@TypeOf(s_dtc_ti)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    const en = ra8_dtc_enable();
    if (en != k_ra8_ok) return en;
    const arm = dtc_coh_arm_slot();
    if (arm != k_ra8_ok) return arm;
    const trig = ra8_elc_software_trigger(k_dtc_coh_swevt_index);
    if (trig != k_ra8_ok) return trig;

    var done = false;
    var i: u32 = 0;
    while (i < k_dtc_coh_poll_limit) : (i += 1) {
        if (ra8_cache_dcache_invalidate_by_addr(&s_dst, @intCast(@sizeOf(@TypeOf(s_dst)))) != k_ra8_ok) {
            return k_ra8_err_hw_error;
        }
        if (dtc_coh_verify() != 0) {
            done = true;
            break;
        }
    }
    if (!done) return k_ra8_err_hw_timeout;
    out_ok.* = 1;
    return k_ra8_ok;
}

fn dtc_coh_report(ok: u8) void {
    if (ok != 0) {
        _ = ra8_board_uart_console_write(k_dtc_coh_pass_banner.ptr, k_dtc_coh_pass_banner.len);
        _ = ra8_board_uart_console_flush();
        ra8_log_emit_info("dtc_coherency_hil", "dtc coherent PASS");
        _ = ra8_board_led_toggle(k_ra8_board_led1);
    } else {
        _ = ra8_board_uart_console_write(k_dtc_coh_fail_banner.ptr, k_dtc_coh_fail_banner.len);
        _ = ra8_board_uart_console_flush();
        ra8_log_emit_info("dtc_coherency_hil", "dtc coherent FAIL");
        _ = ra8_board_led_toggle(k_ra8_board_led2);
    }
}

pub fn main() noreturn {
    ra8_log_init();
    ra8_log_emit_info("dtc_coherency_hil", "==== dtc_coherency_hil: M85 D-cache DTC descriptor coherency ====");

    dtc_coh_setup_or_halt();
    dtc_coh_bringup_or_halt();

    dtc_coh_fill_buffers();
    dtc_coh_program_ti();

    var ok: u8 = 0;
    const err = dtc_coh_run_once(&ok);
    const good: u8 = if (err == k_ra8_ok and ok != 0) 1 else 0;
    dtc_coh_report(good);

    dtc_coh_park();
}
