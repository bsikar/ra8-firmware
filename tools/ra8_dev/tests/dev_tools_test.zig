//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const dev = @import("ra8_dev");

test "scaffold name validation accepts valid and rejects unsafe names" {
    try std.testing.expect(dev.scaffold.isValidProjectName("reader"));
    try std.testing.expect(dev.scaffold.isValidProjectName("ra8_demo_2"));
    try std.testing.expect(!dev.scaffold.isValidProjectName(""));
    try std.testing.expect(!dev.scaffold.isValidProjectName("../escape"));
    try std.testing.expect(!dev.scaffold.isValidProjectName("Upper"));
    try std.testing.expect(!dev.scaffold.isValidProjectName("2fast"));
    try std.testing.expect(!dev.scaffold.isValidProjectName("two-words"));
}

test "comment format normalizes spacing and aligns runs idempotently" {
    const alloc = std.testing.allocator;
    const src =
        \\struct s {
        \\  uint32_t a; /**< one. */
        \\  uint32_t bb; /**< two longer. */
        \\};
        \\
    ;
    const fixed = try dev.comment_format.fixText(alloc, src);
    defer alloc.free(fixed);
    const fixed_twice = try dev.comment_format.fixText(alloc, fixed);
    defer alloc.free(fixed_twice);
    try std.testing.expectEqualStrings(fixed, fixed_twice);
    try std.testing.expect(std.mem.indexOf(u8, fixed, "/**< one.") != null);
}

test "comment format detects split runs unless clang-format off" {
    const alloc = std.testing.allocator;
    const split_src = "  k_a = 1,   /**< x. */\n  k_bb = 2, /**< yy. */\n";
    const runs = try dev.comment_format.findSplitRuns(alloc, split_src);
    defer alloc.free(runs);
    for (runs) |r| {
        alloc.free(r.cols);
        alloc.free(r.over);
    }
    try std.testing.expectEqual(@as(usize, 1), runs.len);

    const quiet_src = "// clang-format off\n" ++ split_src ++ "// clang-format on\n";
    const q_runs = try dev.comment_format.findSplitRuns(alloc, quiet_src);
    defer alloc.free(q_runs);
    try std.testing.expectEqual(@as(usize, 0), q_runs.len);
}

test "audit init extracts canonical ordering and detects inversions" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const good =
        \\int main(void) {
        \\  ra8_cgc_init();
        \\  ra8_mstp_init();
        \\  ra8_pfs_init();
        \\  ra8_sci_init();
        \\  return 0;
        \\}
        \\
    ;
    const good_calls = try dev.audit_init.extractCalls(alloc, good);
    try std.testing.expectEqual(@as(usize, 4), good_calls.len);
    try std.testing.expect(good_calls[0].rank < good_calls[1].rank);
    try std.testing.expect(good_calls[1].rank < good_calls[2].rank);
    try std.testing.expect(good_calls[2].rank < good_calls[3].rank);

    const zig_main =
        \\pub fn main() void {
        \\  ra8_cgc_init();
        \\  ra8_spi_init();
        \\}
        \\
    ;
    const zig_calls = try dev.audit_init.extractCalls(alloc, zig_main);
    try std.testing.expectEqual(@as(usize, 2), zig_calls.len);
    try std.testing.expect(zig_calls[0].rank < zig_calls[1].rank);
}

test "freestanding static flags bad linker script and assert usage" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const v_ld = try dev.freestanding_static.checkLinkerScript(alloc, "SECTIONS { PROVIDE(end = .); .heap : {} }", "t.ld");
    try std.testing.expect(v_ld.len >= 2);
    const ok_ld = try dev.freestanding_static.checkLinkerScript(alloc, "/* end = .; */ SECTIONS { .text : {} }", "ok.ld");
    try std.testing.expectEqual(@as(usize, 0), ok_ld.len);

    const v_c = try dev.freestanding_static.checkSourceAsserts(alloc, "#include <assert.h>\nvoid f(int x){ assert(x); }\n", "t.c");
    try std.testing.expect(v_c.len >= 2);
    const ok_c = try dev.freestanding_static.checkSourceAsserts(alloc, "#define assert(x) ((void)0)\nvoid f(void){ /* assert(0); */ }\n", "ok.c");
    try std.testing.expectEqual(@as(usize, 0), ok_c.len);
}

test "lint_targets classifies build outputs accurately" {
    try std.testing.expect(dev.lint_targets.isBuildOutput("tools/demo/build/object.o"));
    try std.testing.expect(dev.lint_targets.isBuildOutput("apps/host/reg/.zig-cache/cache.zig"));
    try std.testing.expect(!dev.lint_targets.isBuildOutput("scripts/build/helper.sh"));
    try std.testing.expect(!dev.lint_targets.isBuildOutput("build"));
}
