// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! DTC cache-coherency HIL gate for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;
const k_ra8_ok: Ra8Err = core.err.ok;
const k_ra8_err_hw_timeout: Ra8Err = 0x0203;
const k_ra8_err_hw_error: Ra8Err = 0x0204;

const dtc_coh_baud: u32 = 115200;
const dtc_coh_buf_words: usize = 256;
const dtc_coh_poll_limit: u32 = 100000;
const dtc_coh_sentinel: u32 = 0xA5A5A5A5;
const dtc_coh_byte_sh: u5 = 8;
const dtc_coh_align: usize = 32;
const dtc_coh_isr_prio: u8 = 12;

const dtc_coh_event_swevt0: u16 = 0x0CC;
const dtc_coh_swevt_index: u8 = 0;

const dtc_coh_md_block: u32 = 0x2;
const dtc_coh_sz_word: u32 = 0x2;
const dtc_coh_sm_inc: u32 = 0x2;
const dtc_coh_dm_inc: u32 = 0x2;
const dtc_coh_cra_block_256: u16 = 0x0000;
const dtc_coh_crb_one_block: u16 = 0x0001;
const dtc_coh_vt_entries: usize = 96;
const dtc_coh_vt_align: usize = 1024;

const k_ra8_icu_base_addr: usize = 0x40006000;
const k_ra8_icu_off_ielsr0: usize = 0x6300;
const k_ra8_icu_num_ielsr: u16 = 96;
const k_ra8_ielsr_dtce_mask: u32 = 0x01000000;

const dtc_coh_pass_banner = "dtc_coherency_hil: dtc coherent PASS\r\n";
const dtc_coh_fail_banner = "dtc_coherency_hil: dtc coherent FAIL\r\n";

var src: [dtc_coh_buf_words]u32 align(dtc_coh_align) = @splat(0);
var dst: [dtc_coh_buf_words]u32 align(dtc_coh_align) = @splat(0);
var dtc_vt: [dtc_coh_vt_entries]u32 align(dtc_coh_vt_align) = @splat(0);
var dtc_ti: hal.dtc.Ti align(dtc_coh_align) = .{};
var dtc_slot: u16 = 0;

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
    hal.dtc.ra8_dtc_dispatch();
}

fn ra8_icu_ielsr(index: u16) ?*volatile u32 {
    if (index >= k_ra8_icu_num_ielsr) return null;
    return @ptrFromInt(k_ra8_icu_base_addr + k_ra8_icu_off_ielsr0 + (@as(usize, index) * @sizeOf(u32)));
}

fn dtc_coh_setup_or_halt() void {
    const cfg = board.bringup.Cfg{};
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) dtc_coh_park();
    if (hal.isr.init() != k_ra8_ok) dtc_coh_park();
    if (hal.sys.elc.ra8_elc_init() != k_ra8_ok) dtc_coh_park();
    if (board.console.init(dtc_coh_baud) != k_ra8_ok) dtc_coh_park();
    if (board.leds.init(board.leds.led1) != k_ra8_ok) dtc_coh_park();
    if (board.leds.init(board.leds.led2) != k_ra8_ok) dtc_coh_park();
}

fn dtc_coh_bringup_or_halt() void {
    if (hal.dtc.ra8_dtc_init(&dtc_vt) != k_ra8_ok) dtc_coh_park();
    if (hal.dtc.ra8_dtc_attach_handler(&dtc_coh_complete_cb, null) != k_ra8_ok) dtc_coh_park();
    if (hal.isr.register(dtc_coh_event_swevt0, @ptrCast(&dtc_coh_swevt_isr), null, dtc_coh_isr_prio, &dtc_slot) != k_ra8_ok) {
        dtc_coh_park();
    }
    if (dtc_slot >= dtc_coh_vt_entries) dtc_coh_park();
}

