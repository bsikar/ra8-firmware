const core = @import("fw_core");
const net_types = @import("net_types");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_plodiv_div4: u8 = 3;
const k_ra8_clock_id_cpuclk0: u8 = 0;

const k_ns_pll2_mul_int: u8 = 80;
const k_ns_pll2_mul_quarters: u8 = 0;
const k_ns_step_start: u32 = 0;
const k_ns_step_pll2: u32 = 1;
const k_ns_step_usbfs: u32 = 2;
const k_ns_step_query: u32 = 3;
const k_ns_step_veneers_ok: u32 = 4;
const k_ns_scb_vtor_addr: usize = 0xE000ED08;

extern fn ra8_nsc_cgc_pll2_enable(mul_int: u8, mul_quarters: u8, p_div_code: u8) callconv(.c) u16;
extern fn ra8_nsc_cgc_usbfs_clock_enable() callconv(.c) u16;
extern fn ra8_nsc_cgc_get_clock_hz(id: u8, hz_out: *volatile u32) callconv(.c) u16;
extern fn SVC_Handler() callconv(.c) void;
extern fn PendSV_Handler() callconv(.c) void;
extern fn _tx_timer_interrupt() callconv(.c) void;

extern var g_ra8_threadx_systick_ready: u32;
extern var g_ra8_ls_ns_stack_top: u32;
extern var g_ra8_ls_ns_bss_start: u32;
extern var g_ra8_ls_ns_bss_end: u32;
extern var g_ra8_ls_ns_run_start: u32;

pub export var g_tz_nsc_cgc_usb_ns_alive: u32 linksection(".ns_bss") = undefined;
pub export var g_tz_nsc_cgc_usb_init_step: u32 linksection(".ns_bss") = undefined;
pub export var g_tz_nsc_cgc_usb_match: u32 linksection(".ns_bss") = undefined;
pub export var g_tz_nsc_cgc_usb_mismatch: u32 linksection(".ns_bss") = undefined;
pub export var g_tz_nsc_cgc_usb_clock_hz: u32 linksection(".ns_bss") = undefined;
pub export var g_tz_nsc_cgc_usb_sp_probe: u32 linksection(".ns_bss") = undefined;

fn nsPark() linksection(".ns_text") noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn nsExerciseVeneers() linksection(".ns_text") bool {
    const step: *volatile u32 = &g_tz_nsc_cgc_usb_init_step;
    const mismatch: *volatile u32 = &g_tz_nsc_cgc_usb_mismatch;

    step.* = k_ns_step_pll2;
    if (ra8_nsc_cgc_pll2_enable(k_ns_pll2_mul_int, k_ns_pll2_mul_quarters, k_ra8_plodiv_div4) != k_ra8_ok) {
        mismatch.* += 1;
        return false;
    }

    step.* = k_ns_step_usbfs;
    if (ra8_nsc_cgc_usbfs_clock_enable() != k_ra8_ok) {
        mismatch.* += 1;
        return false;
    }

    var sp_local: u32 = 0;
    const sp_probe: *volatile u32 = &g_tz_nsc_cgc_usb_sp_probe;
    sp_probe.* = @intFromPtr(&sp_local);
    step.* = k_ns_step_query;
    if (ra8_nsc_cgc_get_clock_hz(k_ra8_clock_id_cpuclk0, &g_tz_nsc_cgc_usb_clock_hz) != k_ra8_ok) {
        mismatch.* += 1;
        return false;
    }

    step.* = k_ns_step_veneers_ok;
    return true;
}

pub export fn ns_reset_handler() linksection(".ns_text") callconv(.c) noreturn {
    var dst: [*]volatile u32 = @ptrCast(&g_ra8_ls_ns_bss_start);
    const end_addr = @intFromPtr(&g_ra8_ls_ns_bss_end);
    while (@intFromPtr(dst) < end_addr) {
        dst[0] = 0;
        dst += 1;
    }

    const alive: *volatile u32 = &g_tz_nsc_cgc_usb_ns_alive;
    const step: *volatile u32 = &g_tz_nsc_cgc_usb_init_step;
    const match: *volatile u32 = &g_tz_nsc_cgc_usb_match;
    const mismatch: *volatile u32 = &g_tz_nsc_cgc_usb_mismatch;
    const clk_hz: *volatile u32 = &g_tz_nsc_cgc_usb_clock_hz;

    alive.* = 1;
    step.* = k_ns_step_start;
    match.* = 0;
    mismatch.* = 0;
    clk_hz.* = 0;

    if (!nsExerciseVeneers()) {
        nsPark();
    }

    const vtor: *volatile u32 = @ptrFromInt(k_ns_scb_vtor_addr);
    vtor.* = @intFromPtr(&g_ra8_ls_ns_run_start);

    net_types._tx_initialize_kernel_enter();
    nsPark();
}

export fn ns_systick_handler() linksection(".ns_text") callconv(.c) void {
    const ready: *const volatile u32 = &g_ra8_threadx_systick_ready;
    if (ready.* != 0) {
        _tx_timer_interrupt();
    }
}

export fn ns_nmi_halt() linksection(".ns_text") callconv(.c) noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

export const g_ra8_ns_vector_table: [16]?*const anyopaque align(8) linksection(".ns_vectors") = .{
    @ptrCast(&g_ra8_ls_ns_stack_top),
    @ptrCast(&ns_reset_handler),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    null,
    null,
    null,
    @ptrCast(&SVC_Handler),
    @ptrCast(&ns_nmi_halt),
    null,
    @ptrCast(&PendSV_Handler),
    @ptrCast(&ns_systick_handler),
};
