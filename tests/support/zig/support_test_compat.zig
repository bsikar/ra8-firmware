//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/support/zig/*`
//! (`ra8_c6link_model_test.zig`, `fw_os_host_test.zig`, `fw_if_fs_contract_test.zig`,
//! `fw_if_fs_cursor_test.zig`).

const common = @import("ui_common_compat");

// ---- fw_core.err -----------------------------------------------------------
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
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;

// ---- fw_os & fw_os_host_test -----------------------------------------------
pub const K_FW_OS_THREAD_STORAGE_WORDS: usize = 32;
pub const K_FW_OS_MUTEX_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_SEM_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_QUEUE_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_WAIT_FOREVER: u32 = 0xFFFF_FFFF;
pub const K_FW_OS_NO_WAIT: u32 = 0;

pub const fw_os_priority_t = u8;
pub const k_fw_os_priority_idle: fw_os_priority_t = 0;
pub const k_fw_os_priority_low: fw_os_priority_t = 1;
pub const k_fw_os_priority_normal: fw_os_priority_t = 2;
pub const k_fw_os_priority_high: fw_os_priority_t = 3;

pub const fw_os_thread_t = extern struct {
    storage: [K_FW_OS_THREAD_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_mutex_t = extern struct {
    storage: [K_FW_OS_MUTEX_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_sem_t = extern struct {
    storage: [K_FW_OS_SEM_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_irq_key_t = u32;

pub const fw_os_thread_cfg_t = extern struct {
    name: [*c]const u8 = null,
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: fw_os_priority_t = 0,
};

pub const k_fw_os_host_test_max_threads: u32 = 4;

pub const fw_os_host_test_call_t = u32;
pub const k_fw_os_host_test_call_none: fw_os_host_test_call_t = 0;
pub const k_fw_os_host_test_call_thread_create: fw_os_host_test_call_t = 1;
pub const k_fw_os_host_test_call_thread_delete: fw_os_host_test_call_t = 2;
pub const k_fw_os_host_test_call_mutex_init: fw_os_host_test_call_t = 3;
pub const k_fw_os_host_test_call_mutex_deinit: fw_os_host_test_call_t = 4;
pub const k_fw_os_host_test_call_mutex_lock: fw_os_host_test_call_t = 5;
pub const k_fw_os_host_test_call_mutex_unlock: fw_os_host_test_call_t = 6;
pub const k_fw_os_host_test_call_sem_init: fw_os_host_test_call_t = 7;
pub const k_fw_os_host_test_call_sem_deinit: fw_os_host_test_call_t = 8;
pub const k_fw_os_host_test_call_sem_take: fw_os_host_test_call_t = 9;
pub const k_fw_os_host_test_call_sem_give: fw_os_host_test_call_t = 10;

// ---- fw_c6link -------------------------------------------------------------
pub const k_ra8_c6link_frame_bytes: u16 = 1600;
pub const k_ra8_c6link_mac_bytes: u16 = 6;
pub const k_ra8_c6link_ssid_max: u16 = 32;
pub const k_ra8_c6link_pass_max: u8 = 64;
pub const k_ra8_c6link_dma_align: u16 = 64;
pub const k_ra8_c6link_announce_transfers: u16 = 8;

pub const fw_c6link_event_kind_t = u8;

pub const fw_c6link_transport_t = extern struct {
    transfer: ?*const fn (?*anyopaque, [*c]const u8, [*c]u8, u16) callconv(.c) ra8_err_t = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const fw_c6link_mac_t = extern struct {
    octet: [k_ra8_c6link_mac_bytes]u8 = @splat(0),
};

pub const fw_c6link_fw_version_t = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = @splat(0),
    target_len: u8 = 0,
};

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

pub const fw_c6link_event_cb_t = ?*const fn (?*anyopaque, [*c]const fw_c6link_event_t) callconv(.c) void;
pub const fw_c6link_rx_cb_t = ?*const fn (?*anyopaque, [*c]const u8, u16) callconv(.c) void;
pub const fw_c6link_take_fn_t = ?*const fn (?*anyopaque, ?*const anyopaque) callconv(.c) ra8_err_t;

pub const fw_c6link_cfg_t = extern struct {
    transport: fw_c6link_transport_t = .{},
    arena: [*c]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: fw_c6link_event_cb_t = null,
    rx_cb: fw_c6link_rx_cb_t = null,
    cb_ctx: ?*anyopaque = null,
};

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
    transport: fw_c6link_transport_t align(k_ra8_c6link_dma_align) = .{},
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
    stats: [*c]fw_c6link_stats_t = null,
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

pub extern fn fw_c6link_open(link: ?*fw_c6link_t, cfg: ?*const fw_c6link_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_await_ready(link: ?*fw_c6link_t, max_transfers: u16, out_ver: ?*fw_c6link_fw_version_t) callconv(.c) ra8_err_t;

// ---- fw_if_fs & fw_if_fs_ra8_vfs -------------------------------------------
pub const k_fw_fs_path_cap: u16 = 512;

pub const fw_fs_node_type_t = u8;
pub const k_fw_fs_node_none: fw_fs_node_type_t = 0;
pub const k_fw_fs_node_file: fw_fs_node_type_t = 1;
pub const k_fw_fs_node_directory: fw_fs_node_type_t = 2;
pub const k_fw_fs_node_symlink: fw_fs_node_type_t = 3;
pub const k_fw_fs_node_other: fw_fs_node_type_t = 4;

pub const fw_fs_open_mode_t = u8;
pub const k_fw_fs_open_read: fw_fs_open_mode_t = 0;
pub const k_fw_fs_open_write_truncate: fw_fs_open_mode_t = 1;
pub const k_fw_fs_open_append: fw_fs_open_mode_t = 2;
pub const k_fw_fs_open_create_new: fw_fs_open_mode_t = 3;

pub const fw_fs_transaction_policy_t = u8;
pub const k_fw_fs_txn_create_new: fw_fs_transaction_policy_t = 0;
pub const k_fw_fs_txn_replace_atomic: fw_fs_transaction_policy_t = 1;

pub const fw_fs_capability_t = u32;
pub const k_fw_fs_cap_namespace: fw_fs_capability_t = 1 << 0;
pub const k_fw_fs_cap_stream: fw_fs_capability_t = 1 << 1;
pub const k_fw_fs_cap_space_query: fw_fs_capability_t = 1 << 2;
pub const k_fw_fs_cap_same_volume_rename: fw_fs_capability_t = 1 << 3;
pub const k_fw_fs_cap_atomic_replace: fw_fs_capability_t = 1 << 4;
pub const k_fw_fs_cap_atomic_noreplace: fw_fs_capability_t = 1 << 5;
pub const k_fw_fs_cap_create_exclusive: fw_fs_capability_t = 1 << 6;
pub const k_fw_fs_cap_file_sync: fw_fs_capability_t = 1 << 7;
pub const k_fw_fs_cap_durable_file_sync: fw_fs_capability_t = 1 << 8;
pub const k_fw_fs_cap_durable_directory_sync: fw_fs_capability_t = 1 << 9;
pub const k_fw_fs_cap_transactions: fw_fs_capability_t = 1 << 10;
pub const k_fw_fs_cap_symlinks: fw_fs_capability_t = 1 << 11;
pub const k_fw_fs_cap_rejects_symlink_walk: fw_fs_capability_t = 1 << 12;
pub const k_fw_fs_cap_case_sensitive: fw_fs_capability_t = 1 << 13;
pub const k_fw_fs_cap_removable_media: fw_fs_capability_t = 1 << 14;
pub const k_fw_fs_cap_thread_safe: fw_fs_capability_t = 1 << 15;
pub const k_fw_fs_cap_created_time: fw_fs_capability_t = 1 << 16;
pub const k_fw_fs_cap_modified_time: fw_fs_capability_t = 1 << 17;
pub const k_fw_fs_cap_accessed_time: fw_fs_capability_t = 1 << 18;

pub const fw_fs_caps_t = extern struct {
    max_file_bytes: u64 = 0,
    flags: u32 = 0,
    file_workspace_bytes: u32 = 0,
    directory_workspace_bytes: u32 = 0,
    transaction_workspace_bytes: u32 = 0,
    path_max_bytes: u16 = 0,
    name_max_bytes: u16 = 0,
    max_open_files: u16 = 0,
    max_open_directories: u16 = 0,
    file_workspace_align: u8 = 0,
    directory_workspace_align: u8 = 0,
    transaction_workspace_align: u8 = 0,
};

pub const fw_fs_datetime_t = extern struct {
    nanosecond: u32 = 0,
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

pub const fw_fs_timestamp_t = extern struct {
    value: fw_fs_datetime_t = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

pub const fw_fs_stat_t = extern struct {
    size_bytes: u64 = 0,
    created: fw_fs_timestamp_t = .{},
    modified: fw_fs_timestamp_t = .{},
    accessed: fw_fs_timestamp_t = .{},
    type: fw_fs_node_type_t = 0,
    exists: bool = false,
};

pub const fw_fs_dirent_t = extern struct {
    name: [*c]const u8 = null,
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    type: fw_fs_node_type_t = 0,
};

pub const fw_fs_dirent_value_t = extern struct {
    name: [k_fw_fs_path_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    type: fw_fs_node_type_t = 0,
};

pub const fw_fs_space_t = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
};

pub const fw_fs_list_fn_t = ?*const fn (?*anyopaque, [*c]const fw_fs_dirent_t, [*c]bool) callconv(.c) ra8_err_t;
pub const fw_fs_validate_fn_t = ?*const fn (?*anyopaque, [*c]fw_fs_file_t) callconv(.c) ra8_err_t;

pub const fw_fs_namespace_iface_t = extern struct {
    stat: ?*const fn (?*anyopaque, [*c]const u8, [*c]fw_fs_stat_t) callconv(.c) ra8_err_t = null,
    listdir: ?*const fn (?*anyopaque, [*c]const u8, u32, fw_fs_list_fn_t, ?*anyopaque, [*c]u32, [*c]bool) callconv(.c) ra8_err_t = null,
    dir_open: ?*const fn (?*anyopaque, [*c]const u8, ?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    dir_next: ?*const fn (?*anyopaque, ?*anyopaque, [*c]fw_fs_dirent_value_t, [*c]bool) callconv(.c) ra8_err_t = null,
    dir_close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
    mkdir: ?*const fn (?*anyopaque, [*c]const u8) callconv(.c) ra8_err_t = null,
    unlink: ?*const fn (?*anyopaque, [*c]const u8) callconv(.c) ra8_err_t = null,
    rmdir: ?*const fn (?*anyopaque, [*c]const u8) callconv(.c) ra8_err_t = null,
    rename: ?*const fn (?*anyopaque, [*c]const u8, [*c]const u8, bool) callconv(.c) ra8_err_t = null,
    space: ?*const fn (?*anyopaque, [*c]fw_fs_space_t) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_stream_iface_t = extern struct {
    open: ?*const fn (?*anyopaque, [*c]const u8, fw_fs_open_mode_t, ?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, [*c]u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*c]const u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) ra8_err_t = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque, [*c]u64) callconv(.c) ra8_err_t = null,
    size: ?*const fn (?*anyopaque, ?*anyopaque, [*c]u64) callconv(.c) ra8_err_t = null,
    sync: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_transaction_iface_t = extern struct {
    begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, [*c]const u8, fw_fs_transaction_policy_t) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*c]const u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) ra8_err_t = null,
    validate: ?*const fn (?*anyopaque, ?*anyopaque, fw_fs_validate_fn_t, ?*anyopaque) callconv(.c) ra8_err_t = null,
    commit: ?*const fn (?*anyopaque, ?*anyopaque, [*c]bool) callconv(.c) ra8_err_t = null,
    abort: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_namespace_t = extern struct {
    iface: [*c]const fw_fs_namespace_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_stream_port_t = extern struct {
    iface: [*c]const fw_fs_stream_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_transaction_port_t = extern struct {
    iface: [*c]const fw_fs_transaction_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_t = extern struct {
    names: fw_fs_namespace_t = .{},
    streams: fw_fs_stream_port_t = .{},
    transactions: fw_fs_transaction_port_t = .{},
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_file_t = extern struct {
    iface: [*c]const fw_fs_stream_iface_t = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

pub const fw_fs_dir_t = extern struct {
    iface: [*c]const fw_fs_namespace_iface_t = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    caps: fw_fs_caps_t = .{},
    is_open: bool = false,
};

pub const fw_fs_transaction_t = extern struct {
    iface: [*c]const fw_fs_transaction_iface_t = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    active: bool = false,
    validated: bool = false,
};

pub const k_ra8_io_vfs_name_max: u8 = 16;
pub const k_fw_fs_ra8_vfs_full_path_cap: u16 = k_fw_fs_path_cap + k_ra8_io_vfs_name_max + 2;

pub const ra8_fs_type_t = u8;
pub const ra8_fs_backend_t = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, [*c]u8) callconv(.c) ra8_err_t = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, [*c]const u8) callconv(.c) ra8_err_t = null,
    get_capacity: ?*const fn (?*anyopaque, [*c]u64, [*c]u32) callconv(.c) ra8_err_t = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fs_mount_t = extern struct {
    backend: ra8_fs_backend_t = .{},
    type: ra8_fs_type_t = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    num_fats: u32 = 0,
    root_entries: u32 = 0,
    total_sectors: u64 = 0,
    fat_size_sectors: u32 = 0,
    root_cluster: u32 = 0,
    first_fat_lba: u64 = 0,
    first_root_lba: u64 = 0,
    first_data_lba: u64 = 0,
    count_of_clusters: u32 = 0,
    partition_base_lba: u64 = 0,
    in_use: u8 = 0,
    exfat_upcase_ok: u8 = 0,
};

pub const fw_fs_ra8_vfs_cfg_t = extern struct {
    mount_name: [*c]const u8 = null,
    mount: ?*ra8_fs_mount_t = null,
    removable_media: bool = false,
};

pub const fw_fs_ra8_vfs_state_t = extern struct {
    mount_name: [k_ra8_io_vfs_name_max]u8 = @splat(0),
    path_a: [k_fw_fs_ra8_vfs_full_path_cap]u8 = @splat(0),
    path_b: [k_fw_fs_ra8_vfs_full_path_cap]u8 = @splat(0),
    mount: ?*ra8_fs_mount_t = null,
    directory_workspace_bytes: u32 = 0,
    transaction_id: u32 = 0,
    max_open_directories: u16 = 0,
    directory_workspace_align: u8 = 0,
    removable_media: bool = false,
};

pub extern fn fw_fs_bind(out: ?*fw_fs_t, namespace_iface: ?*const fw_fs_namespace_iface_t, stream_iface: ?*const fw_fs_stream_iface_t, transaction_iface: ?*const fw_fs_transaction_iface_t, ctx: ?*anyopaque, caps: ?*const fw_fs_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_get_caps(fs: ?*const fw_fs_t, out: ?*fw_fs_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_stat(names: ?*const fw_fs_namespace_t, path: [*c]const u8, out: ?*fw_fs_stat_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_listdir(names: ?*const fw_fs_namespace_t, path: [*c]const u8, max_entries: u32, callback: fw_fs_list_fn_t, callback_ctx: ?*anyopaque, out_count: ?*u32, out_complete: ?*bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_dir_open(names: ?*const fw_fs_namespace_t, path: [*c]const u8, directory: ?*fw_fs_dir_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_dir_next(directory: ?*fw_fs_dir_t, out: ?*fw_fs_dirent_value_t, out_entry: ?*bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_dir_close(directory: ?*fw_fs_dir_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_mkdir(names: ?*const fw_fs_namespace_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_unlink(names: ?*const fw_fs_namespace_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_rmdir(names: ?*const fw_fs_namespace_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_rename(names: ?*const fw_fs_namespace_t, old_path: [*c]const u8, new_path: [*c]const u8, replace: bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_space(names: ?*const fw_fs_namespace_t, out: ?*fw_fs_space_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_open(streams: ?*const fw_fs_stream_port_t, path: [*c]const u8, mode: fw_fs_open_mode_t, file: ?*fw_fs_file_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_read(file: ?*fw_fs_file_t, dst: [*c]u8, cap: u32, out_read: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_write(file: ?*fw_fs_file_t, source: [*c]const u8, length: u32, out_written: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_seek(file: ?*fw_fs_file_t, absolute_offset: u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_tell(file: ?*fw_fs_file_t, out_offset: ?*u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_file_size(file: ?*fw_fs_file_t, out_size: ?*u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_sync(file: ?*fw_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_close(file: ?*fw_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_begin(port: ?*const fw_fs_transaction_port_t, destination: [*c]const u8, policy: fw_fs_transaction_policy_t, transaction: ?*fw_fs_transaction_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_write(transaction: ?*fw_fs_transaction_t, source: [*c]const u8, length: u32, out_written: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_seek(transaction: ?*fw_fs_transaction_t, absolute_offset: u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_validate(transaction: ?*fw_fs_transaction_t, validator: fw_fs_validate_fn_t, validator_ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_commit(transaction: ?*fw_fs_transaction_t, out_published: ?*bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_abort(transaction: ?*fw_fs_transaction_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_ra8_vfs_init(out: ?*fw_fs_t, state: ?*fw_fs_ra8_vfs_state_t, cfg: ?*const fw_fs_ra8_vfs_cfg_t) callconv(.c) ra8_err_t;
