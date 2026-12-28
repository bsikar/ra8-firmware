//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI exports for `ra8_error_handler`.
//!
//! `ra8_fatal_error` keeps WEAK linkage, using weak linkage.
//! That is the documented override seam: `error_handler` tells field builds to
//! replace this symbol to add a watchdog reset or a safety-halt sequence, so
//! a strong definition here would turn every one of those links into a
//! duplicate-symbol error.
//!
//! The order below is the contract, not an implementation detail. Interrupts
//! are masked before anything else runs, and the two log calls come after,
//! best-effort: if the log backend is itself broken the halt still happens.
//! Logging must never be able to prevent the halt.

const builtin = @import("builtin");

const fatal = @import("error_fatal");

// COMPAT(@fw-final-integrator): weak `ra8_fatal_error` and its extern log
// calls are retained until downstream callers migrate onto `fw_core.Assert`.
extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;

/// The companion label conventionally written in front of the numeric code.
const err_label: [*:0]const u8 = "err=";

fn fatalError(tag: [*:0]const u8, message: [*:0]const u8, err: u32) callconv(.c) noreturn {
    fatal.maskInterrupts();

    ra8_log_emit_error(tag, message);
    ra8_log_emit_error_val(tag, err_label, err);

    fatal.breakpoint();
    fatal.park();
}

comptime {
    if (builtin.object_format == .macho) {
        @export(&fatalError, .{ .name = "__ra8_weak_default_ra8_fatal_error" });
        const jmp = switch (builtin.target.cpu.arch) {
            .aarch64 => "b",
            .x86_64 => "jmp",
            else => @compileError("unsupported Mach-O arch for weak export"),
        };
        asm (".text\n" ++
                ".p2align 2\n" ++
                ".globl _ra8_fatal_error\n" ++
                ".weak_definition _ra8_fatal_error\n" ++
                "_ra8_fatal_error:\n" ++
                "  " ++ jmp ++ " ___ra8_weak_default_ra8_fatal_error\n");
    } else {
        @export(&fatalError, .{ .name = "ra8_fatal_error", .linkage = .weak });
    }
}
