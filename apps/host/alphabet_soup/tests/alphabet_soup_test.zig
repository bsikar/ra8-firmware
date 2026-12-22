// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `alphabet_soup` word-search solver.

const std = @import("std");
const soup_mod = @import("soup");
const c = soup_mod.api;
const soup = soup_mod.soup;
const soup_cli = soup_mod.cli;

const alphabet_count: u32 = 26;
const file_work_capacity: usize = 64;
const path_buf_capacity: usize = 64;
const payload_capacity: usize = 32;
const read_buf_capacity: usize = 64;
const max_list_entries: u32 = 64;
const seek_offset_middle: u64 = 13;
const capture_buf_cap: usize = 512;

const ListContext = struct {
    entry_count: u32 = 0,
};

var s_test_ctx: soup.soup_context_t = .{};

fn listCallback(ctx: ?*anyopaque, entry: *const c.fw_fs_dirent_t, out_continue: *bool) callconv(.c) c.ra8_err_t {
    const raw_ctx = ctx orelse return c.k_ra8_err_null_ptr;
    _ = entry;
    const list_ctx: *ListContext = @ptrCast(@alignCast(raw_ctx));
    list_ctx.entry_count += 1;
    out_continue.* = true;
    return c.k_ra8_ok;
}

test "posix stream binding and write/flush" {
    var stream: c.ra8_io_stream_t = .{ .iface = null, .ctx = null };
    var state: c.ra8_io_stream_posix_state_t = .{};
    var fds: [2]c_int = undefined;
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&fds));
    defer _ = std.c.close(fds[0]);
    defer _ = std.c.close(fds[1]);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_io_stream_posix_init(&stream, &state, -1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_stream_posix_init(null, &state, fds[1]));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_stream_posix_init(&stream, null, fds[1]));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_posix_init(&stream, &state, fds[1]));

    const msg = "[test_alphabet_soup] POSIX stream binding verified\n";
    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_write(&stream, msg.ptr, msg.len, &written));
    try std.testing.expectEqual(@as(u32, msg.len), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_flush(&stream));

    var rb: [64]u8 = @splat(0);
    const nread = std.c.read(fds[0], &rb, rb.len);
    try std.testing.expectEqual(@as(isize, msg.len), nread);
    try std.testing.expectEqualStrings(msg, rb[0..@intCast(nread)]);
}

test "cli file helper null and invalid-handle guards" {
    var root: [8]u8 = @splat(0);
    var leaf: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        soup_cli.priv_alphabet_soup_split_path(null, &root, root.len, &leaf, leaf.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        soup_cli.priv_alphabet_soup_split_path("a", null, root.len, &leaf, leaf.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        soup_cli.priv_alphabet_soup_split_path("a", &root, root.len, null, leaf.len),
    );

    var file: c.fw_fs_file_t = .{};
    var byte: [1]u8 = .{0};
    var size: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, soup_cli.priv_alphabet_soup_read_all(null, &byte, 1, &size));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, soup_cli.priv_alphabet_soup_read_all(&file, null, 1, &size));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, soup_cli.priv_alphabet_soup_read_all(&file, &byte, 1, null));
    try std.testing.expect(soup_cli.priv_alphabet_soup_read_all(&file, &byte, 1, &size) != c.k_ra8_ok);
}

fn writeAndCheckLetter(fs: *c.fw_fs_t, letter: u8) !void {
    var path_buf: [path_buf_capacity]u8 = @splat(0);
    _ = try std.fmt.bufPrint(&path_buf, "/soup/letter_{c}.txt", .{letter});
    const path_z: [*:0]const u8 = @ptrCast(&path_buf);

    var payload_buf: [payload_capacity]u8 = @splat(0);
    const payload = try std.fmt.bufPrint(&payload_buf, "Letter: {c}\n", .{letter});

    var file_work: [file_work_capacity]u8 align(16) = @splat(0);
    var file: c.fw_fs_file_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(&fs.streams, path_z, c.k_fw_fs_open_write_truncate, &file, &file_work, file_work.len),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_write(&file, payload.ptr, @intCast(payload.len), &written));
    try std.testing.expectEqual(@as(u32, @intCast(payload.len)), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    var read_work: [file_work_capacity]u8 align(16) = @splat(0);
    var read_file: c.fw_fs_file_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(&fs.streams, path_z, c.k_fw_fs_open_read, &read_file, &read_work, read_work.len),
    );
    var read_buf: [read_buf_capacity]u8 = @splat(0);
    var bytes_read: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&read_file, &read_buf, read_buf.len, &bytes_read));
    try std.testing.expectEqual(@as(u32, @intCast(payload.len)), bytes_read);
    try std.testing.expectEqualSlices(u8, payload, read_buf[0..bytes_read]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&read_file));
}