fn dtc_coh_fill_buffers() void {
    for (0..dtc_coh_buf_words) |i| {
        const idx: u32 = @intCast(i);
        src[i] = idx ^ (idx >> dtc_coh_byte_sh);
        dst[i] = dtc_coh_sentinel;
    }
}

fn dtc_coh_program_ti() void {
    const mra: u32 = (dtc_coh_md_block << 6) | (dtc_coh_sz_word << 4) | (dtc_coh_sm_inc << 2);
    const mrb: u32 = (dtc_coh_dm_inc << 2);
    dtc_ti.MR = (mra << 24) | (mrb << 16);
    dtc_ti.SAR = @intCast(@intFromPtr(&src[0]));
    dtc_ti.DAR = @intCast(@intFromPtr(&dst[0]));
    dtc_ti.CRB = dtc_coh_crb_one_block;
    dtc_ti.CRA = dtc_coh_cra_block_256;
    dtc_vt[dtc_slot] = @intCast(@intFromPtr(&dtc_ti));
}

fn dtc_coh_arm_slot() Ra8Err {
    const slot_reg = ra8_icu_ielsr(dtc_slot) orelse return k_ra8_err_hw_error;
    slot_reg.* |= k_ra8_ielsr_dtce_mask;
    return k_ra8_ok;
}

fn dtc_coh_verify() bool {
    for (0..dtc_coh_buf_words) |i| {
        if (dst[i] != src[i]) return false;
    }
    return true;
}

fn dtc_coh_run_once(out_ok: *bool) Ra8Err {
    out_ok.* = false;
    if (hal.sys.cache.ra8_cache_dcache_clean_by_addr(&src, @intCast(@sizeOf(@TypeOf(src)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    if (hal.sys.cache.ra8_cache_dcache_clean_by_addr(&dtc_ti, @intCast(@sizeOf(@TypeOf(dtc_ti)))) != k_ra8_ok) {
        return k_ra8_err_hw_error;
    }
    const en = hal.dtc.ra8_dtc_enable();
    if (en != k_ra8_ok) return en;
    const arm = dtc_coh_arm_slot();
    if (arm != k_ra8_ok) return arm;
    const trig = hal.sys.elc.ra8_elc_software_trigger(dtc_coh_swevt_index);
    if (trig != k_ra8_ok) return trig;

    var done = false;
    var i: u32 = 0;
    while (i < dtc_coh_poll_limit) : (i += 1) {
        if (hal.sys.cache.ra8_cache_dcache_invalidate_by_addr(&dst, @intCast(@sizeOf(@TypeOf(dst)))) != k_ra8_ok) {
            return k_ra8_err_hw_error;
        }
        if (dtc_coh_verify()) {
            done = true;
            break;
        }
    }
    if (!done) return k_ra8_err_hw_timeout;
    out_ok.* = true;
    return k_ra8_ok;
}

fn dtc_coh_report(ok: bool) void {
    if (ok) {
        _ = board.console.write(dtc_coh_pass_banner);
        _ = board.console.flush();
        core.log.emitInfo("dtc_coherency_hil", "dtc coherent PASS");
        _ = board.leds.toggle(board.leds.led1);
    } else {
        _ = board.console.write(dtc_coh_fail_banner);
        _ = board.console.flush();
        core.log.emitInfo("dtc_coherency_hil", "dtc coherent FAIL");
        _ = board.leds.toggle(board.leds.led2);
    }
}

pub fn main() noreturn {
    core.log.init();
    core.log.emitInfo("dtc_coherency_hil", "==== dtc_coherency_hil: M85 D-cache DTC descriptor coherency ====");

    dtc_coh_setup_or_halt();
    dtc_coh_bringup_or_halt();

    dtc_coh_fill_buffers();
    dtc_coh_program_ti();

    var ok = false;
    const err = dtc_coh_run_once(&ok);
    const good = err == k_ra8_ok and ok;
    dtc_coh_report(good);

    dtc_coh_park();
}
