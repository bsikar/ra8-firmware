// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/fw_if_fs_posix_root_test.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_posix_root_test_path_bytes: usize = 512;
const k_posix_root_test_file_mode: c.mode_t = 0o600;
const k_posix_root_test_dir_mode: c.mode_t = 0o700;

const PosixFdProbe = struct {
    descriptor: c_int = -1,
    close_result: c_int = -1,
};

const PosixRootObservation = struct {
    status: c.ra8_err_t = c.k_ra8_ok,
    cleanup: c.ra8_err_t = c.k_ra8_ok,
    before: PosixFdProbe = .{},
    after: PosixFdProbe = .{},
    attempted_initialized: bool = false,
    attempted_root_fd: c_int = -1,
    final_initialized: bool = false,
    final_root_fd: c_int = -1,
};

const PosixRelativeFixture = struct {
    parent_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0),
    child_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0),
    target_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0),
    target_child_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0),
    link_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0),
    made_parent: c_int = -1,
    made_child: c_int = -1,
    made_target: c_int = -1,
    made_target_child: c_int = -1,
    made_link: c_int = -1,
    removed_link: c_int = -1,
    removed_target_child: c_int = -1,
    removed_target: c_int = -1,
    removed_child: c_int = -1,
    removed_parent: c_int = -1,
};

fn probeFd() PosixFdProbe {
    var probe: PosixFdProbe = .{
        .descriptor = c.open("/dev/null", c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW),
        .close_result = -1,
    };
    if (probe.descriptor >= 0) {
        probe.close_result = c.close(probe.descriptor);
    }
    return probe;
}

fn observeRoot(path: [*:0]const u8) PosixRootObservation {
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    state.root_fd = -1;
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = path, .removable_media = false };
    var observation: PosixRootObservation = .{
        .cleanup = c.k_ra8_ok,
        .before = probeFd(),
    };
    observation.status = c.fw_fs_posix_init(&fs, &state, &cfg);
    observation.attempted_initialized = state.initialized;
    observation.attempted_root_fd = state.root_fd;
    if (state.initialized) {
        observation.cleanup = c.fw_fs_posix_deinit(&state);
    } else if (state.root_fd >= 0) {
        observation.cleanup = c.priv_fs_posix_close_fd(&state.root_fd);
    }
    observation.final_initialized = state.initialized;
    observation.final_root_fd = state.root_fd;
    observation.after = probeFd();
    return observation;
}

fn assertCommon(observation: PosixRootObservation) !void {
    try std.testing.expect(observation.before.descriptor >= 0);
    try std.testing.expectEqual(@as(c_int, 0), observation.before.close_result);
    try std.testing.expectEqual(observation.before.descriptor, observation.after.descriptor);
    try std.testing.expectEqual(@as(c_int, 0), observation.after.close_result);
    try std.testing.expectEqual(c.k_ra8_ok, observation.cleanup);
    try std.testing.expect(!observation.final_initialized);
    try std.testing.expectEqual(@as(c_int, -1), observation.final_root_fd);
}

fn assertFailure(observation: PosixRootObservation, expected: c.ra8_err_t) !void {
    try std.testing.expectEqual(expected, observation.status);
    try std.testing.expect(!observation.attempted_initialized);
    try std.testing.expectEqual(@as(c_int, -1), observation.attempted_root_fd);
    try assertCommon(observation);
}

fn assertSuccess(observation: PosixRootObservation) !void {
    try std.testing.expectEqual(c.k_ra8_ok, observation.status);
    try std.testing.expect(observation.attempted_initialized);
    try std.testing.expect(observation.attempted_root_fd >= 0);
    try assertCommon(observation);
}

fn formatPath(out: *[k_posix_root_test_path_bytes:0]u8, root: [*:0]const u8, suffix: []const u8) !void {
    const slice = std.fmt.bufPrint(out[0 .. k_posix_root_test_path_bytes - 1], "{s}{s}", .{
        std.mem.span(root),
        suffix,
    }) catch return error.PathTooLong;
    out[slice.len] = 0;
}

