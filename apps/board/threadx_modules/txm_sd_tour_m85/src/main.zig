//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! txm_sd_tour_m85 (RA8FW-1023, under RA8FW-289): CPU0 reads the signed
//! syscall-tour module `txm_tour_m33.ra8app` off the micro-SD card
//! (card.zig), admits it against the pinned key and reads its manifest
//! (verify.zig), and runs it through the ThreadX Module Manager (module.zig)
//! with the resident-image half of `ra8_app_api_t` (backend.zig): the
//! image's `_txm_module_manager_application_request` serves every call the
//! module makes through the checked dispatch, one logged line each, the
//! module exits with the pass, and the unload gives the module pool back
//! whole. Zig throughout; ra8_fs is the existing C library.

const std = @import("std");
const backend = @import("backend.zig");
const card = @import("card.zig");
const rtos = @import("ra8_zig_rtos");
const module = @import("module.zig");
const verify = @import("verify.zig");

pub const panic = std.debug.no_panic;

pub const baud: u32 = 115_200;
pub const tamper_line = "txm_sd_tour_m85: tampered image refused PASS\r\n";
pub const pass_line = "txm_sd_tour_m85: tour PASS\r\n";
pub const stack_bytes = 4096;
pub const priority: u32 = 1;

const tx_success: u32 = 0;
const no_time_slice: u32 = 0;
const auto_start: u32 = 1;

var image: [card.file_max]u8 align(8) = undefined;
var stack: [stack_bytes]u8 align(8) = undefined;
/// The admitted file: its payload (preamble first) and the manifest the
/// backend serves the module's calls with.
var loaded: anyerror!App = error.unread;

const App = struct {
    payload: []const u8,
    app_id: []const u8,
    capabilities: u32,
};

extern fn ra8_cgc_init() c_int;
extern fn ra8_board_uart_console_init(baud: u32) c_int;
extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) callconv(.c) u16;

fn fail(err: anyerror) void {
    var line: [64]u8 = undefined;
    const text = std.fmt.bufPrint(&line, "txm_sd_tour_m85: FAIL {s}\r\n", .{@errorName(err)}) catch return;
    backend.say(text);
}

/// Reads and admits the tour module before the kernel starts, proves the
/// gate refuses a copy with one payload byte flipped (RA8FW-831), and reads
/// the manifest the backend serves the module's calls with.
fn admit() anyerror!App {
    const len = try card.readApp(card.tour_name, &image);
    if (!verify.admitted(image[0..len])) return error.signature;
    if (!verify.refusesTamper(image[0..len])) return error.tamper;
    backend.say(tamper_line);
    const man = verify.manifest(image[0..len]) orelse return error.manifest;
    return .{
        .payload = image[verify.headerBytes(image[0..len])..len],
        .app_id = man.app_id,
        .capabilities = man.capabilities,
    };
}

fn run() anyerror!void {
    const app = try loaded;
    backend.setManifest(app.app_id, app.capabilities);
    const code = try module.tour("txm_tour_m33", app.payload);
    if (code != 0) {
        var line: [64]u8 = undefined;
        const text = std.fmt.bufPrint(&line, "txm_sd_tour_m85: FAIL tour step {d}\r\n", .{code}) catch return;
        backend.say(text);
        return error.tour;
    }
    backend.say(pass_line);
}

fn manager(_: usize) void {
    if (loaded) |_| {
        run() catch |err| fail(err);
    } else |err| fail(err);
    while (true) module.kernel.sleep(module.tick_limit) catch {};
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

export fn main() callconv(.c) c_int {
    if (ra8_cgc_init() != 0) park();
    _ = ra8_board_uart_console_init(baud);
    var cpu_hz: u32 = 1_000_000_000;
    if (ra8_cgc_get_clock_hz(0, &cpu_hz) != 0 or cpu_hz == 0) cpu_hz = 1_000_000_000;
    loaded = admit();
    module.init() catch park();
    _ = module.kernel.createThread(.{
        .name = "host",
        .entry = &manager,
        .priority = rtos.config.prio_high,
        .stack = &stack,
        .auto_start = true,
    }) catch {
        backend.say("txm_sd_tour_m85: FAIL thread\r\n");
        park();
    };
    module.Port.initLowLevel(cpu_hz, module.cfg.tick_hz) catch park();
    _ = module.kernel.start() catch park();
    module.Port.startFirstThread();
}