test "alphabet files roundtrip over POSIX fw_if_fs" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var root_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const root_len = try tmp.dir.realPath(std.testing.io, &root_buf);
    root_buf[root_len] = 0;
    const temp_root: [*:0]const u8 = @ptrCast(&root_buf);

    var fs: c.fw_fs_t = .{};
    var posix_state: c.fw_fs_posix_state_t = .{};
    const cfg: c.fw_fs_posix_cfg_t = .{
        .root_path = temp_root,
        .removable_media = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_init(&fs, &posix_state, &cfg));

    const soup_dir = "/soup";
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_mkdir(&fs.names, soup_dir));

    var i: u32 = 0;
    while (i < alphabet_count) : (i += 1) {
        try writeAndCheckLetter(&fs, @intCast('A' + i));
    }

    var list_ctx: ListContext = .{};
    var out_count: u32 = 0;
    var out_complete: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_listdir(&fs.names, soup_dir, max_list_entries, listCallback, &list_ctx, &out_count, &out_complete),
    );
    try std.testing.expectEqual(alphabet_count, out_count);
    try std.testing.expectEqual(alphabet_count, list_ctx.entry_count);
    try std.testing.expect(out_complete);

    i = 0;
    while (i < alphabet_count) : (i += 1) {
        var path_buf: [path_buf_capacity]u8 = @splat(0);
        _ = try std.fmt.bufPrint(&path_buf, "/soup/letter_{c}.txt", .{@as(u8, @intCast('A' + i))});
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, @ptrCast(&path_buf)));
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_rmdir(&fs.names, soup_dir));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_deinit(&posix_state));
    try std.testing.expectEqual(@as(c_int, 0), std.c.rmdir(temp_root));
}

fn checkFileSeeking(fs: *c.fw_fs_t) !void {
    const alphabet_file = "/alphabet.txt";
    const alphabet_data = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";

    var file_work: [file_work_capacity]u8 align(16) = @splat(0);
    var file: c.fw_fs_file_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(&fs.streams, alphabet_file, c.k_fw_fs_open_write_truncate, &file, &file_work, file_work.len),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_write(&file, alphabet_data.ptr, alphabet_data.len, &written));
    try std.testing.expectEqual(@as(u32, alphabet_data.len), written);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&file));

    var read_work: [file_work_capacity]u8 align(16) = @splat(0);
    var read_file: c.fw_fs_file_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_fs_open(&fs.streams, alphabet_file, c.k_fw_fs_open_read, &read_file, &read_work, read_work.len),
    );
    var file_size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_file_size(&read_file, &file_size));
    try std.testing.expectEqual(@as(u64, alphabet_data.len), file_size);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_seek(&read_file, seek_offset_middle));
    var current_offset: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_tell(&read_file, &current_offset));
    try std.testing.expectEqual(seek_offset_middle, current_offset);

    var read_buf: [read_buf_capacity]u8 = @splat(0);
    var bytes_read: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_read(&read_file, &read_buf, read_buf.len, &bytes_read));
    try std.testing.expectEqual(@as(u32, alphabet_data.len - seek_offset_middle), bytes_read);
    try std.testing.expectEqualSlices(u8, alphabet_data[seek_offset_middle..], read_buf[0..bytes_read]);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_close(&read_file));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_unlink(&fs.names, alphabet_file));
}

test "alphabet space query and file seek/tell contracts" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var root_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const root_len = try tmp.dir.realPath(std.testing.io, &root_buf);
    root_buf[root_len] = 0;
    const temp_root: [*:0]const u8 = @ptrCast(&root_buf);

    var fs: c.fw_fs_t = .{};
    var posix_state: c.fw_fs_posix_state_t = .{};
    const cfg: c.fw_fs_posix_cfg_t = .{
        .root_path = temp_root,
        .removable_media = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_init(&fs, &posix_state, &cfg));

    var space: c.fw_fs_space_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_space(&fs.names, &space));
    try std.testing.expect(space.total_bytes > 0);
    try std.testing.expect(space.free_bytes > 0);

    try checkFileSeeking(&fs);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_fs_posix_deinit(&posix_state));
    try std.testing.expectEqual(@as(c_int, 0), std.c.rmdir(temp_root));
}

fn runSolveCheck(puzzle: []const u8, expected: []const u8) !void {
    var buf: [capture_buf_cap]u8 = @splat(0);
    var stream: c.ra8_io_stream_t = .{ .iface = null, .ctx = null };
    var ram_state: c.ra8_io_stream_ram_state_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_stream_ram_init(&stream, &ram_state, &buf, buf.len - 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        soup.soup_solve(&s_test_ctx, puzzle.ptr, @intCast(puzzle.len), &stream),
    );
    try std.testing.expectEqualStrings(expected, buf[0..ram_state.len]);
}

