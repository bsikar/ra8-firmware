//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/support/zig/*`
//! (`ra8_c6link_model.zig`, `fw_os_host.zig`, `fw_if_fs_contract.zig`,
//! `fw_if_fs_cursor.zig`).

const common = @import("host_common_api");
const fw_c6link = @import("fw_c6link");

// ---- fw_core.err -----------------------------------------------------------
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

pub const FwOsPriority = u8;
pub const k_fw_os_priority_idle: FwOsPriority = 0;
pub const k_fw_os_priority_low: FwOsPriority = 1;
pub const k_fw_os_priority_normal: FwOsPriority = 2;
pub const k_fw_os_priority_high: FwOsPriority = 3;

pub const FwOsThread = extern struct {
    storage: [K_FW_OS_THREAD_STORAGE_WORDS]u64 = @splat(0),
};

pub const FwOsMutex = extern struct {
    storage: [K_FW_OS_MUTEX_STORAGE_WORDS]u64 = @splat(0),
};

pub const FwOsSem = extern struct {
    storage: [K_FW_OS_SEM_STORAGE_WORDS]u64 = @splat(0),
};

pub const FwOsIrqKey = u32;

pub const FwOsThreadCfg = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: FwOsPriority = 0,
};

pub const k_fw_os_host_test_max_threads: u32 = 4;

pub const FwOsHostTestCall = u32;
pub const k_fw_os_host_test_call_none: FwOsHostTestCall = 0;
pub const k_fw_os_host_test_call_thread_create: FwOsHostTestCall = 1;
pub const k_fw_os_host_test_call_thread_delete: FwOsHostTestCall = 2;
pub const k_fw_os_host_test_call_mutex_init: FwOsHostTestCall = 3;
pub const k_fw_os_host_test_call_mutex_deinit: FwOsHostTestCall = 4;
pub const k_fw_os_host_test_call_mutex_lock: FwOsHostTestCall = 5;
pub const k_fw_os_host_test_call_mutex_unlock: FwOsHostTestCall = 6;
pub const k_fw_os_host_test_call_sem_init: FwOsHostTestCall = 7;
pub const k_fw_os_host_test_call_sem_deinit: FwOsHostTestCall = 8;
pub const k_fw_os_host_test_call_sem_take: FwOsHostTestCall = 9;
pub const k_fw_os_host_test_call_sem_give: FwOsHostTestCall = 10;

// ---- fw_c6link -------------------------------------------------------------
pub const k_ra8_c6link_frame_bytes: u16 = 1600;
pub const k_ra8_c6link_mac_bytes: u16 = 6;
pub const k_ra8_c6link_ssid_max: u16 = 32;
pub const k_ra8_c6link_pass_max: u8 = 64;
pub const k_ra8_c6link_dma_align: u16 = 64;
pub const k_ra8_c6link_announce_transfers: u16 = 8;

pub const FwC6linkEventKind = u8;

pub const FwC6linkTransport = extern struct {
    transfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u16) callconv(.c) Ra8Err = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const FwC6linkMac = extern struct {
    octet: [k_ra8_c6link_mac_bytes]u8 = @splat(0),
};

pub const FwC6linkFwVersion = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = @splat(0),
    target_len: u8 = 0,
};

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

pub const FwC6linkEventCb = ?*const fn (?*anyopaque, ?*const FwC6linkEvent) callconv(.c) void;
pub const FwC6linkRxCb = ?*const fn (?*anyopaque, ?[*]const u8, u16) callconv(.c) void;
pub const FwC6linkTakeFn = ?*const fn (?*anyopaque, ?*const anyopaque) callconv(.c) Ra8Err;

pub const FwC6linkCfg = extern struct {
    transport: FwC6linkTransport = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: FwC6linkEventCb = null,
    rx_cb: FwC6linkRxCb = null,
    cb_ctx: ?*anyopaque = null,
};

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
    transport: FwC6linkTransport align(k_ra8_c6link_dma_align) = .{},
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

pub fn fw_c6link_open(link: ?*FwC6link, cfg: ?*const FwC6linkCfg) Ra8Err {
    return fw_c6link.abi.fw_c6link_open(link, cfg);
}
pub fn fw_c6link_await_ready(link: ?*FwC6link, max_transfers: u16, out_ver: ?*FwC6linkFwVersion) Ra8Err {
    return fw_c6link.abi.fw_c6link_await_ready(link, max_transfers, out_ver);
}

