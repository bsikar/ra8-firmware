//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/fuzz/tests/*.zig` and
//! `tests/bench/{src,tests}/*.zig`. Replaces `translate_c` over the fuzz and
//! benchmark C headers with verified C-ABI bindings backed by
//! `ui_common_compat` and pure-Zig ports of the inline header helpers
//! (`ra8_test_output.h`, `ra8_bench.h`, `eth_frame_fixture.h`).

const std = @import("std");
const common = @import("ui_common_compat");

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
pub const k_ra8_err_validation_failed = common.k_ra8_err_validation_failed;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
pub const k_ra8_err_decomp_output_cap = common.k_ra8_err_decomp_output_cap;
pub const k_ra8_err_decomp_ratio = common.k_ra8_err_decomp_ratio;
pub const k_ra8_err_decomp_entries = common.k_ra8_err_decomp_entries;
pub const k_ra8_err_decomp_depth = common.k_ra8_err_decomp_depth;
pub const k_ra8_err_decomp_iterations = common.k_ra8_err_decomp_iterations;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// ---- POSIX unistd.h standard descriptors -----------------------------------
pub const STDOUT_FILENO: c_int = 1;
pub const STDERR_FILENO: c_int = 2;

// ---- tests/support/inc/ra8_test_output.h -----------------------------------
pub const ra8_test_output_limit_t = usize;
pub const k_ra8_test_output_text_cap: ra8_test_output_limit_t = 65535;
pub const k_ra8_test_output_dec_cap: ra8_test_output_limit_t = 20;
pub const k_ra8_test_output_hex_cap: ra8_test_output_limit_t = 16;
pub const k_ra8_test_output_dec_base: ra8_test_output_limit_t = 10;
pub const k_ra8_test_output_hex_base: ra8_test_output_limit_t = 16;
pub const k_ra8_test_output_fixed_scale: ra8_test_output_limit_t = 100;

pub const ra8_test_output_status_t = u8;
pub const k_ra8_test_output_ok: ra8_test_output_status_t = 0;
pub const k_ra8_test_output_invalid: ra8_test_output_status_t = 1;
pub const k_ra8_test_output_short: ra8_test_output_status_t = 2;
pub const k_ra8_test_output_error: ra8_test_output_status_t = 3;

pub const ra8_test_output_result_t = extern struct {
    status: ra8_test_output_status_t = 0,
    accepted: usize = 0,
    os_error: c_int = 0,
};

pub const ra8_test_output_write_fn_t = ?*const fn (
    context: ?*anyopaque,
    bytes: [*c]const u8,
    length: usize,
) callconv(.c) ra8_test_output_result_t;

pub const ra8_test_output_t = extern struct {
    write: ra8_test_output_write_fn_t = null,
    context: ?*anyopaque = null,
    status: ra8_test_output_status_t = 0,
    os_error: c_int = 0,
};

pub const ra8_test_output_fd_t = extern struct {
    descriptor: c_int = 0,
};

pub fn internal_test_output_init(
    output: ?*ra8_test_output_t,
    write: ra8_test_output_write_fn_t,
    context: ?*anyopaque,
) bool {
    const out = output orelse return false;
    if (write == null or context == null) return false;
    out.write = write;
    out.context = context;
    out.status = k_ra8_test_output_ok;
    out.os_error = 0;
    return true;
}

pub fn internal_test_output_fd_write(
    context: ?*anyopaque,
    bytes: [*c]const u8,
    length: usize,
) callconv(.c) ra8_test_output_result_t {
    var result: ra8_test_output_result_t = .{};
    if (context == null or (bytes == null and length != 0)) {
        result.status = k_ra8_test_output_invalid;
        return result;
    }
    const state: *const ra8_test_output_fd_t = @ptrCast(@alignCast(context.?));
    if (state.descriptor < 0) {
        result.status = k_ra8_test_output_invalid;
        return result;
    }
    if (length == 0) {
        result.status = k_ra8_test_output_ok;
        return result;
    }
    var accepted: isize = -1;
    while (true) {
        accepted = std.c.write(state.descriptor, @ptrCast(bytes), length);
        if (!(accepted < 0 and std.c._errno().* == @backingInt(std.c.E.INTR))) {
            break;
        }
    }
    if (accepted < 0) {
        result.status = k_ra8_test_output_error;
        result.os_error = std.c._errno().*;
        return result;
    }
    if (accepted == 0) {
        result.status = k_ra8_test_output_short;
        return result;
    }
    result.status = k_ra8_test_output_ok;
    result.accepted = @intCast(accepted);
    return result;
}

