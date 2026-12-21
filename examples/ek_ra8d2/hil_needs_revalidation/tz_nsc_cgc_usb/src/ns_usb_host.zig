const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 0x204;
const k_ra8_err_hw_timeout: u16 = 0x203;
const k_ra8_err_invalid_state: u16 = 0x104;
const k_ra8_err_invalid_size: u16 = 0x105;

const k_ra8_usb_speed_hs: u8 = 1;
const k_tx_thread_size: u32 = 176;
const k_ns_host_stack_bytes: usize = 8192;

const k_ns_bm_std_dev_in: u8 = 0x80;
const k_ns_bm_std_dev_out: u8 = 0x00;
const k_ns_breq_get_desc: u8 = 0x06;
const k_ns_breq_set_addr: u8 = 0x05;
const k_ns_breq_set_config: u8 = 0x09;
const k_ns_desc_device: u16 = 0x01;
const k_ns_dev_desc_len: usize = 18;
const k_ns_off_dev_pid: usize = 10;
const k_ns_byte_bits: u5 = 8;
const k_ns_config_value: u16 = 1;

const k_ns_vbus_settle_ms: u32 = 200;
const k_ns_attach_to_ms: u32 = 2000;
const k_ns_debounce_ms: u32 = 500;
const k_ns_reset_hold_ms: u32 = 50;
const k_ns_recovery_ms: u32 = 20;
const k_ns_addr_settle_ms: u32 = 5;
const k_ns_enum_tries: u8 = 8;
const k_ns_attach_spin: u32 = 50000000;
const k_ns_dev_addr: u8 = 1;
const k_ns_mps: u16 = 64;
const k_ns_payload: usize = 60;
const k_ns_echo_buf: usize = 64;
const k_ns_ep_in_num: u8 = 1;
const k_ns_ep_out_num: u8 = 2;
const k_ns_host_pipe_in: u8 = 1;
const k_ns_host_pipe_out: u8 = 2;
const k_ns_pat_round_mul: u32 = 97;
const k_ns_pat_idx_mul: u32 = 7;
const k_ns_pat_bias: u32 = 0x5A;
const k_ns_boot_wait_tk: u32 = 500;
const k_ns_retry_tk: u32 = 1000;

const Ra8UsbSetup = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

comptime {
    if (@sizeOf(Ra8UsbSetup) != 8) @compileError("Ra8UsbSetup size mismatch");
}

extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_time_ms() callconv(.c) u32;
extern fn _tx_thread_sleep(ticks: u32) callconv(.c) u32;

extern fn ra8_usb_host_init(speed: u8) callconv(.c) u16;
extern fn ra8_usb_host_deinit(speed: u8) callconv(.c) u16;
extern fn ra8_usb_host_line_state(speed: u8) callconv(.c) u16;
extern fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) callconv(.c) u16;
extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) callconv(.c) u16;
extern fn ra8_usb_host_set_target(speed: u8, dev_addr: u8) callconv(.c) u16;
extern fn ra8_usb_host_control_xfer(
    speed: u8,
    setup: *const Ra8UsbSetup,
    data: ?[*]u8,
    len: u16,
    actual_len: ?*u16,
) callconv(.c) u16;
extern fn ra8_usb_host_pipe_setup(
    speed: u8,
    pipe: u8,
    dev_addr: u8,
    ep_num: u8,
    is_in: bool,
    mps: u16,
) callconv(.c) u16;
extern fn ra8_usb_host_bulk_out(speed: u8, pipe: u8, data: [*]const u8, len: u16) callconv(.c) u16;
extern fn ra8_usb_host_bulk_in(speed: u8, pipe: u8, data: [*]u8, max_len: u16, actual_len: *u16) callconv(.c) u16;

pub export var g_tz_usb_host_phase: u32 = 0;
pub export var g_tz_usb_host_pid: u32 = 0;
pub export var g_tz_usb_host_rounds_ok: u32 = 0;
pub export var g_tz_usb_host_err: u32 = 0;

pub export var s_ns_host_thread: [k_tx_thread_size]u8 align(4) = @splat(0);
pub export var s_ns_host_stack: [k_ns_host_stack_bytes]u8 align(8) = @splat(0);
pub export var s_ns_host_thread_name: [11:0]u8 = "ns_usb_host".*;

var s_tx: [k_ns_payload]u8 align(4) = @splat(0);
var s_rx: [k_ns_echo_buf]u8 align(4) = @splat(0);

fn nsHostPatternFill(round: u32, out: []u8) void {
    for (out, 0..) |*dst, i| {
        const idx: u32 = @intCast(i);
        const v: u32 = (round *% k_ns_pat_round_mul) +% (idx *% k_ns_pat_idx_mul) +% k_ns_pat_bias;
        dst.* = @truncate(v);
    }
}

fn nsHostGetDevDesc(desc: *[k_ns_dev_desc_len]u8) u16 {
    const setup: Ra8UsbSetup = .{
        .bm_request_type = k_ns_bm_std_dev_in,
        .b_request = k_ns_breq_get_desc,
        .w_value = k_ns_desc_device << 8,
        .w_index = 0,
        .w_length = k_ns_dev_desc_len,
    };
    var rx: u16 = 0;
    const err = ra8_usb_host_control_xfer(k_ra8_usb_speed_hs, &setup, desc, k_ns_dev_desc_len, &rx);
    if (err != k_ra8_ok) return err;
    return if (rx == k_ns_dev_desc_len) k_ra8_ok else k_ra8_err_hw_error;
}