// ---- fw_if_fs & fw_if_fs_ra8_vfs -------------------------------------------
pub const k_fw_fs_path_cap: u16 = 512;

pub const FwFsNodeType = u8;
pub const k_fw_fs_node_none: FwFsNodeType = 0;
pub const k_fw_fs_node_file: FwFsNodeType = 1;
pub const k_fw_fs_node_directory: FwFsNodeType = 2;
pub const k_fw_fs_node_symlink: FwFsNodeType = 3;
pub const k_fw_fs_node_other: FwFsNodeType = 4;

pub const FwFsOpenMode = u8;
pub const k_fw_fs_open_read: FwFsOpenMode = 0;
pub const k_fw_fs_open_write_truncate: FwFsOpenMode = 1;
pub const k_fw_fs_open_append: FwFsOpenMode = 2;
pub const k_fw_fs_open_create_new: FwFsOpenMode = 3;

pub const FwFsTransactionPolicy = u8;
pub const k_fw_fs_txn_create_new: FwFsTransactionPolicy = 0;
pub const k_fw_fs_txn_replace_atomic: FwFsTransactionPolicy = 1;

pub const FwFsCapability = u32;
pub const k_fw_fs_cap_namespace: FwFsCapability = 1 << 0;
pub const k_fw_fs_cap_stream: FwFsCapability = 1 << 1;
pub const k_fw_fs_cap_space_query: FwFsCapability = 1 << 2;
pub const k_fw_fs_cap_same_volume_rename: FwFsCapability = 1 << 3;
pub const k_fw_fs_cap_atomic_replace: FwFsCapability = 1 << 4;
pub const k_fw_fs_cap_atomic_noreplace: FwFsCapability = 1 << 5;
pub const k_fw_fs_cap_create_exclusive: FwFsCapability = 1 << 6;
pub const k_fw_fs_cap_file_sync: FwFsCapability = 1 << 7;
pub const k_fw_fs_cap_durable_file_sync: FwFsCapability = 1 << 8;
pub const k_fw_fs_cap_durable_directory_sync: FwFsCapability = 1 << 9;
pub const k_fw_fs_cap_transactions: FwFsCapability = 1 << 10;
pub const k_fw_fs_cap_symlinks: FwFsCapability = 1 << 11;
pub const k_fw_fs_cap_rejects_symlink_walk: FwFsCapability = 1 << 12;
pub const k_fw_fs_cap_case_sensitive: FwFsCapability = 1 << 13;
pub const k_fw_fs_cap_removable_media: FwFsCapability = 1 << 14;
pub const k_fw_fs_cap_thread_safe: FwFsCapability = 1 << 15;
pub const k_fw_fs_cap_created_time: FwFsCapability = 1 << 16;
pub const k_fw_fs_cap_modified_time: FwFsCapability = 1 << 17;
pub const k_fw_fs_cap_accessed_time: FwFsCapability = 1 << 18;