pub fn internal_test_output_fd_init(
    output: ?*ra8_test_output_t,
    state: ?*ra8_test_output_fd_t,
    descriptor: c_int,
) bool {
    if (output == null or state == null or descriptor < 0) return false;
    state.?.descriptor = descriptor;
    return internal_test_output_init(output, internal_test_output_fd_write, state);
}

pub fn internal_test_output_latch(
    output: ?*ra8_test_output_t,
    status: ra8_test_output_status_t,
    os_error: c_int,
) ra8_test_output_status_t {
    const out = output orelse return k_ra8_test_output_invalid;
    if (out.status == k_ra8_test_output_ok and status != k_ra8_test_output_ok) {
        out.status = status;
        out.os_error = os_error;
    }
    return out.status;
}

pub fn internal_test_output_write_all(
    output: ?*ra8_test_output_t,
    bytes: [*c]const u8,
    length: usize,
) ra8_test_output_status_t {
    const out = output orelse return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
    const write_fn = out.write orelse return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
    if (bytes == null and length != 0) {
        return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
    }
    if (out.status != k_ra8_test_output_ok) {
        return out.status;
    }
    var offset: usize = 0;
    while (offset < length) {
        const remaining = length - offset;
        const result = write_fn(out.context, bytes + offset, remaining);
        if (result.accepted > remaining) {
            return internal_test_output_latch(output, k_ra8_test_output_invalid, result.os_error);
        }
        if (result.status != k_ra8_test_output_ok) {
            return internal_test_output_latch(output, result.status, result.os_error);
        }
        if (result.accepted == 0) {
            return internal_test_output_latch(output, k_ra8_test_output_short, result.os_error);
        }
        offset += result.accepted;
    }
    return k_ra8_test_output_ok;
}

pub fn internal_test_output_text(
    output: ?*ra8_test_output_t,
    text: [*c]const u8,
) ra8_test_output_status_t {
    if (text == null) {
        return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
    }
    var length: usize = 0;
    while (length < k_ra8_test_output_text_cap) : (length += 1) {
        if (text[length] == 0) {
            return internal_test_output_write_all(output, text, length);
        }
    }
    return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
}

pub fn internal_test_output_fd_text(descriptor: c_int, text: [*c]const u8) ra8_test_output_status_t {
    var output: ra8_test_output_t = .{};
    var state: ra8_test_output_fd_t = .{};
    if (!internal_test_output_fd_init(&output, &state, descriptor)) {
        return k_ra8_test_output_invalid;
    }
    return internal_test_output_text(&output, text);
}

pub fn internal_test_output_u64(
    output: ?*ra8_test_output_t,
    value: u64,
) ra8_test_output_status_t {
    var reversed: [k_ra8_test_output_dec_cap]u8 = undefined;
    var digits: usize = 0;
    var remaining = value;
    while (true) {
        reversed[digits] = @intCast('0' + (remaining % k_ra8_test_output_dec_base));
        remaining /= k_ra8_test_output_dec_base;
        digits += 1;
        if (remaining == 0) break;
    }
    var rendered: [k_ra8_test_output_dec_cap]u8 = undefined;
    for (0..digits) |index| {
        rendered[index] = reversed[digits - 1 - index];
    }
    return internal_test_output_write_all(output, &rendered, digits);
}

pub fn internal_test_output_i64(
    output: ?*ra8_test_output_t,
    value: i64,
) ra8_test_output_status_t {
    var magnitude: u64 = @bitCast(value);
    if (value < 0) {
        const dash = "-";
        if (internal_test_output_write_all(output, dash.ptr, 1) != k_ra8_test_output_ok) {
            return if (output) |out| out.status else k_ra8_test_output_invalid;
        }
        magnitude = @as(u64, @intCast(-(value + 1))) + 1;
    }
    return internal_test_output_u64(output, magnitude);
}

pub fn internal_test_output_hex64(
    output: ?*ra8_test_output_t,
    value: u64,
    min_digits: u8,
    uppercase: bool,
) ra8_test_output_status_t {
    if (min_digits == 0 or min_digits > k_ra8_test_output_hex_cap) {
        return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
    }
    const digits = if (uppercase) "0123456789ABCDEF" else "0123456789abcdef";
    var reversed: [k_ra8_test_output_hex_cap]u8 = undefined;
    var count: usize = 0;
    var remaining = value;
    while (true) {
        reversed[count] = digits[@intCast(remaining % k_ra8_test_output_hex_base)];
        remaining /= k_ra8_test_output_hex_base;
        count += 1;
        if (remaining == 0) break;
    }
    while (count < min_digits) : (count += 1) {
        reversed[count] = '0';
    }
    var rendered: [k_ra8_test_output_hex_cap]u8 = undefined;
    for (0..count) |index| {
        rendered[index] = reversed[count - 1 - index];
    }
    return internal_test_output_write_all(output, &rendered, count);
}