test "solver sample 3x3, 5x5, and 8x8 spaces puzzles" {
    try runSolveCheck(
        "3x3\nA B C\nD E F\nG H I\nABC\nAEI\n",
        "ABC 0:0 0:2\nAEI 0:0 2:2\n",
    );
    try runSolveCheck(
        "5x5\nH A S D F\nG E Y B H\nJ K L Z X\nC V B L N\nG O O D O\nHELLO\nGOOD\nBYE\n",
        "HELLO 0:0 4:4\nGOOD 4:0 4:3\nBYE 1:3 1:1\n",
    );
    try runSolveCheck(
        "8x8\nI A B C D E F G\nH C J K L M N O\nP Q E S T U V W\nX Y Z C B A D E\nF G H I R K L M\nN O P Q R E T U\nV W X Y Z A A C\nD E F G H I J M\nICE CREAM\n",
        "ICE CREAM 0:0 7:7\n",
    );
}

test "solver and find_word error handling and dimension bounds" {
    var grid: soup.soup_grid_t = .{};
    grid.row_count = 1;
    grid.col_count = 1;
    grid.cells[0][0] = 'A';
    var start_row: u32 = 0;
    var start_col: u32 = 0;
    var end_row: u32 = 0;
    var end_col: u32 = 0;

    try std.testing.expect(!soup.soup_find_word(null, "A", 1, &start_row, &start_col, &end_row, &end_col));
    try std.testing.expect(!soup.soup_find_word(&grid, null, 1, &start_row, &start_col, &end_row, &end_col));
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, null, &start_col, &end_row, &end_col));
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, &start_row, null, &end_row, &end_col));
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, &start_row, &start_col, null, &end_col));
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, &start_row, &start_col, &end_row, null));
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 0, &start_row, &start_col, &end_row, &end_col));
    try std.testing.expect(!soup.soup_find_word(&grid, "A", soup.k_soup_max_word_chars + 1, &start_row, &start_col, &end_row, &end_col));

    grid.row_count = 0;
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, &start_row, &start_col, &end_row, &end_col));
    grid.row_count = soup.k_soup_max_grid_rows + 1;
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, &start_row, &start_col, &end_row, &end_col));
    grid.row_count = 1;
    grid.col_count = 0;
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, &start_row, &start_col, &end_row, &end_col));
    grid.col_count = soup.k_soup_max_grid_cols + 1;
    try std.testing.expect(!soup.soup_find_word(&grid, "A", 1, &start_row, &start_col, &end_row, &end_col));
    grid.col_count = 1;
    try std.testing.expect(!soup.soup_find_word(&grid, "Z", 1, &start_row, &start_col, &end_row, &end_col));

    var buf: [capture_buf_cap]u8 = @splat(0);
    var stream: c.ra8_io_stream_t = .{ .iface = null, .ctx = null };
    var ram_state: c.ra8_io_stream_ram_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_stream_ram_init(&stream, &ram_state, &buf, buf.len - 1));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, soup.soup_init(null));

    const sample = "3x3\nA B C\nD E F\nG H I\nABC\n";
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, soup.soup_solve(null, sample.ptr, 10, &stream));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, soup.soup_solve(&s_test_ctx, null, 10, &stream));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, soup.soup_solve(&s_test_ctx, sample.ptr, 10, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, soup.soup_solve(&s_test_ctx, sample.ptr, 0, &stream));

    const invalid_dim = "999x999\nA\n";
    try std.testing.expectEqual(c.k_ra8_err_range_check_failed, soup.soup_solve(&s_test_ctx, invalid_dim.ptr, invalid_dim.len, &stream));

    const bad_dimensions = [_][]const u8{
        "x1\nA\n",
        "1-1\nA\n",
        "1x\nA\n",
        "0x1\nA\n",
        "129x1\nA\n",
        "1x0\nA\n",
        "1x129\nA\n",
    };
    for (bad_dimensions) |bad| {
        try std.testing.expect(soup.soup_solve(&s_test_ctx, bad.ptr, @intCast(bad.len), &stream) != c.k_ra8_ok);
    }

    const blank_word = "1x1\nA\n \nZ\n";
    try std.testing.expectEqual(c.k_ra8_ok, soup.soup_solve(&s_test_ctx, blank_word.ptr, blank_word.len, &stream));

    const row_too_short = "3x3\nA B\nD E F\nG H I\nABC\n";
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, soup.soup_solve(&s_test_ctx, row_too_short.ptr, row_too_short.len, &stream));

    const row_too_long = "3x3\nA B C D\nD E F\nG H I\nABC\n";
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, soup.soup_solve(&s_test_ctx, row_too_long.ptr, row_too_long.len, &stream));
}
