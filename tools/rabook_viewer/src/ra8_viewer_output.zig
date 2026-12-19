//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed zero-allocation diagnostic writers for the host viewer.
//! Composes the viewer's exact messages from bounded stream primitives,
//! propagating the first short or failed write without varargs or hosted I/O.

const std = @import("std");
const abi = @import("viewer_api");

pub const panic = std.debug.no_panic;

fn internalPutText(output: ?*abi.ra8_io_stream_t, current: abi.ra8_err_t, text: ?[*:0]const u8) abi.ra8_err_t {
    return if (current == abi.k_ra8_ok) abi.ra8_io_stream_puts(output, text) else current;
}

fn internalPutU32(output: ?*abi.ra8_io_stream_t, current: abi.ra8_err_t, value: u32) abi.ra8_err_t {
    return if (current == abi.k_ra8_ok) abi.ra8_io_stream_put_u32(output, value) else current;
}

fn internalPutU64(output: ?*abi.ra8_io_stream_t, current: abi.ra8_err_t, value: u64) abi.ra8_err_t {
    return if (current == abi.k_ra8_ok) abi.ra8_io_stream_put_u64(output, value) else current;
}

fn internalPutHex(output: ?*abi.ra8_io_stream_t, current: abi.ra8_err_t, value: u32) abi.ra8_err_t {
    return if (current == abi.k_ra8_ok) abi.ra8_io_stream_put_hex(output, value, 1) else current;
}

pub export fn priv_viewer_output_usage(output: ?*abi.ra8_io_stream_t, executable: ?[*:0]const u8) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, "usage: ");
    err = internalPutText(output, err, executable);
    err = internalPutText(
        output,
        err,
        " <file.jof> [--headless]\n" ++
            "         [--dump-ppm PATH [--page N | --dump-tile N]]\n" ++
            "  window: resizable, fit-to-width, continuous scroll " ++
            "(wheel/trackpad/PageUp-Dn/Home/End)\n",
    );
    return err;
}

pub export fn priv_viewer_output_capacity(
    output: ?*abi.ra8_io_stream_t,
    subject: ?[*:0]const u8,
    required: usize,
    supplied: usize,
) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, subject);
    err = internalPutText(output, err, " workspace requires ");
    err = internalPutU64(output, err, @intCast(required));
    err = internalPutText(output, err, " bytes, supplied ");
    err = internalPutU64(output, err, @intCast(supplied));
    return internalPutText(output, err, " bytes\n");
}

pub export fn priv_viewer_output_index_error(
    output: ?*abi.ra8_io_stream_t,
    operation: ?[*:0]const u8,
    index: u32,
    error_code: abi.ra8_err_t,
) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, operation);
    err = internalPutU32(output, err, index);
    err = internalPutText(output, err, " failed: 0x");
    err = internalPutHex(output, err, @intCast(error_code));
    return internalPutText(output, err, "\n");
}

pub export fn priv_viewer_output_error(
    output: ?*abi.ra8_io_stream_t,
    operation: ?[*:0]const u8,
    error_code: abi.ra8_err_t,
) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, operation);
    err = internalPutText(output, err, " failed: 0x");
    err = internalPutHex(output, err, @intCast(error_code));
    return internalPutText(output, err, "\n");
}

pub export fn priv_viewer_output_open_error(
    output: ?*abi.ra8_io_stream_t,
    path: ?[*:0]const u8,
    error_code: abi.ra8_err_t,
) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, "open '");
    err = internalPutText(output, err, path);
    err = internalPutText(output, err, "' failed: 0x");
    err = internalPutHex(output, err, @intCast(error_code));
    return internalPutText(output, err, "\n");
}

pub export fn priv_viewer_output_opened(
    output: ?*abi.ra8_io_stream_t,
    path: ?[*:0]const u8,
    page_count: u32,
) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, "opened '");
    err = internalPutText(output, err, path);
    err = internalPutText(output, err, "': ");
    err = internalPutU32(output, err, page_count);
    return internalPutText(output, err, " page(s)\n");
}

pub export fn priv_viewer_output_wrote(output: ?*abi.ra8_io_stream_t, path: ?[*:0]const u8) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, "wrote ");
    err = internalPutText(output, err, path);
    return internalPutText(output, err, "\n");
}

pub export fn priv_viewer_output_tile(
    output: ?*abi.ra8_io_stream_t,
    tile: u32,
    width: u32,
    height: u32,
    path: ?[*:0]const u8,
) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, "wrote tile ");
    err = internalPutU32(output, err, tile);
    err = internalPutText(output, err, " (");
    err = internalPutU32(output, err, width);
    err = internalPutText(output, err, "x");
    err = internalPutU32(output, err, height);
    err = internalPutText(output, err, ") -> ");
    err = internalPutText(output, err, path);
    return internalPutText(output, err, "\n");
}

pub export fn priv_viewer_output_container(
    output: ?*abi.ra8_io_stream_t,
    page: u32,
    ext: ?[*:0]const u8,
    mime: ?[*:0]const u8,
) callconv(.c) abi.ra8_err_t {
    var err = abi.ra8_io_stream_puts(output, "  page ");
    err = internalPutU32(output, err, page);
    err = internalPutText(output, err, " holds a ");
    err = internalPutText(output, err, ext);
    err = internalPutText(output, err, " container (");
    err = internalPutText(output, err, mime);
    return internalPutText(output, err, ")\n");
}

pub export fn priv_viewer_output_text(output: ?*abi.ra8_io_stream_t, text: ?[*:0]const u8) callconv(.c) abi.ra8_err_t {
    return abi.ra8_io_stream_puts(output, text);
}