pub fn internal_test_output_fixed2(
    output: ?*ra8_test_output_t,
    hundredths: u64,
) ra8_test_output_status_t {
    var status = internal_test_output_u64(output, hundredths / k_ra8_test_output_fixed_scale);
    if (status == k_ra8_test_output_ok) {
        const dot = ".";
        status = internal_test_output_write_all(output, dot.ptr, 1);
    }
    if (status == k_ra8_test_output_ok) {
        const fraction = [_]u8{
            @intCast('0' + ((hundredths / k_ra8_test_output_dec_base) % k_ra8_test_output_dec_base)),
            @intCast('0' + (hundredths % k_ra8_test_output_dec_base)),
        };
        status = internal_test_output_write_all(output, &fraction, fraction.len);
    }
    return status;
}

// ---- tests/bench/inc/ra8_bench.h -------------------------------------------
pub const ra8_bench_limits_t = u32;
pub const k_ra8_bench_min_iters: ra8_bench_limits_t = 3;
pub const k_ra8_bench_max_iters: ra8_bench_limits_t = 10_000_000;
pub const k_ra8_bench_calibrate_n: ra8_bench_limits_t = 1;
pub const k_ra8_bench_min_us: ra8_bench_limits_t = 100_000;
pub const k_ra8_bench_ns_per_us: ra8_bench_limits_t = 1_000;
pub const k_ra8_bench_ns_per_s: ra8_bench_limits_t = 1_000_000_000;
pub const k_ra8_bench_fixed_scale: ra8_bench_limits_t = 100;
pub const k_ra8_bench_mbps_scale: ra8_bench_limits_t = 100_000;

pub fn internal_bench_now_ns() u64 {
    var ts: std.c.timespec = .{ .sec = 0, .nsec = 0 };
    _ = std.c.clock_gettime(std.c.CLOCK.MONOTONIC, &ts);
    const sec: u64 = @bitCast(@as(i64, ts.sec));
    const nsec: u64 = @bitCast(@as(i64, ts.nsec));
    return (sec *% @as(u64, k_ra8_bench_ns_per_s)) +% nsec;
}

pub fn internal_bench_print_header(
    output: ?*ra8_test_output_t,
    exe_name: [*c]const u8,
) ra8_test_output_status_t {
    var status = internal_test_output_text(output, "# ra8_bench: ");
    if (status == k_ra8_test_output_ok) {
        status = internal_test_output_text(output, exe_name);
    }
    if (status == k_ra8_test_output_ok) {
        status = internal_test_output_text(output, "\nname,iterations,ns_per_op,MB_per_s\n");
    }
    return status;
}

pub fn internal_bench_scaled_ratio(numerator: u64, denominator: u64, scale: u64) u64 {
    if (denominator == 0) return 0;
    const wide_num: u128 = @as(u128, numerator) * @as(u128, scale);
    const wide_den: u128 = denominator;
    const quotient: u128 = wide_num / wide_den;
    const remainder: u128 = wide_num % wide_den;
    const rounded: u128 = if (remainder * 2 >= wide_den) quotient + 1 else quotient;
    if (rounded >= std.math.maxInt(u64)) return std.math.maxInt(u64);
    return @intCast(rounded);
}

pub fn internal_bench_report(
    output: ?*ra8_test_output_t,
    name: [*c]const u8,
    iters: u64,
    elapsed_ns: u64,
    bytes_per_iter: u64,
) ra8_test_output_status_t {
    const ns_per_op = internal_bench_scaled_ratio(elapsed_ns, iters, k_ra8_bench_fixed_scale);
    var mb_per_s: u64 = 0;
    if (bytes_per_iter > 0 and elapsed_ns > 0 and iters <= (std.math.maxInt(u64) / bytes_per_iter)) {
        mb_per_s = internal_bench_scaled_ratio(
            iters * bytes_per_iter,
            elapsed_ns,
            k_ra8_bench_mbps_scale,
        );
    }
    var status = internal_test_output_text(output, name);
    if (status == k_ra8_test_output_ok) status = internal_test_output_text(output, ",");
    if (status == k_ra8_test_output_ok) status = internal_test_output_u64(output, iters);
    if (status == k_ra8_test_output_ok) status = internal_test_output_text(output, ",");
    if (status == k_ra8_test_output_ok) status = internal_test_output_fixed2(output, ns_per_op);
    if (status == k_ra8_test_output_ok) status = internal_test_output_text(output, ",");
    if (status == k_ra8_test_output_ok) status = internal_test_output_fixed2(output, mb_per_s);
    if (status == k_ra8_test_output_ok) status = internal_test_output_text(output, "\n");
    return status;
}

