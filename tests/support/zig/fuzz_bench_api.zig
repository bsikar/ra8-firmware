//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/fuzz/tests/*.zig` and
//! `tests/bench/{src,tests}/*.zig`. Replaces `translate_c` over the fuzz and
//! benchmark C headers with verified C-ABI bindings backed by
//! `host_common_api` and pure-Zig ports of the inline header helpers
//! (`ra8_test_output.h`, `ra8_bench.h`, `eth_frame_fixture.h`).

const std = @import("std");
const common = @import("host_common_api");

// ---- Re-exports from host_common_api --------------------------------------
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
pub const Ra8TestOutputLimit = usize;
pub const k_ra8_test_output_text_cap: Ra8TestOutputLimit = 65535;
pub const k_ra8_test_output_dec_cap: Ra8TestOutputLimit = 20;
pub const k_ra8_test_output_hex_cap: Ra8TestOutputLimit = 16;
pub const k_ra8_test_output_dec_base: Ra8TestOutputLimit = 10;
pub const k_ra8_test_output_hex_base: Ra8TestOutputLimit = 16;
pub const k_ra8_test_output_fixed_scale: Ra8TestOutputLimit = 100;

pub const Ra8TestOutputStatus = u8;
pub const k_ra8_test_output_ok: Ra8TestOutputStatus = 0;
pub const k_ra8_test_output_invalid: Ra8TestOutputStatus = 1;
pub const k_ra8_test_output_short: Ra8TestOutputStatus = 2;
pub const k_ra8_test_output_error: Ra8TestOutputStatus = 3;

pub const Ra8TestOutputResult = extern struct {
    status: Ra8TestOutputStatus = 0,
    accepted: usize = 0,
    os_error: c_int = 0,
};

pub const Ra8TestOutputWriteFn = ?*const fn (
    context: ?*anyopaque,
    bytes: ?[*]const u8,
    length: usize,
) callconv(.c) Ra8TestOutputResult;

pub const Ra8TestOutput = extern struct {
    write: Ra8TestOutputWriteFn = null,
    context: ?*anyopaque = null,
    status: Ra8TestOutputStatus = 0,
    os_error: c_int = 0,
};

pub const Ra8TestOutputFd = extern struct {
    descriptor: c_int = 0,
};

pub fn internal_test_output_init(
    output: ?*Ra8TestOutput,
    write: Ra8TestOutputWriteFn,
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
    bytes: ?[*]const u8,
    length: usize,
) callconv(.c) Ra8TestOutputResult {
    var result: Ra8TestOutputResult = .{};
    if (context == null or (bytes == null and length != 0)) {
        result.status = k_ra8_test_output_invalid;
        return result;
    }
    const state: *const Ra8TestOutputFd = @ptrCast(@alignCast(context.?));
    if (state.descriptor < 0) {
        result.status = k_ra8_test_output_invalid;
        return result;
    }
    if (length == 0) {
        result.status = k_ra8_test_output_ok;
        return result;
    }
    var rc: usize = 0;
    var err_code: std.os.linux.E = .SUCCESS;
    while (true) {
        rc = std.os.linux.write(state.descriptor, @ptrCast(bytes), length);
        err_code = std.os.linux.errno(rc);
        if (err_code != .INTR) {
            break;
        }
    }
    if (err_code != .SUCCESS) {
        result.status = k_ra8_test_output_error;
        result.os_error = @intCast(@backingInt(err_code));
        return result;
    }
    if (rc == 0) {
        result.status = k_ra8_test_output_short;
        return result;
    }
    result.status = k_ra8_test_output_ok;
    result.accepted = rc;
    return result;
}

pub fn internal_test_output_fd_init(
    output: ?*Ra8TestOutput,
    state: ?*Ra8TestOutputFd,
    descriptor: c_int,
) bool {
    if (output == null or state == null or descriptor < 0) return false;
    state.?.descriptor = descriptor;
    return internal_test_output_init(output, internal_test_output_fd_write, state);
}

pub fn internal_test_output_latch(
    output: ?*Ra8TestOutput,
    status: Ra8TestOutputStatus,
    os_error: c_int,
) Ra8TestOutputStatus {
    const out = output orelse return k_ra8_test_output_invalid;
    if (out.status == k_ra8_test_output_ok and status != k_ra8_test_output_ok) {
        out.status = status;
        out.os_error = os_error;
    }
    return out.status;
}