pub const FwFsCaps = extern struct {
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

pub const FwFsDatetime = extern struct {
    nanosecond: u32 = 0,
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

pub const FwFsTimestamp = extern struct {
    value: FwFsDatetime = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

pub const FwFsStat = extern struct {
    size_bytes: u64 = 0,
    created: FwFsTimestamp = .{},
    modified: FwFsTimestamp = .{},
    accessed: FwFsTimestamp = .{},
    type: FwFsNodeType = 0,
    exists: bool = false,
};

pub const FwFsDirent = extern struct {
    name: ?[*:0]const u8 = null,
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    type: FwFsNodeType = 0,
};

pub const FwFsDirentValue = extern struct {
    name: [k_fw_fs_path_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    type: FwFsNodeType = 0,
};

pub const FwFsSpace = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
};

pub const FwFsListFn = ?*const fn (?*anyopaque, ?*const FwFsDirent, ?*bool) callconv(.c) Ra8Err;
pub const FwFsValidateFn = ?*const fn (?*anyopaque, ?*FwFsFile) callconv(.c) Ra8Err;

pub const FwFsNamespaceIface = extern struct {
    stat: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*FwFsStat) callconv(.c) Ra8Err = null,
    listdir: ?*const fn (?*anyopaque, ?[*:0]const u8, u32, FwFsListFn, ?*anyopaque, ?*u32, ?*bool) callconv(.c) Ra8Err = null,
    dir_open: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*anyopaque, u32) callconv(.c) Ra8Err = null,
    dir_next: ?*const fn (?*anyopaque, ?*anyopaque, ?*FwFsDirentValue, ?*bool) callconv(.c) Ra8Err = null,
    dir_close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
    mkdir: ?*const fn (?*anyopaque, ?[*:0]const u8) callconv(.c) Ra8Err = null,
    unlink: ?*const fn (?*anyopaque, ?[*:0]const u8) callconv(.c) Ra8Err = null,
    rmdir: ?*const fn (?*anyopaque, ?[*:0]const u8) callconv(.c) Ra8Err = null,
    rename: ?*const fn (?*anyopaque, ?[*:0]const u8, ?[*:0]const u8, bool) callconv(.c) Ra8Err = null,
    space: ?*const fn (?*anyopaque, ?*FwFsSpace) callconv(.c) Ra8Err = null,
};

pub const FwFsStreamIface = extern struct {
    open: ?*const fn (?*anyopaque, ?[*:0]const u8, FwFsOpenMode, ?*anyopaque, u32) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, ?[*]u8, u32, ?*u32) callconv(.c) Ra8Err = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, ?[*]const u8, u32, ?*u32) callconv(.c) Ra8Err = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) Ra8Err = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque, ?*u64) callconv(.c) Ra8Err = null,
    size: ?*const fn (?*anyopaque, ?*anyopaque, ?*u64) callconv(.c) Ra8Err = null,
    sync: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
};

pub const FwFsTransactionIface = extern struct {
    begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, ?[*]const u8, FwFsTransactionPolicy) callconv(.c) Ra8Err = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, ?[*]const u8, u32, ?*u32) callconv(.c) Ra8Err = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) Ra8Err = null,
    validate: ?*const fn (?*anyopaque, ?*anyopaque, FwFsValidateFn, ?*anyopaque) callconv(.c) Ra8Err = null,
    commit: ?*const fn (?*anyopaque, ?*anyopaque, ?*bool) callconv(.c) Ra8Err = null,
    abort: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) Ra8Err = null,
};

pub const FwFsNamespace = extern struct {
    iface: ?*const FwFsNamespaceIface = null,
    ctx: ?*anyopaque = null,
    caps: FwFsCaps = .{},
};

pub const FwFsStreamPort = extern struct {
    iface: ?*const FwFsStreamIface = null,
    ctx: ?*anyopaque = null,
    caps: FwFsCaps = .{},
};

pub const FwFsTransactionPort = extern struct {
    iface: ?*const FwFsTransactionIface = null,
    ctx: ?*anyopaque = null,
    caps: FwFsCaps = .{},
};

pub const FwFs = extern struct {
    names: FwFsNamespace = .{},
    streams: FwFsStreamPort = .{},
    transactions: FwFsTransactionPort = .{},
    caps: FwFsCaps = .{},
};