fn relativeFixtureCreate(root: [*:0]const u8, fixture: *PosixRelativeFixture) !bool {
    try formatPath(&fixture.parent_path, root, "/relative-parent");
    try formatPath(&fixture.child_path, root, "/relative-child");
    try formatPath(&fixture.target_path, root, "/relative-target");
    try formatPath(&fixture.target_child_path, root, "/relative-target/child");
    try formatPath(&fixture.link_path, root, "/relative-link");

    fixture.made_parent = c.mkdir(&fixture.parent_path, k_posix_root_test_dir_mode);
    fixture.made_child = c.mkdir(&fixture.child_path, k_posix_root_test_dir_mode);
    fixture.made_target = c.mkdir(&fixture.target_path, k_posix_root_test_dir_mode);
    fixture.made_target_child = if (fixture.made_target == 0)
        c.mkdir(&fixture.target_child_path, k_posix_root_test_dir_mode)
    else
        -1;
    fixture.made_link = if (fixture.made_target_child == 0)
        c.symlink("relative-target", &fixture.link_path)
    else
        -1;

    return fixture.made_parent == 0 and
        fixture.made_child == 0 and
        fixture.made_target == 0 and
        fixture.made_target_child == 0 and
        fixture.made_link == 0;
}

fn relativeFixtureRemove(fixture: *PosixRelativeFixture) void {
    fixture.removed_link = if (fixture.made_link == 0) c.unlink(&fixture.link_path) else 0;
    fixture.removed_target_child = if (fixture.made_target_child == 0)
        c.rmdir(&fixture.target_child_path)
    else
        0;
    fixture.removed_target = if (fixture.made_target == 0) c.rmdir(&fixture.target_path) else 0;
    fixture.removed_child = if (fixture.made_child == 0) c.rmdir(&fixture.child_path) else 0;
    fixture.removed_parent = if (fixture.made_parent == 0) c.rmdir(&fixture.parent_path) else 0;
}

fn assertRelativeFixture(fixture: *const PosixRelativeFixture) !void {
    try std.testing.expectEqual(@as(c_int, 0), fixture.made_parent);
    try std.testing.expectEqual(@as(c_int, 0), fixture.made_child);
    try std.testing.expectEqual(@as(c_int, 0), fixture.made_target);
    try std.testing.expectEqual(@as(c_int, 0), fixture.made_target_child);
    try std.testing.expectEqual(@as(c_int, 0), fixture.made_link);
    try std.testing.expectEqual(@as(c_int, 0), fixture.removed_link);
    try std.testing.expectEqual(@as(c_int, 0), fixture.removed_target_child);
    try std.testing.expectEqual(@as(c_int, 0), fixture.removed_target);
    try std.testing.expectEqual(@as(c_int, 0), fixture.removed_child);
    try std.testing.expectEqual(@as(c_int, 0), fixture.removed_parent);
}

fn checkAbsolutePaths(root: [*:0]const u8) !void {
    var parent_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var child_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var normalized: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var parent_walk: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    try formatPath(&parent_path, root, "/absolute-parent");
    try formatPath(&child_path, root, "/absolute-child");
    try formatPath(&normalized, root, "//./absolute-child///");
    try formatPath(&parent_walk, root, "/absolute-parent/../absolute-child");

    const made_parent = c.mkdir(&parent_path, k_posix_root_test_dir_mode);
    const made_child = c.mkdir(&child_path, k_posix_root_test_dir_mode);
    var normalized_result: PosixRootObservation = .{};
    var parent_result: PosixRootObservation = .{};
    if (made_parent == 0 and made_child == 0) {
        normalized_result = observeRoot(&normalized);
        parent_result = observeRoot(&parent_walk);
    }
    const removed_child: c_int = if (made_child == 0) c.rmdir(&child_path) else 0;
    const removed_parent: c_int = if (made_parent == 0) c.rmdir(&parent_path) else 0;

    try std.testing.expectEqual(@as(c_int, 0), made_parent);
    try std.testing.expectEqual(@as(c_int, 0), made_child);
    try std.testing.expectEqual(@as(c_int, 0), removed_child);
    try std.testing.expectEqual(@as(c_int, 0), removed_parent);
    try assertSuccess(normalized_result);
    try assertSuccess(parent_result);
}