pub fn internal_test_output_write_all(
    output: ?*Ra8TestOutput,
    bytes: ?[*]const u8,
    length: usize,
) Ra8TestOutputStatus {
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
        const result = write_fn(out.context, bytes.? + offset, remaining);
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
    output: ?*Ra8TestOutput,
    text_opt: ?[]const u8,
) Ra8TestOutputStatus {
    const text = text_opt orelse {
        return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
    };
    if (text.len >= k_ra8_test_output_text_cap) {
        return internal_test_output_latch(output, k_ra8_test_output_invalid, 0);
    }
    return internal_test_output_write_all(output, text.ptr, text.len);
}

pub fn internal_test_output_fd_text(descriptor: c_int, text: ?[]const u8) Ra8TestOutputStatus {
    var output: Ra8TestOutput = .{};
    var state: Ra8TestOutputFd = .{};
    if (!internal_test_output_fd_init(&output, &state, descriptor)) {
        return k_ra8_test_output_invalid;
    }
    return internal_test_output_text(&output, text);
}

pub fn internal_test_output_u64(
    output: ?*Ra8TestOutput,
    value: u64,
) Ra8TestOutputStatus {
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
    output: ?*Ra8TestOutput,
    value: i64,
) Ra8TestOutputStatus {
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
    output: ?*Ra8TestOutput,
    value: u64,
    min_digits: u8,
    uppercase: bool,
) Ra8TestOutputStatus {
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
    output: ?*Ra8TestOutput,
    hundredths: u64,
) Ra8TestOutputStatus {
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
pub const Ra8BenchLimits = u32;
pub const k_ra8_bench_min_iters: Ra8BenchLimits = 3;
pub const k_ra8_bench_max_iters: Ra8BenchLimits = 10_000_000;
pub const k_ra8_bench_calibrate_n: Ra8BenchLimits = 1;
pub const k_ra8_bench_min_us: Ra8BenchLimits = 100_000;
pub const k_ra8_bench_ns_per_us: Ra8BenchLimits = 1_000;
pub const k_ra8_bench_ns_per_s: Ra8BenchLimits = 1_000_000_000;
pub const k_ra8_bench_fixed_scale: Ra8BenchLimits = 100;
pub const k_ra8_bench_mbps_scale: Ra8BenchLimits = 100_000;

pub fn internal_bench_now_ns() u64 {
    var ts: std.os.linux.timespec = .{ .sec = 0, .nsec = 0 };
    _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
    const sec: u64 = @bitCast(@as(i64, ts.sec));
    const nsec: u64 = @bitCast(@as(i64, ts.nsec));
    return (sec *% @as(u64, k_ra8_bench_ns_per_s)) +% nsec;
}

pub fn internal_bench_print_header(
    output: ?*Ra8TestOutput,
    exe_name: ?[]const u8,
) Ra8TestOutputStatus {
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
    output: ?*Ra8TestOutput,
    name: ?[]const u8,
    iters: u64,
    elapsed_ns: u64,
    bytes_per_iter: u64,
) Ra8TestOutputStatus {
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
pub const EffLayout = u8;
pub const k_eff_mac_bytes: EffLayout = 6;
pub const k_eff_hdr_bytes: EffLayout = 14;
pub const k_eff_etype_off_high: EffLayout = 12;
pub const k_eff_etype_off_low: EffLayout = 13;
pub const k_eff_byte_shift: EffLayout = 8;

pub fn eff_parse_eth_header(
    frame: ?[*]const u8,
    frame_len: u32,
    out_dst: ?[*]u8,
    out_src: ?[*]u8,
    out_etype: ?*u16,
) Ra8Err {
    const f = frame orelse return k_ra8_err_null_ptr;
    const dst = out_dst orelse return k_ra8_err_null_ptr;
    const src = out_src orelse return k_ra8_err_null_ptr;
    const etype = out_etype orelse return k_ra8_err_null_ptr;
    if (frame_len < k_eff_hdr_bytes) {
        return k_ra8_err_invalid_arg;
    }
    for (0..k_eff_mac_bytes) |i| {
        dst[i] = f[i];
        src[i] = f[k_eff_mac_bytes + i];
    }
    etype.* = (@as(u16, f[k_eff_etype_off_high]) << k_eff_byte_shift) |
        @as(u16, f[k_eff_etype_off_low]);
    return k_ra8_ok;
}

// ---- libs/hal/ra8_hal/src/crc.zig & libs/hal/ra8_hal/src/regs/crc.zig ---------------
pub const Ra8CrcPoly = u8;
pub const k_ra8_crc_poly_none: Ra8CrcPoly = 0;
pub const k_ra8_crc_poly_8: Ra8CrcPoly = 1;
pub const k_ra8_crc_poly_16: Ra8CrcPoly = 2;
pub const k_ra8_crc_poly_16_ccitt: Ra8CrcPoly = 3;
pub const k_ra8_crc_poly_32_ieee802_3: Ra8CrcPoly = 4;
pub const k_ra8_crc_poly_32c_rev: Ra8CrcPoly = 5;

pub extern fn ra8_crc_init(poly: Ra8CrcPoly) callconv(.c) Ra8Err;
pub extern fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_crc_reset() callconv(.c) void;

// ---- libs/os/fw_gfx/inc/fw_gfx.h & fw_gfx_font.h ------------------------------
pub const FwGfxFormat = u8;
pub const k_ra8_gfx_format_rgb565: FwGfxFormat = 2;
pub const k_ra8_gfx_format_rgb888: FwGfxFormat = 3;
pub const k_ra8_gfx_format_argb8888: FwGfxFormat = 4;

pub const FwGfxFont = extern struct {
    glyph_data: ?[*]const u8 = null,
    glyph_width: u8 = 0,
    glyph_height: u8 = 0,
    bytes_per_glyph: u8 = 0,
    first_codepoint: u8 = 0,
    last_codepoint: u8 = 0,
};

const fw_gfx = @import("fw_gfx");
pub const fw_gfx_font_8x16: FwGfxFont = .{
    .glyph_data = fw_gfx.font.font_8x16.glyph_data,
    .glyph_width = fw_gfx.font.font_8x16.glyph_width,
    .glyph_height = fw_gfx.font.font_8x16.glyph_height,
    .bytes_per_glyph = fw_gfx.font.font_8x16.bytes_per_glyph,
    .first_codepoint = fw_gfx.font.font_8x16.first_codepoint,
    .last_codepoint = fw_gfx.font.font_8x16.last_codepoint,
};
pub fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: FwGfxFormat) Ra8Err {
    return fw_gfx.abi.fw_gfx_init(fb, width, height, format);
}
pub fn fw_gfx_clear(color: u32) Ra8Err {
    return fw_gfx.abi.fw_gfx_clear(color);
}
pub fn fw_gfx_text_out(
    x: i32,
    y: i32,
    str: ?[*:0]const u8,
    font: ?*const FwGfxFont,
    fg_color: u32,
    bg_color: u32,
) Ra8Err {
    return fw_gfx.abi.fw_gfx_text_out(x, y, str, if (font) |ptr| @ptrCast(ptr) else null, fg_color, bg_color);
}

// ---- libs/codecs/fw_jpeg/inc/fw_jpeg_sw.h -----------------------------------------
pub extern fn fw_jpeg_sw_get_dimensions(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn fw_jpeg_sw_decode(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn fw_jpeg_sw_encode(
    rgb_buf: ?[*]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_len: ?*u32,
) callconv(.c) Ra8Err;

// ---- libs/net/fw_modem_at/inc/fw_modem_at.h ------------------------------------
pub const FwModemAtIo = extern struct {
    tx_byte: ?*const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) Ra8Err = null,
    rx_byte: ?*const fn (ctx: ?*anyopaque, out_byte: ?*u8) callconv(.c) Ra8Err = null,
    now_ms: ?*const fn (ctx: ?*anyopaque) callconv(.c) u32 = null,
    ctx: ?*anyopaque = null,
};

pub const FwModemAtCfg = extern struct {
    io: FwModemAtIo = .{},
    line_buf: ?[*]u8 = null,
    line_buf_len: u16 = 0,
    default_timeout_ms: u16 = 0,
};

pub extern fn fw_modem_at_init(cfg: ?*const FwModemAtCfg) callconv(.c) Ra8Err;
pub extern fn fw_modem_at_send_cmd(
    cmd: ?[*:0]const u8,
    expected_response: ?[*:0]const u8,
    timeout_ms: u16,
) callconv(.c) Ra8Err;

// ---- libs/hal/ra8_hal/inc/ra8_usb_device.h & libs/drivers/ra8_usb_pal/inc/ra8_usb_pal.h
pub const Ra8UsbSpeed = u8;
pub const k_ra8_usb_speed_fs: Ra8UsbSpeed = 0;
pub const k_ra8_usb_speed_hs: Ra8UsbSpeed = 1;

pub const Ra8UsbPalEpDir = u8;
pub const k_ra8_usb_pal_ep_dir_out: Ra8UsbPalEpDir = 0;
pub const k_ra8_usb_pal_ep_dir_in: Ra8UsbPalEpDir = 1;

pub const Ra8UsbPalEpType = u8;
pub const k_ra8_usb_pal_ep_type_control: Ra8UsbPalEpType = 0;
pub const k_ra8_usb_pal_ep_type_iso: Ra8UsbPalEpType = 1;
pub const k_ra8_usb_pal_ep_type_bulk: Ra8UsbPalEpType = 2;
pub const k_ra8_usb_pal_ep_type_intr: Ra8UsbPalEpType = 3;

pub extern fn ra8_usb_pal_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_attach(attached: bool) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_open(
    ep_addr: u8,
    dir: Ra8UsbPalEpDir,
    ep_type: Ra8UsbPalEpType,
    max_packet: u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_usb_pal_ep_recv(ep_addr: u8, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) Ra8Err;

// ---- libs/security/fw_tls/inc/fw_tls.h ----------------------------------------------
pub const FwTlsVerifyMode = u8;
pub const k_ra8_tls_verify_default: FwTlsVerifyMode = 0;
pub const k_ra8_tls_verify_none: FwTlsVerifyMode = 1;
pub const k_ra8_tls_verify_optional: FwTlsVerifyMode = 2;
pub const k_ra8_tls_verify_required: FwTlsVerifyMode = 3;

pub const fw_tls_transport_send_fn = ?*const fn (
    ctx: ?*anyopaque,
    buf: ?[*]const u8,
    len: usize,
    out_sent: ?*usize,
) callconv(.c) Ra8Err;

pub const fw_tls_transport_recv_fn = ?*const fn (
    ctx: ?*anyopaque,
    buf: ?[*]u8,
    len: usize,
    out_received: ?*usize,
) callconv(.c) Ra8Err;

pub const FwTlsTransport = extern struct {
    send: fw_tls_transport_send_fn = null,
    recv: fw_tls_transport_recv_fn = null,
    ctx: ?*anyopaque = null,
};

pub const FwTlsSessionCfg = extern struct {
    transport: FwTlsTransport = .{},
    server_name: ?[*:0]const u8 = null,
    verify_mode: FwTlsVerifyMode = 0,
    ca_pem: ?[*]const u8 = null,
    ca_pem_len: usize = 0,
};

pub const fw_tls_session_handle = opaque {};
pub const FwTlsSession = ?*fw_tls_session_handle;

pub extern fn fw_tls_global_init() callconv(.c) Ra8Err;
pub extern fn fw_tls_session_open(
    out_session: ?*FwTlsSession,
    cfg: ?*const FwTlsSessionCfg,
) callconv(.c) Ra8Err;
pub extern fn fw_tls_session_close(session: FwTlsSession) callconv(.c) Ra8Err;
pub extern fn fw_tls_handshake(session: FwTlsSession) callconv(.c) Ra8Err;
pub extern fn fw_tls_send(
    session: FwTlsSession,
    buf: ?[*]const u8,
    len: usize,
    out_sent: ?*usize,
) callconv(.c) Ra8Err;
pub extern fn fw_tls_recv(
    session: FwTlsSession,
    buf: ?[*]u8,
    len: usize,
    out_received: ?*usize,
) callconv(.c) Ra8Err;

// ---- libs/hal/ra8_hal/inc/ra8_canfd.h ------------------------------------------
pub const k_ra8_canfd_data_bytes_max: u8 = 64;

pub const Ra8CanfdFrame = extern struct {
    id: u32 = 0,
    dlc: u8 = 0,
    is_extended: u8 = 0,
    is_fd: u8 = 0,
    is_brs: u8 = 0,
    data: [k_ra8_canfd_data_bytes_max]u8 = @splat(0),
};

pub extern fn ra8_canfd_init(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_canfd_receive(channel: u8, out_frame: ?*Ra8CanfdFrame) callconv(.c) Ra8Err;

// ---- libs/core/fw_fs/inc/fw_fs.h & ra8_fs_types.h -------------------------------
pub const Ra8FsBackend = extern struct {
    read_block: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) Ra8Err = null,
    write_block: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) Ra8Err = null,
    get_capacity: ?*const fn (ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) Ra8Err = null,
    erase_blocks: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u64) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsMount = opaque {};

pub extern fn ra8_fs_mount(
    backend: ?*const Ra8FsBackend,
    out_handle: ?*?*Ra8FsMount,
) callconv(.c) Ra8Err;
pub extern fn ra8_fs_unmount(handle: ?*Ra8FsMount) callconv(.c) Ra8Err;

// ---- fw_imgdec_scratch.h, ra8_img_arena.h, stb_image.h, fw_webp.h ----------
pub const FwImgdecScratch = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub const Ra8ImgArena = FwImgdecScratch;
pub const Ra8WebpArena = FwImgdecScratch;

pub extern fn ra8_img_arena_bind(arena: ?*Ra8ImgArena) callconv(.c) void;
pub extern fn ra8_img_arena_unbind() callconv(.c) void;

pub extern fn fw_webp_get_info(
    data: ?[*]const u8,
    size: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn fw_webp_decode_rgba(
    data: ?[*]const u8,
    size: usize,
    arena: ?*Ra8WebpArena,
    out_rgba: ?[*]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) Ra8Err;

// ---- ra8_stbtt_guard.h & stb_truetype.h ------------------------------------
pub const stbtt__buf = extern struct {
    data: ?[*]u8 = null,
    cursor: c_int = 0,
    size: c_int = 0,
};

pub const stbtt_fontinfo = extern struct {
    userdata: ?*anyopaque = null,
    data: ?[*]u8 = null,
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
    data: ?[*]const u8,
    len: usize,
    fontstart: u32,
) callconv(.c) bool;
pub extern fn fw_ttf_get_font_offset(data: ?[*]const u8, index: i32) callconv(.c) i32;
pub extern fn fw_ttf_init_font(
    info: ?*stbtt_fontinfo,
    data: ?[*]const u8,
    data_size: i32,
    offset: i32,
) callconv(.c) i32;
pub extern fn fw_ttf_scale_for_pixel_height(info: ?*const stbtt_fontinfo, pixels: f32) callconv(.c) f32;
pub extern fn fw_ttf_get_codepoint_bitmap_box(
    font: ?*const stbtt_fontinfo,
    codepoint: i32,
    scale_x: f32,
    scale_y: f32,
    ix0: ?*i32,
    iy0: ?*i32,
    ix1: ?*i32,
    iy1: ?*i32,
) callconv(.c) void;
pub extern fn fw_ttf_make_codepoint_bitmap(
    info: ?*const stbtt_fontinfo,
    output: ?[*]u8,
    out_w: i32,
    out_h: i32,
    out_stride: i32,
    scale_x: f32,
    scale_y: f32,
    codepoint: i32,
) callconv(.c) void;

// ---- apps/shared_libs/fw_comic/inc/fw_rar.h & fw_rar5.h --------------------
pub const fw_rar_read_fn = ?*const fn (
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: usize,
) callconv(.c) usize;

pub const FwRarVersion = u8;
pub const k_ra8_rar_ver_none: FwRarVersion = 0;
pub const k_ra8_rar_ver_4: FwRarVersion = 4;
pub const k_ra8_rar_ver_5: FwRarVersion = 5;

pub const FwRar = extern struct {
    read: fw_rar_read_fn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    first_off: u64 = 0,
    version: FwRarVersion = 0,
};

pub const FwRarEntry = extern struct {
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

pub const FwRar5Dtab = extern struct {
    len: [16]u32 = @splat(0),
    pos: [16]u32 = @splat(0),
    num: [k_ra8_rar5_nc]u16 = @splat(0),
    max: u16 = 0,
};

pub const FwRar5Filter = extern struct {
    start: u64 = 0,
    len: u32 = 0,
    type: u8 = 0,
    channels: u8 = 0,
};

pub const FwRar5State = extern struct {
    bd: FwRar5Dtab = .{},
    ld: FwRar5Dtab = .{},
    dd: FwRar5Dtab = .{},
    ldd: FwRar5Dtab = .{},
    rd: FwRar5Dtab = .{},
    rar: ?*const FwRar = null,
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
    filters: [k_ra8_rar5_max_filters]FwRar5Filter = @splat(.{}),
    filter_count: u16 = 0,
    delta: [k_ra8_rar5_delta_scratch]u8 = @splat(0),
};

// ---- libs/core/fw_core/inc/ra8_decomp_limits.h ----------------------------------
pub const Ra8DecompLimits = extern struct {
    max_output_bytes: u64 = 0,
    max_ratio: u32 = 0,
    ratio_grace_bytes: u32 = 0,
    max_entries: u32 = 0,
    max_iterations: u32 = 0,
    max_depth: u8 = 0,
};

pub const Ra8DecompBudget = extern struct {
    limits: Ra8DecompLimits = .{},
    out_bytes: u64 = 0,
    in_bytes: u64 = 0,
    entries: u32 = 0,
    iters: u32 = 0,
    depth: u8 = 0,
};

pub extern fn ra8_decomp_budget_init(
    b: ?*Ra8DecompBudget,
    limits: ?*const Ra8DecompLimits,
) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_charge_output(
    b: ?*Ra8DecompBudget,
    in_total: u64,
    out_delta: u64,
) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_charge_entry(b: ?*Ra8DecompBudget) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_charge_iter(b: ?*Ra8DecompBudget) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_enter(b: ?*Ra8DecompBudget) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_leave(b: ?*Ra8DecompBudget) callconv(.c) void;
pub extern fn ra8_decomp_check_declared(
    limits: ?*const Ra8DecompLimits,
    comp_size: u64,
    out_size: u64,
) callconv(.c) Ra8Err;

// ---- libs/net/fw_c6link/inc/fw_c6link.h & fw_c6link_internal.h -----------------
pub const k_ra8_c6link_frame_bytes: u16 = 1600;
pub const k_ra8_c6link_header_bytes: u16 = 12;
pub const k_ra8_c6link_max_payload: u16 = 1588;
pub const k_ra8_c6link_mac_bytes: u16 = 6;
pub const k_ra8_c6link_ssid_max: u16 = 32;
pub const k_ra8_c6link_dma_align: u16 = 64;
pub const k_ra8_c6link_arena_min: u16 = 2048;

pub const FwC6linkTransport = extern struct {
    transfer: ?*const fn (ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u16) callconv(.c) Ra8Err = null,
    handshake_active: ?*const fn (ctx: ?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (ctx: ?*anyopaque, ms: u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const FwC6linkMac = extern struct {
    octet: [k_ra8_c6link_mac_bytes]u8 = @splat(0),
};

pub const FwC6linkEventKind = u8;

pub const FwC6linkEvent = extern struct {
    kind: FwC6linkEventKind = 0,
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    reason: u16 = 0,
    wifi_event_id: i32 = 0,
    reset_reason: u32 = 0,
    bssid: FwC6linkMac = .{},
    ssid: [k_ra8_c6link_ssid_max + 1]u8 = @splat(0),
};

pub const FwC6linkFault = extern struct {
    rpc_id: u32 = 0,
    resp: i32 = 0,
};

pub const FwC6linkStats = extern struct {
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

pub const FwC6linkEventCb = ?*const fn (ctx: ?*anyopaque, ev: ?*const FwC6linkEvent) callconv(.c) void;
pub const FwC6linkRxCb = ?*const fn (ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void;
pub const FwC6linkTakeFn = ?*const fn (ctx: ?*anyopaque, msg: ?*const anyopaque) callconv(.c) Ra8Err;

pub const FwC6linkWait = extern struct {
    uid: u32 = 0,
    resp_id: u32 = 0,
    take: FwC6linkTakeFn = null,
    take_ctx: ?*anyopaque = null,
    result: Ra8Err = 0,
    armed: bool = false,
    satisfied: bool = false,
};

pub const FwC6link = extern struct {
    transport: FwC6linkTransport = .{},
    event_cb: FwC6linkEventCb = null,
    rx_cb: FwC6linkRxCb = null,
    cb_ctx: ?*anyopaque = null,
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    arena_used: u32 = 0,
    arena_last: u32 = 0,
    next_uid: u32 = 0,
    wait: FwC6linkWait = .{},
    fault: FwC6linkFault = .{},
    stats: ?*FwC6linkStats = null,
    tx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    rx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    hci_rx_cb: FwC6linkRxCb = null,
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
    out: ?[*]u8,
    cap: u16,
    proto_len: u16,
    body_at: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn priv_c6link_rpc_consume(
    link: ?*FwC6link,
    payload: ?[*]const u8,
    len: u16,
) callconv(.c) bool;