// ---- tests/fixtures/inc/eth_frame_fixture.h --------------------------------
pub const eff_layout_t = u8;
pub const k_eff_mac_bytes: eff_layout_t = 6;
pub const k_eff_hdr_bytes: eff_layout_t = 14;
pub const k_eff_etype_off_high: eff_layout_t = 12;
pub const k_eff_etype_off_low: eff_layout_t = 13;
pub const k_eff_byte_shift: eff_layout_t = 8;

pub fn eff_parse_eth_header(
    frame: [*c]const u8,
    frame_len: u32,
    out_dst: [*c]u8,
    out_src: [*c]u8,
    out_etype: ?*u16,
) ra8_err_t {
    if (frame == null or out_dst == null or out_src == null or out_etype == null) {
        return k_ra8_err_null_ptr;
    }
    if (frame_len < k_eff_hdr_bytes) {
        return k_ra8_err_invalid_arg;
    }
    for (0..k_eff_mac_bytes) |i| {
        out_dst[i] = frame[i];
        out_src[i] = frame[k_eff_mac_bytes + i];
    }
    out_etype.?.* = (@as(u16, frame[k_eff_etype_off_high]) << k_eff_byte_shift) |
        @as(u16, frame[k_eff_etype_off_low]);
    return k_ra8_ok;
}

// ---- libs/ra8_hal/inc/ra8_crc.h & libs/ra8_soc/inc/ra8_crc_regs.h ---------------
pub const ra8_crc_poly_t = u8;
pub const k_ra8_crc_poly_none: ra8_crc_poly_t = 0;
pub const k_ra8_crc_poly_8: ra8_crc_poly_t = 1;
pub const k_ra8_crc_poly_16: ra8_crc_poly_t = 2;
pub const k_ra8_crc_poly_16_ccitt: ra8_crc_poly_t = 3;
pub const k_ra8_crc_poly_32_ieee802_3: ra8_crc_poly_t = 4;
pub const k_ra8_crc_poly_32c_rev: ra8_crc_poly_t = 5;