fn checkRelativePaths(root: [*:0]const u8) !void {
    var fixture: PosixRelativeFixture = .{};
    const ready = try relativeFixtureCreate(root, &fixture);
    const cwd_fd = c.open(".", c.O_RDONLY | c.O_DIRECTORY | c.O_CLOEXEC | c.O_NOFOLLOW);
    const changed: c_int = if (cwd_fd >= 0) c.chdir(root) else -1;
    var dot_result: PosixRootObservation = .{};
    var parent_result: PosixRootObservation = .{};
    var link_result: PosixRootObservation = .{};
    if (changed == 0 and ready) {
        dot_result = observeRoot("./relative-child///");
        parent_result = observeRoot("relative-parent/../relative-child");
        link_result = observeRoot("relative-link/child");
    }
    const restored: c_int = if (changed == 0) c.fchdir(cwd_fd) else 0;
    const cwd_closed: c_int = if (cwd_fd >= 0) c.close(cwd_fd) else -1;
    relativeFixtureRemove(&fixture);

    try assertRelativeFixture(&fixture);
    try std.testing.expect(cwd_fd >= 0);
    try std.testing.expectEqual(@as(c_int, 0), changed);
    try std.testing.expectEqual(@as(c_int, 0), restored);
    try std.testing.expectEqual(@as(c_int, 0), cwd_closed);
    try assertSuccess(dot_result);
    try assertSuccess(parent_result);
    try assertFailure(link_result, c.k_ra8_err_access_denied);
}

fn checkAbsoluteSymlink(root: [*:0]const u8) !void {
    var target_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var child_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var link_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var trailing_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var intermediate_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    try formatPath(&target_path, root, "/root-link-target");
    try formatPath(&child_path, root, "/root-link-target/child");
    try formatPath(&link_path, root, "/root-link");
    try formatPath(&trailing_path, &link_path, "/");
    try formatPath(&intermediate_path, &link_path, "/child");

    const made_target = c.mkdir(&target_path, k_posix_root_test_dir_mode);
    const made_child: c_int = if (made_target == 0) c.mkdir(&child_path, k_posix_root_test_dir_mode) else -1;
    const made_link: c_int = if (made_child == 0) c.symlink("root-link-target", &link_path) else -1;
    var final_result: PosixRootObservation = .{};
    var trailing_result: PosixRootObservation = .{};
    var intermediate_result: PosixRootObservation = .{};
    if (made_link == 0) {
        final_result = observeRoot(&link_path);
        trailing_result = observeRoot(&trailing_path);
        intermediate_result = observeRoot(&intermediate_path);
    }
    const removed_link: c_int = if (made_link == 0) c.unlink(&link_path) else 0;
    const removed_child: c_int = if (made_child == 0) c.rmdir(&child_path) else 0;
    const removed_target: c_int = if (made_target == 0) c.rmdir(&target_path) else 0;

    try std.testing.expectEqual(@as(c_int, 0), made_target);
    try std.testing.expectEqual(@as(c_int, 0), made_child);
    try std.testing.expectEqual(@as(c_int, 0), made_link);
    try std.testing.expectEqual(@as(c_int, 0), removed_link);
    try std.testing.expectEqual(@as(c_int, 0), removed_child);
    try std.testing.expectEqual(@as(c_int, 0), removed_target);
    try assertFailure(final_result, c.k_ra8_err_access_denied);
    try assertFailure(trailing_result, c.k_ra8_err_access_denied);
    try assertFailure(intermediate_result, c.k_ra8_err_access_denied);
}

