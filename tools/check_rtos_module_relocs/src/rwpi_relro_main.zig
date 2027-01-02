//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host build helper for native Zig + LLVM ARMv8-M RMOD modules.
//!
//! Under `-fropi -frwpi`, LLVM places `constant` globals in `.rodata` (FLASH)
//! even when their initializers hold absolute symbol pointers (`R_ARM_ABS32`).
//! RMOD code runs in place from FLASH and can only rebase pointer words in RAM
//! (`.data`). Promoting relocating `constant` globals to `externally_initialized
//! global` keeps pure constants in ROPI `.rodata` while lowering relocating
//! tables into RWPI `.data` (`r9`-relative) so `gen_rtos_rebase_table` and
//! `module_pack` rebase them cleanly at load time.

const std = @import("std");

const max_ir_bytes = 64 * 1024 * 1024;

fn hasUnquotedSymbolRef(text: []const u8) bool {
    var in_quote = false;
    for (text) |ch| {
        if (ch == '"') {
            in_quote = !in_quote;
            continue;
        }
        if (!in_quote and ch == '@') return true;
    }
    return false;
}

/// Find the byte offset of the `constant` keyword on a top-level LLVM IR global
/// variable definition line, or null if the line is not a relocating constant.
pub fn relocatingConstantOffset(line: []const u8) ?usize {
    if (line.len == 0 or line[0] != '@') return null;
    if (std.mem.startsWith(u8, line, "@llvm.")) return null;

    var i: usize = 1;
    var in_quote = false;
    while (i < line.len) : (i += 1) {
        if (line[i] == '"') {
            in_quote = !in_quote;
        } else if (!in_quote and line[i] == '=') {
            break;
        }
    }
    if (i >= line.len) return null;
    i += 1;

    while (i < line.len) {
        while (i < line.len and (line[i] == ' ' or line[i] == '\t')) : (i += 1) {}
        const start = i;
        while (i < line.len and line[i] != ' ' and line[i] != '\t') : (i += 1) {}
        const tok = line[start..i];
        if (tok.len == 0) return null;
        if (std.mem.eql(u8, tok, "constant")) {
            return if (hasUnquotedSymbolRef(line[i..])) start else null;
        }
        if (std.mem.eql(u8, tok, "global") or
            std.mem.eql(u8, tok, "alias") or
            std.mem.eql(u8, tok, "ifunc") or
            (std.mem.eql(u8, tok, "external") and i >= line.len))
        {
            return null;
        }
        // Stop scanning modifiers once we hit a type or punctuation token.
        if (tok[0] == '{' or tok[0] == '[' or tok[0] == '<' or tok[0] == '"') return null;
    }
    return null;
}

pub fn rewriteIr(allocator: std.mem.Allocator, input: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();

    var it = std.mem.splitScalar(u8, input, '\n');
    var first = true;
    while (it.next()) |line| {
        if (!first) try out.writer.writeByte('\n');
        first = false;
        if (relocatingConstantOffset(line)) |off| {
            try out.writer.writeAll(line[0..off]);
            try out.writer.writeAll("externally_initialized global");
            try out.writer.writeAll(line[off + "constant".len ..]);
        } else {
            try out.writer.writeAll(line);
        }
    }
    return out.toOwnedSlice();
}

pub fn main(init: std.process.Init) u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const args = init.minimal.args.toSlice(alloc) catch return 2;
    if (args.len != 3) {
        std.Io.File.stderr().writeStreamingAll(io, "usage: rwpi_relro <in.ll> <out.ll>\n") catch {};
        return 2;
    }

    const cwd = std.Io.Dir.cwd();
    const input = cwd.readFileAlloc(io, args[1], alloc, .limited(max_ir_bytes)) catch |err| {
        std.debug.print("rwpi_relro: read {s}: {t}\n", .{ args[1], err });
        return 2;
    };
    const rewritten = rewriteIr(alloc, input) catch |err| {
        std.debug.print("rwpi_relro: rewrite: {t}\n", .{err});
        return 2;
    };
    cwd.writeFile(io, .{ .sub_path = args[2], .data = rewritten }) catch |err| {
        std.debug.print("rwpi_relro: write {s}: {t}\n", .{ args[2], err });
        return 2;
    };
    return 0;
}

test "promotes relocating constants while leaving pure constants and strings in rodata" {
    const sample =
        \\@.Ltable.ops = internal unnamed_addr constant [2 x ptr] [ptr @.Ltable.double, ptr @.Ltable.square], align 4
        \\@.Lstr.email = private unnamed_addr constant [8 x i8] c"a@b.com\00", align 1
        \\@llvm.used = appending global [1 x ptr] [ptr @demo_module_start]
        \\@.Ltable.counter = internal unnamed_addr global i32 0, align 4
    ;
    const out = try rewriteIr(std.testing.allocator, sample);
    defer std.testing.allocator.free(out);
    try std.testing.expect(std.mem.indexOf(u8, out, "@.Ltable.ops = internal unnamed_addr externally_initialized global [2 x ptr]") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "@.Lstr.email = private unnamed_addr constant [8 x i8]") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "@llvm.used = appending global") != null);
}