pub extern fn ra8_crc_init(poly: ra8_crc_poly_t) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_compute(data: [*c]const u8, len: u32, out_crc: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_reset() callconv(.c) void;

// ---- libs/fw_gfx/inc/fw_gfx.h & fw_gfx_font.h ------------------------------
pub const fw_gfx_format_t = u8;
pub const k_ra8_gfx_format_rgb565: fw_gfx_format_t = 2;
pub const k_ra8_gfx_format_rgb888: fw_gfx_format_t = 3;
pub const k_ra8_gfx_format_argb8888: fw_gfx_format_t = 4;

pub const fw_gfx_font_t = extern struct {
    glyph_data: [*c]const u8 = null,
    glyph_width: u8 = 0,
    glyph_height: u8 = 0,
    bytes_per_glyph: u8 = 0,
    first_codepoint: u8 = 0,
    last_codepoint: u8 = 0,
};

pub extern const fw_gfx_font_8x16: fw_gfx_font_t;

pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: fw_gfx_format_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_text_out(
    x: i32,
    y: i32,
    str: [*c]const u8,
    font: ?*const fw_gfx_font_t,
    fg_color: u32,
    bg_color: u32,
) callconv(.c) ra8_err_t;

// ---- libs/fw_jpeg/inc/fw_jpeg_sw.h -----------------------------------------
pub extern fn fw_jpeg_sw_get_dimensions(
    jpeg_buf: [*c]const u8,
    jpeg_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) ra8_err_t;
pub extern fn fw_jpeg_sw_decode(
    jpeg_buf: [*c]const u8,
    jpeg_len: u32,
    out_buf: [*c]u8,
    out_buf_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) ra8_err_t;
pub extern fn fw_jpeg_sw_encode(
    rgb_buf: [*c]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: [*c]u8,
    out_buf_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t;

// ---- libs/fw_modem_at/inc/fw_modem_at.h ------------------------------------
pub const fw_modem_at_io_t = extern struct {
    tx_byte: ?*const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) ra8_err_t = null,
    rx_byte: ?*const fn (ctx: ?*anyopaque, out_byte: ?*u8) callconv(.c) ra8_err_t = null,
    now_ms: ?*const fn (ctx: ?*anyopaque) callconv(.c) u32 = null,
    ctx: ?*anyopaque = null,
};

pub const fw_modem_at_cfg_t = extern struct {
    io: fw_modem_at_io_t = .{},
    line_buf: [*c]u8 = null,
    line_buf_len: u16 = 0,
    default_timeout_ms: u16 = 0,
};

pub extern fn fw_modem_at_init(cfg: ?*const fw_modem_at_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_modem_at_send_cmd(
    cmd: [*c]const u8,
    expected_response: [*c]const u8,
    timeout_ms: u16,
) callconv(.c) ra8_err_t;

// ---- libs/ra8_hal/inc/ra8_usb_device.h & libs/ra8_usb_pal/inc/ra8_usb_pal.h
pub const ra8_usb_speed_t = u8;
pub const k_ra8_usb_speed_fs: ra8_usb_speed_t = 0;
pub const k_ra8_usb_speed_hs: ra8_usb_speed_t = 1;

pub const ra8_usb_pal_ep_dir_t = u8;
pub const k_ra8_usb_pal_ep_dir_out: ra8_usb_pal_ep_dir_t = 0;
pub const k_ra8_usb_pal_ep_dir_in: ra8_usb_pal_ep_dir_t = 1;

pub const ra8_usb_pal_ep_type_t = u8;
pub const k_ra8_usb_pal_ep_type_control: ra8_usb_pal_ep_type_t = 0;
pub const k_ra8_usb_pal_ep_type_iso: ra8_usb_pal_ep_type_t = 1;
pub const k_ra8_usb_pal_ep_type_bulk: ra8_usb_pal_ep_type_t = 2;
pub const k_ra8_usb_pal_ep_type_intr: ra8_usb_pal_ep_type_t = 3;

pub extern fn ra8_usb_pal_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_attach(attached: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_open(
    ep_addr: u8,
    dir: ra8_usb_pal_ep_dir_t,
    ep_type: ra8_usb_pal_ep_type_t,
    max_packet: u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_pal_ep_recv(ep_addr: u8, out_buf: [*c]u8, inout_len: ?*u16) callconv(.c) ra8_err_t;

// ---- libs/fw_tls/inc/fw_tls.h ----------------------------------------------
pub const fw_tls_verify_mode_t = u8;
pub const k_ra8_tls_verify_default: fw_tls_verify_mode_t = 0;
pub const k_ra8_tls_verify_none: fw_tls_verify_mode_t = 1;
pub const k_ra8_tls_verify_optional: fw_tls_verify_mode_t = 2;
pub const k_ra8_tls_verify_required: fw_tls_verify_mode_t = 3;

pub const fw_tls_transport_send_fn = ?*const fn (
    ctx: ?*anyopaque,
    buf: [*c]const u8,
    len: usize,
    out_sent: ?*usize,
) callconv(.c) ra8_err_t;

pub const fw_tls_transport_recv_fn = ?*const fn (
    ctx: ?*anyopaque,
    buf: [*c]u8,
    len: usize,
    out_received: ?*usize,
) callconv(.c) ra8_err_t;

pub const fw_tls_transport_t = extern struct {
    send: fw_tls_transport_send_fn = null,
    recv: fw_tls_transport_recv_fn = null,
    ctx: ?*anyopaque = null,
};

pub const fw_tls_session_cfg_t = extern struct {
    transport: fw_tls_transport_t = .{},
    server_name: [*c]const u8 = null,
    verify_mode: fw_tls_verify_mode_t = 0,
    ca_pem: [*c]const u8 = null,
    ca_pem_len: usize = 0,
};

pub const fw_tls_session_handle = opaque {};
pub const fw_tls_session_t = ?*fw_tls_session_handle;

pub extern fn fw_tls_global_init() callconv(.c) ra8_err_t;
pub extern fn fw_tls_session_open(
    out_session: ?*fw_tls_session_t,
    cfg: ?*const fw_tls_session_cfg_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_tls_session_close(session: fw_tls_session_t) callconv(.c) ra8_err_t;
pub extern fn fw_tls_handshake(session: fw_tls_session_t) callconv(.c) ra8_err_t;
pub extern fn fw_tls_send(
    session: fw_tls_session_t,
    buf: [*c]const u8,
    len: usize,
    out_sent: ?*usize,
) callconv(.c) ra8_err_t;
pub extern fn fw_tls_recv(
    session: fw_tls_session_t,
    buf: [*c]u8,
    len: usize,
    out_received: ?*usize,
) callconv(.c) ra8_err_t;

// ---- libs/ra8_hal/inc/ra8_canfd.h ------------------------------------------
pub const k_ra8_canfd_data_bytes_max: u8 = 64;

pub const ra8_canfd_frame_t = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: ?*ra8_canfd_frame_t) callconv(.c) ra8_err_t;

// ---- libs/fw_fs/inc/fw_fs.h & ra8_fs_types.h -------------------------------
pub const ra8_fs_backend_t = extern struct {
    read_block: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) ra8_err_t = null,
    write_block: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) ra8_err_t = null,
    get_capacity: ?*const fn (ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) ra8_err_t = null,
    erase_blocks: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u64) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fs_mount_t = opaque {};

pub extern fn ra8_fs_mount(
    backend: ?*const ra8_fs_backend_t,
    out_handle: ?*?*ra8_fs_mount_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unmount(handle: ?*ra8_fs_mount_t) callconv(.c) ra8_err_t;

// ---- fw_imgdec_scratch.h, ra8_img_arena.h, stb_image.h, fw_webp.h ----------
pub const fw_imgdec_scratch_t = extern struct {
    base: [*c]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub const ra8_img_arena_t = fw_imgdec_scratch_t;
pub const ra8_webp_arena_t = fw_imgdec_scratch_t;

pub extern fn ra8_img_arena_bind(arena: ?*ra8_img_arena_t) callconv(.c) void;
pub extern fn ra8_img_arena_unbind() callconv(.c) void;

pub extern fn stbi_info_from_memory(
    buffer: [*c]const u8,
    len: c_int,
    x: ?*c_int,
    y: ?*c_int,
    comp: ?*c_int,
) callconv(.c) c_int;
pub extern fn stbi_load_from_memory(
    buffer: [*c]const u8,
    len: c_int,
    x: ?*c_int,
    y: ?*c_int,
    channels_in_file: ?*c_int,
    desired_channels: c_int,
) callconv(.c) [*c]u8;
pub extern fn stbi_image_free(retval_from_stbi_load: ?*anyopaque) callconv(.c) void;

pub extern fn fw_webp_get_info(
    data: [*c]const u8,
    size: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_webp_decode_rgba(
    data: [*c]const u8,
    size: usize,
    arena: ?*ra8_webp_arena_t,
    out_rgba: [*c]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) ra8_err_t;

// ---- ra8_stbtt_guard.h & stb_truetype.h ------------------------------------
pub const stbtt__buf = extern struct {
    data: [*c]u8 = null,
    cursor: c_int = 0,
    size: c_int = 0,
};

pub const stbtt_fontinfo = extern struct {
    userdata: ?*anyopaque = null,
    data: [*c]u8 = null,
    fontstart: c_int = 0,
    data_size: c_int = 0,
    numGlyphs: c_int = 0,
    loca: c_int = 0,
    head: c_int = 0,
    glyf: c_int = 0,
    hhea: c_int = 0,
    hmtx: c_int = 0,
    kern: c_int = 0,
    gpos: c_int = 0,
    svg: c_int = 0,
    index_map: c_int = 0,
    indexToLocFormat: c_int = 0,
    cff: stbtt__buf = .{},
    charstrings: stbtt__buf = .{},
    gsubrs: stbtt__buf = .{},
    subrs: stbtt__buf = .{},
    fontdicts: stbtt__buf = .{},
    fdselect: stbtt__buf = .{},
};

pub extern fn ra8_stbtt_sfnt_dir_in_bounds(
    data: [*c]const u8,
    len: usize,
    fontstart: u32,
) callconv(.c) bool;
pub extern fn stbtt_GetFontOffsetForIndex(data: [*c]const u8, index: c_int) callconv(.c) c_int;
pub extern fn stbtt_InitFont(
    info: ?*stbtt_fontinfo,
    data: [*c]const u8,
    data_size: c_int,
    offset: c_int,
) callconv(.c) c_int;
pub extern fn stbtt_ScaleForPixelHeight(info: ?*const stbtt_fontinfo, pixels: f32) callconv(.c) f32;
pub extern fn stbtt_GetCodepointBitmapBox(
    font: ?*const stbtt_fontinfo,
    codepoint: c_int,
    scale_x: f32,
    scale_y: f32,
    ix0: ?*c_int,
    iy0: ?*c_int,
    ix1: ?*c_int,
    iy1: ?*c_int,
) callconv(.c) void;
pub extern fn stbtt_MakeCodepointBitmap(
    info: ?*const stbtt_fontinfo,
    output: [*c]u8,
    out_w: c_int,
    out_h: c_int,
    out_stride: c_int,
    scale_x: f32,
    scale_y: f32,
    codepoint: c_int,
) callconv(.c) void;

// ---- apps/shared_libs/fw_comic/inc/fw_rar.h & fw_rar5.h --------------------
pub const fw_rar_read_fn = ?*const fn (
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: usize,
) callconv(.c) usize;

pub const fw_rar_version_t = u8;
pub const k_ra8_rar_ver_none: fw_rar_version_t = 0;
pub const k_ra8_rar_ver_4: fw_rar_version_t = 4;
pub const k_ra8_rar_ver_5: fw_rar_version_t = 5;

pub const fw_rar_t = extern struct {
    read: fw_rar_read_fn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    first_off: u64 = 0,
    version: fw_rar_version_t = 0,
};

pub const fw_rar_entry_t = extern struct {
    data_off: u64 = 0,
    pack_size: u64 = 0,
    unp_size: u64 = 0,
    next_off: u64 = 0,
    name_len: u16 = 0,
    method: u8 = 0,
    is_file: u8 = 0,
    is_dir: u8 = 0,
};

pub const k_ra8_rar5_nc: u16 = 306;
pub const k_ra8_rar5_max_filters: u16 = 16;
pub const k_ra8_rar5_refill_bytes: u16 = 512;
pub const k_ra8_rar5_delta_scratch: u16 = 512;
pub const k_ra8_rar5_old_dist: u16 = 4;

pub const fw_rar5_dtab_t = extern struct {
    len: [16]u32 = @splat(0),
    pos: [16]u32 = @splat(0),
    num: [k_ra8_rar5_nc]u16 = @splat(0),
    max: u16 = 0,
};

pub const fw_rar5_filter_t = extern struct {
    start: u64 = 0,
    len: u32 = 0,
    type: u8 = 0,
    channels: u8 = 0,
};

pub const fw_rar5_state_t = extern struct {
    bd: fw_rar5_dtab_t = .{},
    ld: fw_rar5_dtab_t = .{},
    dd: fw_rar5_dtab_t = .{},
    ldd: fw_rar5_dtab_t = .{},
    rd: fw_rar5_dtab_t = .{},
    rar: ?*const fw_rar_t = null,
    base: u64 = 0,
    packlen: u64 = 0,
    fetched: u64 = 0,
    consumed: u64 = 0,
    acc: u64 = 0,
    nbits: u32 = 0,
    refill: [k_ra8_rar5_refill_bytes]u8 = @splat(0),
    refill_len: u32 = 0,
    refill_pos: u32 = 0,
    overrun: bool = false,
    old_dist: [k_ra8_rar5_old_dist]u64 = @splat(0),
    last_length: u32 = 0,
    tables_ready: bool = false,
    filters: [k_ra8_rar5_max_filters]fw_rar5_filter_t = @splat(.{}),
    filter_count: u16 = 0,
    delta: [k_ra8_rar5_delta_scratch]u8 = @splat(0),
};

pub extern fn fw_rar_open(
    rar: ?*fw_rar_t,
    read: fw_rar_read_fn,
    ctx: ?*anyopaque,
    size: u64,
) callconv(.c) ra8_err_t;
pub extern fn fw_rar_next(
    rar: ?*const fw_rar_t,
    off: u64,
    name_buf: [*c]u8,
    name_cap: u16,
    out: ?*fw_rar_entry_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_rar_extract(
    rar: ?*const fw_rar_t,
    ent: ?*const fw_rar_entry_t,
    buf: [*c]u8,
    cap: usize,
    st: ?*fw_rar5_state_t,
    got: ?*usize,
) callconv(.c) ra8_err_t;

// ---- libs/fw_core/inc/ra8_decomp_limits.h ----------------------------------
pub const ra8_decomp_limits_t = extern struct {
    max_output_bytes: u64 = 0,
    max_ratio: u32 = 0,
    ratio_grace_bytes: u32 = 0,
    max_entries: u32 = 0,
    max_iterations: u32 = 0,
    max_depth: u8 = 0,
};

pub const ra8_decomp_budget_t = extern struct {
    limits: ra8_decomp_limits_t = .{},
    out_bytes: u64 = 0,
    in_bytes: u64 = 0,
    entries: u32 = 0,
    iters: u32 = 0,
    depth: u8 = 0,
};

pub extern fn ra8_decomp_budget_init(
    b: ?*ra8_decomp_budget_t,
    limits: ?*const ra8_decomp_limits_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_charge_output(
    b: ?*ra8_decomp_budget_t,
    in_total: u64,
    out_delta: u64,
) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_charge_entry(b: ?*ra8_decomp_budget_t) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_charge_iter(b: ?*ra8_decomp_budget_t) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_enter(b: ?*ra8_decomp_budget_t) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_leave(b: ?*ra8_decomp_budget_t) callconv(.c) void;
pub extern fn ra8_decomp_check_declared(
    limits: ?*const ra8_decomp_limits_t,
    comp_size: u64,
    out_size: u64,
) callconv(.c) ra8_err_t;

// ---- libs/fw_c6link/inc/fw_c6link.h & fw_c6link_internal.h -----------------
pub const k_ra8_c6link_frame_bytes: u16 = 1600;
pub const k_ra8_c6link_header_bytes: u16 = 12;
pub const k_ra8_c6link_max_payload: u16 = 1588;
pub const k_ra8_c6link_mac_bytes: u16 = 6;
pub const k_ra8_c6link_ssid_max: u16 = 32;
pub const k_ra8_c6link_dma_align: u16 = 64;
pub const k_ra8_c6link_arena_min: u16 = 2048;

pub const fw_c6link_transport_t = extern struct {
    transfer: ?*const fn (ctx: ?*anyopaque, tx: [*c]const u8, rx: [*c]u8, len: u16) callconv(.c) ra8_err_t = null,
    handshake_active: ?*const fn (ctx: ?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (ctx: ?*anyopaque, ms: u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const fw_c6link_mac_t = extern struct {
    octet: [k_ra8_c6link_mac_bytes]u8 = @splat(0),
};

pub const fw_c6link_event_kind_t = u8;

pub const fw_c6link_event_t = extern struct {
    kind: fw_c6link_event_kind_t = 0,
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    reason: u16 = 0,
    wifi_event_id: i32 = 0,
    reset_reason: u32 = 0,
    bssid: fw_c6link_mac_t = .{},
    ssid: [k_ra8_c6link_ssid_max + 1]u8 = @splat(0),
};

pub const fw_c6link_fault_t = extern struct {
    rpc_id: u32 = 0,
    resp: i32 = 0,
};

pub const fw_c6link_stats_t = extern struct {
    transfers: u16 = 0,
    data: u16 = 0,
    idle: u16 = 0,
    bad_checksum: u16 = 0,
    malformed: u16 = 0,
    rpc_in: u16 = 0,
    events: u16 = 0,
    eth_in: u16 = 0,
    undecodable: u16 = 0,
    unrouted: u16 = 0,
    hs_timeouts: u16 = 0,
};

pub const fw_c6link_event_cb_t = ?*const fn (ctx: ?*anyopaque, ev: ?*const fw_c6link_event_t) callconv(.c) void;
pub const fw_c6link_rx_cb_t = ?*const fn (ctx: ?*anyopaque, frame: [*c]const u8, len: u16) callconv(.c) void;
pub const fw_c6link_take_fn_t = ?*const fn (ctx: ?*anyopaque, msg: ?*const anyopaque) callconv(.c) ra8_err_t;

pub const fw_c6link_wait_t = extern struct {
    uid: u32 = 0,
    resp_id: u32 = 0,
    take: fw_c6link_take_fn_t = null,
    take_ctx: ?*anyopaque = null,
    result: ra8_err_t = 0,
    armed: bool = false,
    satisfied: bool = false,
};

pub const fw_c6link_t = extern struct {
    transport: fw_c6link_transport_t = .{},
    event_cb: fw_c6link_event_cb_t = null,
    rx_cb: fw_c6link_rx_cb_t = null,
    cb_ctx: ?*anyopaque = null,
    arena: [*c]u8 = null,
    arena_bytes: u32 = 0,
    arena_used: u32 = 0,
    arena_last: u32 = 0,
    next_uid: u32 = 0,
    wait: fw_c6link_wait_t = .{},
    fault: fw_c6link_fault_t = .{},
    stats: ?*fw_c6link_stats_t = null,
    tx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    rx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    hci_rx_cb: fw_c6link_rx_cb_t = null,
    hci_ctx: ?*anyopaque = null,
    tx_len: u16 = 0,
    tx_if: u8 = 0,
    tx_pkt_type: u8 = 0,
    open: bool = false,
    boot_seen: bool = false,
    scan_done: bool = false,
};

pub const ProtobufCMessageDescriptor = opaque {};
pub const ProtobufCMessageUnknownField = opaque {};

pub const ProtobufCMessage = extern struct {
    descriptor: ?*const ProtobufCMessageDescriptor = null,
    n_unknown_fields: c_uint = 0,
    unknown_fields: ?*ProtobufCMessageUnknownField = null,
};

pub const Rpc = extern struct {
    base: ProtobufCMessage = .{},
    msg_type: c_uint = 0,
    msg_id: c_uint = 0,
    uid: u32 = 0,
    payload_case: c_uint = 0,
    payload: ?*anyopaque = null,
};

pub extern fn priv_c6link_tlv_open(
    out: [*c]u8,
    cap: u16,
    proto_len: u16,
    body_at: ?*u16,
) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_rpc_consume(
    link: ?*fw_c6link_t,
    payload: [*c]const u8,
    len: u16,
) callconv(.c) bool;