fn checkInvalidIntermediate(root: [*:0]const u8) !void {
    var missing_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var file_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    var file_child_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    try formatPath(&missing_path, root, "/missing-parent/child");
    try formatPath(&file_path, root, "/file-parent");
    try formatPath(&file_child_path, &file_path, "/child");

    const missing_result = observeRoot(&missing_path);
    const file_fd = c.open(
        &file_path,
        c.O_WRONLY | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC | c.O_NOFOLLOW,
        k_posix_root_test_file_mode,
    );
    const file_closed: c_int = if (file_fd >= 0) c.close(file_fd) else -1;
    var file_result: PosixRootObservation = .{};
    if (file_closed == 0) {
        file_result = observeRoot(&file_child_path);
    }
    const removed_file: c_int = if (file_fd >= 0) c.unlink(&file_path) else 0;

    try std.testing.expect(file_fd >= 0);
    try std.testing.expectEqual(@as(c_int, 0), file_closed);
    try std.testing.expectEqual(@as(c_int, 0), removed_file);
    try assertFailure(missing_result, c.k_ra8_err_not_found);
    try assertFailure(file_result, c.k_ra8_err_not_found);
}

fn checkZeroStateFailure(root: [*:0]const u8) !void {
    var missing_path: [k_posix_root_test_path_bytes:0]u8 = @splat(0);
    try formatPath(&missing_path, root, "/zero-missing");
    var fs = std.mem.zeroes(c.fw_fs_t);
    var state = std.mem.zeroes(c.fw_fs_posix_state_t);
    const cfg: c.fw_fs_posix_cfg_t = .{ .root_path = &missing_path, .removable_media = true };
    const before = probeFd();
    const status = c.fw_fs_posix_init(&fs, &state, &cfg);
    const after = probeFd();

    try std.testing.expectEqual(c.k_ra8_err_not_found, status);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(c_int, -1), state.root_fd);
    try std.testing.expectEqual(@as(u32, 0), state.transaction_id);
    try std.testing.expect(!state.removable_media);
    try std.testing.expect(!state.atomic_noreplace);
    try std.testing.expect(before.descriptor >= 0);
    try std.testing.expectEqual(@as(c_int, 0), before.close_result);
    try std.testing.expectEqual(before.descriptor, after.descriptor);
    try std.testing.expectEqual(@as(c_int, 0), after.close_result);
}

fn checkRootBounds() !void {
    var overlong_component: [c.k_posix_component_cap + 1:0]u8 = @splat(0);
    var overlong_path: [c.k_fw_fs_path_cap + 1:0]u8 = @splat(0);
    @memset(overlong_component[0..c.k_posix_component_cap], 'a');
    overlong_component[c.k_posix_component_cap] = 0;
    @memset(overlong_path[0..c.k_fw_fs_path_cap], '/');
    overlong_path[c.k_fw_fs_path_cap] = 0;

    const empty = observeRoot("");
    const component = observeRoot(&overlong_component);
    const path = observeRoot(&overlong_path);

    try assertFailure(empty, c.k_ra8_err_invalid_arg);
    try assertFailure(component, c.k_ra8_err_invalid_size);
    try assertFailure(path, c.k_ra8_err_invalid_size);
}

pub fn runRoots(root: [*:0]const u8) !void {
    try checkAbsolutePaths(root);
    try checkRelativePaths(root);
    try checkAbsoluteSymlink(root);
    try checkInvalidIntermediate(root);
    try checkZeroStateFailure(root);
    try checkRootBounds();
}

test "fw_if_fs posix root traversal" {
    var root: [32:0]u8 = @splat(0);
    const tmpl = "/tmp/fw_fs_root_XXXXXX";
    @memcpy(root[0..tmpl.len], tmpl);
    try std.testing.expect(c.mkdtemp(&root) != null);
    defer _ = c.rmdir(&root);
    try runRoots(&root);
}