pub const FwFsFile = extern struct {
    iface: ?*const FwFsStreamIface = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

pub const FwFsDir = extern struct {
    iface: ?*const FwFsNamespaceIface = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    caps: FwFsCaps = .{},
    is_open: bool = false,
};

pub const FwFsTransaction = extern struct {
    iface: ?*const FwFsTransactionIface = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    active: bool = false,
    validated: bool = false,
};

pub const k_ra8_io_vfs_name_max: u8 = 16;
pub const k_fw_fs_ra8_vfs_full_path_cap: u16 = k_fw_fs_path_cap + k_ra8_io_vfs_name_max + 2;

pub const Ra8FsType = u8;
pub const Ra8FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) Ra8Err = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) Ra8Err = null,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) Ra8Err = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsMount = extern struct {
    backend: Ra8FsBackend = .{},
    type: Ra8FsType = 0,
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

pub const FwFsRa8VfsCfg = extern struct {
    mount_name: ?[*:0]const u8 = null,
    mount: ?*Ra8FsMount = null,
    removable_media: bool = false,
};

pub const FwFsRa8VfsState = extern struct {
    mount_name: [k_ra8_io_vfs_name_max]u8 = @splat(0),
    path_a: [k_fw_fs_ra8_vfs_full_path_cap]u8 = @splat(0),
    path_b: [k_fw_fs_ra8_vfs_full_path_cap]u8 = @splat(0),
    mount: ?*Ra8FsMount = null,
    directory_workspace_bytes: u32 = 0,
    transaction_id: u32 = 0,
    max_open_directories: u16 = 0,
    directory_workspace_align: u8 = 0,
    removable_media: bool = false,
};

pub extern fn fw_fs_bind(out: ?*FwFs, namespace_iface: ?*const FwFsNamespaceIface, stream_iface: ?*const FwFsStreamIface, transaction_iface: ?*const FwFsTransactionIface, ctx: ?*anyopaque, caps: ?*const FwFsCaps) callconv(.c) Ra8Err;
pub extern fn fw_fs_get_caps(fs: ?*const FwFs, out: ?*FwFsCaps) callconv(.c) Ra8Err;
pub extern fn fw_fs_stat(names: ?*const FwFsNamespace, path: ?[*:0]const u8, out: ?*FwFsStat) callconv(.c) Ra8Err;
pub extern fn fw_fs_listdir(names: ?*const FwFsNamespace, path: ?[*:0]const u8, max_entries: u32, callback: FwFsListFn, callback_ctx: ?*anyopaque, out_count: ?*u32, out_complete: ?*bool) callconv(.c) Ra8Err;
pub extern fn fw_fs_dir_open(names: ?*const FwFsNamespace, path: ?[*:0]const u8, directory: ?*FwFsDir, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) Ra8Err;
pub extern fn fw_fs_dir_next(directory: ?*FwFsDir, out: ?*FwFsDirentValue, out_entry: ?*bool) callconv(.c) Ra8Err;
pub extern fn fw_fs_dir_close(directory: ?*FwFsDir) callconv(.c) Ra8Err;
pub extern fn fw_fs_mkdir(names: ?*const FwFsNamespace, path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn fw_fs_unlink(names: ?*const FwFsNamespace, path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn fw_fs_rmdir(names: ?*const FwFsNamespace, path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn fw_fs_rename(names: ?*const FwFsNamespace, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8, replace: bool) callconv(.c) Ra8Err;
pub extern fn fw_fs_space(names: ?*const FwFsNamespace, out: ?*FwFsSpace) callconv(.c) Ra8Err;
pub extern fn fw_fs_open(streams: ?*const FwFsStreamPort, path: ?[*:0]const u8, mode: FwFsOpenMode, file: ?*FwFsFile, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) Ra8Err;
pub extern fn fw_fs_read(file: ?*FwFsFile, dst: ?[*]u8, cap: u32, out_read: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_fs_write(file: ?*FwFsFile, source: ?[*]const u8, length: u32, out_written: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_fs_seek(file: ?*FwFsFile, absolute_offset: u64) callconv(.c) Ra8Err;
pub extern fn fw_fs_tell(file: ?*FwFsFile, out_offset: ?*u64) callconv(.c) Ra8Err;
pub extern fn fw_fs_file_size(file: ?*FwFsFile, out_size: ?*u64) callconv(.c) Ra8Err;
pub extern fn fw_fs_sync(file: ?*FwFsFile) callconv(.c) Ra8Err;
pub extern fn fw_fs_close(file: ?*FwFsFile) callconv(.c) Ra8Err;
pub extern fn fw_fs_transaction_begin(port: ?*const FwFsTransactionPort, destination: ?[*:0]const u8, policy: FwFsTransactionPolicy, transaction: ?*FwFsTransaction, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) Ra8Err;
pub extern fn fw_fs_transaction_write(transaction: ?*FwFsTransaction, source: ?[*]const u8, length: u32, out_written: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_fs_transaction_seek(transaction: ?*FwFsTransaction, absolute_offset: u64) callconv(.c) Ra8Err;
pub extern fn fw_fs_transaction_validate(transaction: ?*FwFsTransaction, validator: FwFsValidateFn, validator_ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn fw_fs_transaction_commit(transaction: ?*FwFsTransaction, out_published: ?*bool) callconv(.c) Ra8Err;
pub extern fn fw_fs_transaction_abort(transaction: ?*FwFsTransaction) callconv(.c) Ra8Err;
pub extern fn fw_fs_ra8_vfs_init(out: ?*FwFs, state: ?*FwFsRa8VfsState, cfg: ?*const FwFsRa8VfsCfg) callconv(.c) Ra8Err;