fn nsHostEnumHunt(desc: *[k_ns_dev_desc_len]u8) u16 {
    ra8_delay_ms(k_ns_vbus_settle_ms);
    const t0 = ra8_time_ms();
    var spin: u32 = 0;
    while (spin < k_ns_attach_spin) : (spin += 1) {
        if (ra8_usb_host_line_state(k_ra8_usb_speed_hs) != 0) break;
        if ((ra8_time_ms() -% t0) > k_ns_attach_to_ms) break;
    }
    ra8_delay_ms(k_ns_debounce_ms);
    var err: u16 = k_ra8_err_hw_timeout;
    var attempt: u8 = 0;
    while (attempt < k_ns_enum_tries) : (attempt += 1) {
        _ = ra8_usb_host_bus_reset(k_ra8_usb_speed_hs, true);
        ra8_delay_ms(k_ns_reset_hold_ms);
        _ = ra8_usb_host_bus_reset(k_ra8_usb_speed_hs, false);
        _ = ra8_usb_host_set_uact(k_ra8_usb_speed_hs, true);
        ra8_delay_ms(k_ns_recovery_ms);
        _ = ra8_usb_host_set_target(k_ra8_usb_speed_hs, 0);
        err = nsHostGetDevDesc(desc);
        if (err == k_ra8_ok) return k_ra8_ok;
    }
    return err;
}

fn nsHostSetAddress() u16 {
    const setup: Ra8UsbSetup = .{
        .bm_request_type = k_ns_bm_std_dev_out,
        .b_request = k_ns_breq_set_addr,
        .w_value = k_ns_dev_addr,
        .w_index = 0,
        .w_length = 0,
    };
    const err = ra8_usb_host_control_xfer(k_ra8_usb_speed_hs, &setup, null, 0, null);
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_ns_addr_settle_ms);
    return ra8_usb_host_set_target(k_ra8_usb_speed_hs, k_ns_dev_addr);
}

fn nsHostSetConfig() u16 {
    const setup: Ra8UsbSetup = .{
        .bm_request_type = k_ns_bm_std_dev_out,
        .b_request = k_ns_breq_set_config,
        .w_value = k_ns_config_value,
        .w_index = 0,
        .w_length = 0,
    };
    return ra8_usb_host_control_xfer(k_ra8_usb_speed_hs, &setup, null, 0, null);
}

fn nsHostOpenPipes() u16 {
    const err = ra8_usb_host_pipe_setup(
        k_ra8_usb_speed_hs,
        k_ns_host_pipe_out,
        k_ns_dev_addr,
        k_ns_ep_out_num,
        false,
        k_ns_mps,
    );
    if (err != k_ra8_ok) return err;
    return ra8_usb_host_pipe_setup(
        k_ra8_usb_speed_hs,
        k_ns_host_pipe_in,
        k_ns_dev_addr,
        k_ns_ep_in_num,
        true,
        k_ns_mps,
    );
}

fn nsHostEnumerate(out_pid: *u32) u16 {
    var desc: [k_ns_dev_desc_len]u8 = @splat(0);
    var err = nsHostEnumHunt(&desc);
    if (err != k_ra8_ok) return err;
    out_pid.* = @as(u32, desc[k_ns_off_dev_pid]) | (@as(u32, desc[k_ns_off_dev_pid + 1]) << k_ns_byte_bits);
    err = nsHostSetAddress();
    if (err != k_ra8_ok) return err;
    err = nsHostSetConfig();
    if (err != k_ra8_ok) return err;
    return nsHostOpenPipes();
}

fn nsHostEchoRound(round: u32) u16 {
    nsHostPatternFill(round, &s_tx);
    var err = ra8_usb_host_bulk_out(k_ra8_usb_speed_hs, k_ns_host_pipe_out, &s_tx, k_ns_payload);
    if (err != k_ra8_ok) return err;
    var rx: u16 = 0;
    err = ra8_usb_host_bulk_in(k_ra8_usb_speed_hs, k_ns_host_pipe_in, &s_rx, k_ns_echo_buf, &rx);
    if (err != k_ra8_ok) return err;
    if (rx != k_ns_payload) return k_ra8_err_invalid_size;
    var i: usize = 0;
    while (i < k_ns_payload) : (i += 1) {
        if (s_rx[i] != s_tx[i]) return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

pub export fn ns_host_worker(arg: u32) callconv(.c) void {
    _ = arg;
    _ = _tx_thread_sleep(k_ns_boot_wait_tk);

    const phase_p: *volatile u32 = &g_tz_usb_host_phase;
    const pid_p: *volatile u32 = &g_tz_usb_host_pid;
    const rounds_p: *volatile u32 = &g_tz_usb_host_rounds_ok;
    const err_p: *volatile u32 = &g_tz_usb_host_err;

    var pid: u32 = 0;
    while (true) {
        phase_p.* = 1;
        var err = ra8_usb_host_init(k_ra8_usb_speed_hs);
        if (err != k_ra8_ok) {
            err_p.* = err;
            _ = _tx_thread_sleep(k_ns_retry_tk);
            continue;
        }
        phase_p.* = 2;
        err = nsHostEnumerate(&pid);
        if (err != k_ra8_ok) {
            err_p.* = err;
            _ = ra8_usb_host_deinit(k_ra8_usb_speed_hs);
            _ = _tx_thread_sleep(k_ns_retry_tk);
            continue;
        }
        pid_p.* = pid;
        phase_p.* = 3;
        break;
    }

    phase_p.* = 4;
    var round: u32 = 0;
    while (true) {
        const err = nsHostEchoRound(round);
        if (err == k_ra8_ok) {
            rounds_p.* += 1;
        } else if (err_p.* == 0) {
            err_p.* = err;
        }
        round +%= 1;
    }
}
