//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Alphabet Soup word-search solver CLI entry point in pure Zig.

const std = @import("std");
const c = @import("c");
const soup_mod = @import("soup");
const soup = soup_mod.soup;
const soup_cli = soup_mod.cli;

var s_solver_ctx: soup.soup_context_t = std.mem.zeroes(soup.soup_context_t);
var s_file_buffer: [soup.k_soup_max_file_capacity]u8 = @splat(0);

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var host: c.ra8_host_t = std.mem.zeroes(c.ra8_host_t);
    var host_cfg: c.ra8_host_cfg_t = std.mem.zeroes(c.ra8_host_cfg_t);
    host_cfg.bind_streams = true;
    if (c.ra8_host_open(&host, &host_cfg) != c.k_ra8_ok) return 1;
    defer _ = c.ra8_host_close(&host);

    if (args.len < 2) {
        _ = c.ra8_io_stream_puts(host.output, "Usage: alphabet_soup <file>\n");
        _ = c.ra8_io_stream_flush(host.output);
        return 1;
    }

    var file_size: u32 = 0;
    const load_rc = soup_cli.priv_alphabet_soup_load_file_contents(
        args[1].ptr,
        &s_file_buffer,
        s_file_buffer.len - 1,
        &file_size,
    );
    if (load_rc != c.k_ra8_ok) {
        _ = c.ra8_io_stream_puts(host.output, "Error: Could not open or read file\n");
        _ = c.ra8_io_stream_flush(host.output);
        return 1;
    }
    s_file_buffer[file_size] = 0;

    if (soup.soup_solve(&s_solver_ctx, &s_file_buffer, file_size, host.output) != c.k_ra8_ok) {
        _ = c.ra8_io_stream_puts(host.output, "Error: Failed solving puzzle\n");
        _ = c.ra8_io_stream_flush(host.output);
        return 1;
    }
    return 0;
}
