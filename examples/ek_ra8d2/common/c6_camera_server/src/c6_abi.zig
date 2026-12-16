//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig C ABI declarations for `ra8_c6_camera_server`.
//! Replaces `@import("translate_c")` with verified extern structs, constants,
//! and extern function prototypes matching the C ABI headers in `libs/`.

pub const ra8_err_t = u16;
pub const ULONG = c_ulong;
pub const UINT = c_uint;
pub const CHAR = u8;
pub const UCHAR = u8;
pub const VOID = void;

pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_invalid_state: ra8_err_t = 0x104;
pub const k_ra8_err_timeout: ra8_err_t = 0x108;
pub const k_ra8_err_no_data: ra8_err_t = 0x10A;
pub const k_ra8_err_not_initialized: ra8_err_t = 0x10F;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;

pub extern fn ra8_err_to_str(err: ra8_err_t) callconv(.c) [*:0]const u8;

// ---------------------------------------------------------------------------
// c6_camera_server.h constants and structs
// ---------------------------------------------------------------------------

pub const k_c6_cam_uart_baud: u32 = 115200;
pub const k_c6_cam_sck_hz: u32 = 10000000;
pub const k_c6_cam_edge_poll_ms: u16 = 2;
pub const k_c6_cam_boot_wait_ms: u32 = 200;
pub const k_c6_cam_assoc_polls: usize = 200;
pub const k_c6_cam_assoc_gap_ms: ULONG = 50;
pub const k_c6_cam_dhcp_wait_ms: u32 = 25000;
pub const k_c6_cam_worker_stack: usize = 12288;
pub const k_c6_cam_worker_prio: UINT = 8;
pub const k_c6_cam_arena_bytes: usize = 4096;
pub const k_c6_cam_http_port: UINT = 80;
pub const k_c6_cam_http_chunk: u32 = 1400;
pub const k_c6_cam_request_max: usize = 512;
pub const k_c6_cam_tcp_window: ULONG = 4096;
pub const k_c6_cam_listen_backlog: UINT = 1;
pub const k_c6_cam_stream_frames: u32 = 1024;
pub const k_c6_cam_net_pkt_payload: u32 = 1568;
pub const k_c6_cam_net_pool_bytes: usize = 49152;
pub const k_c6_cam_net_ip_stack: usize = 2048;
pub const k_c6_cam_net_arp_bytes: usize = 1040;
pub const k_c6_cam_net_ip_prio: u32 = 3;

pub const c6_cam_lease_t = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

pub const c6_cam_frame_timing_t = extern struct {
    timestamp_ms: u32 = 0,
    capture_ms: u32 = 0,
    convert_ms: u32 = 0,
    encode_ms: u32 = 0,
};

pub extern fn c6_cam_camera_init() callconv(.c) ra8_err_t;
pub extern fn c6_cam_camera_capture_jpeg(
    out_jpeg: ?*?*const u8,
    out_bytes: ?*u32,
    out_timing: ?*c6_cam_frame_timing_t,
) callconv(.c) ra8_err_t;
pub extern fn c6_cam_camera_description() callconv(.c) [*:0]const u8;
pub extern fn c6_cam_camera_report_last_error() callconv(.c) void;
pub extern fn c6_cam_audio_start() callconv(.c) ra8_err_t;
pub extern fn c6_cam_audio_snapshot_wav(
    out_wav: ?*?*const u8,
    out_bytes: ?*u32,
    out_timestamp_ms: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn c6_cam_net_up(
    link: ?*fw_c6link_t,
    mac: ?*const fw_c6link_mac_t,
    out: ?*c6_cam_lease_t,
) callconv(.c) ra8_err_t;
pub extern fn c6_cam_http_serve() callconv(.c) void;

// ---------------------------------------------------------------------------
// Board, time, ISR, SDRAM
// ---------------------------------------------------------------------------

pub const k_ra8_board_pmod1_sci_channel: u8 = 2;

pub const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

pub const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub extern fn ra8_board_bringup(
    cfg: ?*const ra8_board_bringup_cfg_t,
    out: ?*ra8_board_bringup_out_t,
) callconv(.c) ra8_err_t;
pub extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) ra8_err_t;
pub extern fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) ra8_err_t;
pub extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
pub extern fn ra8_isr_init() callconv(.c) ra8_err_t;
pub extern fn ra8_isr_globals_enable() callconv(.c) void;
pub extern fn ra8_sdramc_init() callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// Audio & PDM
// ---------------------------------------------------------------------------

pub const k_ra8_audio_format_pcm_s32le: u8 = 1;
pub const k_ra8_pdm_hpf_h_count: usize = 2;
pub const k_ra8_pdm_comp_h_count: usize = 11;
pub const k_ra8_pdm_lpf_h1_count: usize = 20;

pub const fw_audio_buffer_t = extern struct {
    data: ?*anyopaque = null,
    capacity: u32 = 0,
};

pub const fw_audio_frame_t = extern struct {
    data: ?*const anyopaque = null,
    bytes: u32 = 0,
    sample_count: u32 = 0,
    sample_rate_hz: u32 = 0,
    timestamp_ms: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: u8 = 0,
};

pub const fw_audio_source_info_t = extern struct {
    frame_bytes: u32 = 0,
    samples_per_frame: u32 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: u8 = 0,
};

pub const fw_audio_frame_callback_t = *const fn (?*anyopaque, ?*const fw_audio_frame_t) callconv(.c) void;

pub const fw_audio_source_t = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_pdm_channel_cfg_t = extern struct {
    sinc_order: u8 = 0,
    clock_div: u8 = 0,
    sinc_dec: u8 = 0,
    sinc_range: u8 = 0,
    data_shift: u8 = 0,
    edge: u8 = 0,
    hpf_shift: u8 = 0,
    cf_shift: u8 = 0,
    lpf_shift: u8 = 0,
    rx_threshold: u8 = 0,
    hpf_s0: u16 = 0,
    hpf_k1: u16 = 0,
    hpf_h: [k_ra8_pdm_hpf_h_count]u16 = @splat(0),
    comp_h: [k_ra8_pdm_comp_h_count]u16 = @splat(0),
    lpf_h0: u16 = 0,
    lpf_h1: [k_ra8_pdm_lpf_h1_count]u16 = @splat(0),
};

pub const fw_audio_source_pdm_cfg_t = extern struct {
    pdm: ra8_pdm_channel_cfg_t = .{},
    sample_rate_hz: u32 = 0,
    samples_per_frame: u32 = 0,
    settle_ms: u32 = 0,
    discard_samples: u32 = 0,
    poll_attempts: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
    irq_priority: u8 = 0,
};

pub const fw_audio_source_pdm_state_t = extern struct {
    info: fw_audio_source_info_t = .{},
    poll_attempts: u32 = 0,
    stream_data: ?*anyopaque = null,
    stream_callback: ?fw_audio_frame_callback_t = null,
    stream_ctx: ?*anyopaque = null,
    stream_filled: u32 = 0,
    stream_timestamp_ms: u32 = 0,
    channel: u8 = 0,
    irq_priority: u8 = 0,
    initialized: bool = false,
    streaming: bool = false,
};

pub extern fn fw_audio_source_pdm_init(
    source: ?*fw_audio_source_t,
    state: ?*fw_audio_source_pdm_state_t,
    cfg: ?*const fw_audio_source_pdm_cfg_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_audio_source_stream_start(
    source: ?*fw_audio_source_t,
    buffer: ?*const fw_audio_buffer_t,
    callback: ?fw_audio_frame_callback_t,
    ctx: ?*anyopaque,
) callconv(.c) ra8_err_t;
pub extern fn fw_audio_source_stop(source: ?*fw_audio_source_t) callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// ThreadX compatibility (`tx_api.h`)
// ---------------------------------------------------------------------------

pub const TX_NO_TIME_SLICE: ULONG = 0;
pub const TX_AUTO_START: UINT = 1;
pub const TX_SUCCESS: UINT = 0x00;

pub const TX_TIMER_INTERNAL = extern struct {
    tx_timer_internal_remaining_ticks: ULONG = 0,
    tx_timer_internal_re_initialize_ticks: ULONG = 0,
    tx_timer_internal_timeout_function: ?*const fn (ULONG) callconv(.c) void = null,
    tx_timer_internal_timeout_param: ULONG = 0,
    tx_timer_internal_active_next: ?*TX_TIMER_INTERNAL = null,
    tx_timer_internal_active_previous: ?*TX_TIMER_INTERNAL = null,
};

pub const TX_THREAD = extern struct {
    tx_thread_id: ULONG = 0,
    tx_thread_run_count: ULONG = 0,
    tx_thread_stack_ptr: ?*anyopaque = null,
    tx_thread_stack_start: ?*anyopaque = null,
    tx_thread_stack_end: ?*anyopaque = null,
    tx_thread_stack_size: ULONG = 0,
    tx_thread_time_slice: ULONG = 0,
    tx_thread_new_time_slice: ULONG = 0,
    tx_thread_ready_next: ?*TX_THREAD = null,
    tx_thread_ready_previous: ?*TX_THREAD = null,
    tx_thread_name: ?[*:0]CHAR = null,
    tx_thread_priority: UINT = 0,
    tx_thread_state: UINT = 0,
    tx_thread_delayed_suspend: UINT = 0,
    tx_thread_suspending: UINT = 0,
    tx_thread_preempt_threshold: UINT = 0,
    tx_thread_entry: ?*const fn (ULONG) callconv(.c) void = null,
    tx_thread_entry_parameter: ULONG = 0,
    tx_thread_timer: TX_TIMER_INTERNAL = .{},
    tx_thread_suspend_cleanup: ?*const fn (?*TX_THREAD, ULONG) callconv(.c) void = null,
    tx_thread_suspend_control_block: ?*anyopaque = null,
    tx_thread_suspended_next: ?*TX_THREAD = null,
    tx_thread_suspended_previous: ?*TX_THREAD = null,
    tx_thread_suspend_info: ULONG = 0,
    tx_thread_additional_suspend_info: ?*anyopaque = null,
    tx_thread_suspend_option: UINT = 0,
    tx_thread_suspend_status: UINT = 0,
    tx_thread_created_next: ?*TX_THREAD = null,
    tx_thread_created_previous: ?*TX_THREAD = null,
    tx_thread_filex_ptr: ?*anyopaque = null,
    tx_thread_user_priority: UINT = 0,
    tx_thread_user_preempt_threshold: UINT = 0,
    tx_thread_inherit_priority: UINT = 0,
    tx_thread_owned_mutex_count: UINT = 0,
    tx_thread_owned_mutex_list: ?*anyopaque = null,
    ra8_tid: ULONG = 0,
    ra8_magic: ULONG = 0,
    ra8_suspend_seq: ULONG = 0,
    ra8_reserved: ULONG = 0,
};

pub extern fn _tx_initialize_kernel_enter() callconv(.c) void;
pub extern fn _tx_thread_create(
    thread_ptr: ?*TX_THREAD,
    name_ptr: ?[*:0]CHAR,
    entry_function: ?*const fn (ULONG) callconv(.c) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
) callconv(.c) UINT;
pub extern fn _tx_thread_sleep(timer_ticks: ULONG) callconv(.c) UINT;

pub const tx_kernel_enter = _tx_initialize_kernel_enter;
pub const tx_thread_create = _tx_thread_create;
pub const tx_thread_sleep = _tx_thread_sleep;

// ---------------------------------------------------------------------------
// ESP32-C6 link & ESP-Hosted port
// ---------------------------------------------------------------------------

pub const k_ra8_c6link_frame_bytes: usize = 1600;
pub const k_ra8_c6link_mac_bytes: usize = 6;
pub const k_ra8_c6link_ssid_max: usize = 32;
pub const k_ra8_c6link_pass_max: usize = 64;
pub const k_ra8_c6link_dma_align: usize = 64;
pub const k_ra8_c6link_announce_transfers: u16 = 8;

pub const k_ra8_c6link_event_boot: u8 = 0;
pub const k_ra8_c6link_event_sta_connected: u8 = 1;
pub const k_ra8_c6link_event_sta_disconnected: u8 = 2;
pub const k_ra8_c6link_event_wifi: u8 = 3;
pub const k_ra8_c6link_event_scan_done: u8 = 4;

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
    kind: u8 = 0,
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

pub const fw_c6link_transport_t = extern struct {
    transfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u16) callconv(.c) ra8_err_t = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const fw_c6link_event_cb_t = *const fn (?*anyopaque, ?*const fw_c6link_event_t) callconv(.c) void;
pub const fw_c6link_rx_cb_t = *const fn (?*anyopaque, ?[*]const u8, u16) callconv(.c) void;
pub const fw_c6link_take_fn_t = *const fn (?*anyopaque, ?*const anyopaque) callconv(.c) ra8_err_t;

pub const fw_c6link_cfg_t = extern struct {
    transport: fw_c6link_transport_t = .{},
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: ?fw_c6link_event_cb_t = null,
    rx_cb: ?fw_c6link_rx_cb_t = null,
    cb_ctx: ?*anyopaque = null,
};

pub const fw_c6link_wait_t = extern struct {
    uid: u32 = 0,
    resp_id: u32 = 0,
    take: ?fw_c6link_take_fn_t = null,
    take_ctx: ?*anyopaque = null,
    result: ra8_err_t = 0,
    armed: bool = false,
    satisfied: bool = false,
};

pub const fw_c6link_t = extern struct {
    transport: fw_c6link_transport_t = .{},
    event_cb: ?fw_c6link_event_cb_t = null,
    rx_cb: ?fw_c6link_rx_cb_t = null,
    cb_ctx: ?*anyopaque = null,
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    arena_used: u32 = 0,
    arena_last: u32 = 0,
    next_uid: u32 = 0,
    wait: fw_c6link_wait_t = .{},
    fault: fw_c6link_fault_t = .{},
    stats: ?*fw_c6link_stats_t = null,
    tx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    rx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    hci_rx_cb: ?fw_c6link_rx_cb_t = null,
    hci_ctx: ?*anyopaque = null,
    tx_len: u16 = 0,
    tx_if: u8 = 0,
    tx_pkt_type: u8 = 0,
    open: bool = false,
    boot_seen: bool = false,
    scan_done: bool = false,
};

pub const fw_c6link_sta_cfg_t = extern struct {
    ssid: [k_ra8_c6link_ssid_max + 1]u8 = @splat(0),
    pass: [k_ra8_c6link_pass_max + 1]u8 = @splat(0),
    bssid: fw_c6link_mac_t = .{},
    ssid_len: u8 = 0,
    pass_len: u8 = 0,
    channel: u8 = 0,
    bssid_set: bool = false,
};

pub const ra8_esp_hosted_port_cfg_t = extern struct {
    pclk_hz: u32 = 0,
    sck_hz: u32 = 0,
    edge_poll_ms: u16 = 0,
    sci_channel: u8 = 0,
};

pub extern fn ra8_esp_hosted_port_init(cfg: ?*const ra8_esp_hosted_port_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_esp_hosted_c6link_bind(out: ?*fw_c6link_transport_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_open(link: ?*fw_c6link_t, cfg: ?*const fw_c6link_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_await_ready(
    link: ?*fw_c6link_t,
    max_transactions: u16,
    out: ?*fw_c6link_fw_version_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_poll(
    link: ?*fw_c6link_t,
    max_transactions: u16,
    stats: ?*fw_c6link_stats_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_start(link: ?*fw_c6link_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_mac(link: ?*fw_c6link_t, out: ?*fw_c6link_mac_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_sta_cfg_set(
    cfg: ?*fw_c6link_sta_cfg_t,
    ssid: ?[*:0]const u8,
    pass: ?[*:0]const u8,
) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_join(
    link: ?*fw_c6link_t,
    cfg: ?*const fw_c6link_sta_cfg_t,
) callconv(.c) ra8_err_t;

// ---------------------------------------------------------------------------
// Wi-Fi, NetX Duo, and IP interface bring-up (`ra8_ipif`)
// ---------------------------------------------------------------------------

pub const k_ra8_wifi_mac_bytes: usize = 6;
pub const k_ra8_ipif_name_max: usize = 32;
pub const k_ra8_ipif_pkt_payload_min: u32 = 1520;

pub const fw_wifi_mac_t = extern struct {
    octet: [k_ra8_wifi_mac_bytes]u8 = @splat(0),
};

pub const fw_wifi_lease_t = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

pub const NX_SUCCESS: UINT = 0x00;
pub const NX_NOT_SUCCESSFUL: UINT = 0x43;
pub const NX_WAIT_FOREVER: ULONG = 0xFFFF_FFFF;
pub const NX_IP_NORMAL: ULONG = 0;
pub const NX_FRAGMENT_OKAY: ULONG = 0;
pub const NX_TCP_PACKET: UINT = 76;
pub const NX_IP_TIME_TO_LIVE: UINT = 128;
pub const NX_IP_PERIODIC_RATE: ULONG = 100;

pub const NX_PACKET = extern struct {
    nx_packet_pool_owner: ?*NX_PACKET_POOL = null,
    nx_packet_queue_next: ?*NX_PACKET = null,
    nx_packet_next: ?*NX_PACKET = null,
    nx_packet_last: ?*NX_PACKET = null,
    nx_packet_prepend_ptr: ?[*]UCHAR = null,
    nx_packet_append_ptr: ?[*]UCHAR = null,
    nx_packet_data_start: ?[*]UCHAR = null,
    nx_packet_data_end: ?[*]UCHAR = null,
    _nx_packet_hdr_pad: ULONG = 0,
    nx_packet_length: ULONG = 0,
    nx_packet_address: extern union {
        nx_packet_interface_ptr: ?*NX_INTERFACE,
        _align: ULONG,
    } = .{ ._align = 0 },
    _nx_packet_tail: [4]ULONG = @splat(0),
};

pub const NX_PACKET_POOL = extern struct {
    nx_packet_pool_id: ULONG = 0,
    nx_packet_pool_name: ?[*:0]CHAR = null,
    nx_packet_pool_available: ULONG = 0,
    nx_packet_pool_total: ULONG = 0,
    nx_packet_pool_payload_size: ULONG = 0,
    nx_packet_pool_start: ?[*]UCHAR = null,
    nx_packet_pool_size: ULONG = 0,
    nx_packet_pool_available_list: ?*NX_PACKET = null,
    _nx_packet_pool_pad: [7]ULONG = @splat(0),
};

pub const NX_INTERFACE = extern struct {
    nx_interface_physical_address_msw: ULONG = 0,
    nx_interface_physical_address_lsw: ULONG = 0,
    nx_interface_ip_mtu_size: ULONG = 1500,
    nx_interface_address_mapping_needed: UINT = 1,
    nx_interface_link_up: UINT = 0,
    _nx_interface_pad: [3]ULONG = @splat(0),
};

pub const NX_IP = extern struct {
    nx_ip_default_packet_pool: ?*NX_PACKET_POOL = null,
    nx_ip_interface: [2]NX_INTERFACE = @splat(.{}),
    _nx_ip_reserved: [if (@sizeOf(usize) == 4) (3796 - @sizeOf(usize) - 2 * @sizeOf(NX_INTERFACE)) else 3700]UCHAR = @splat(0),
};

pub const NX_IP_DRIVER = extern struct {
    nx_ip_driver_command: UINT = 0,
    nx_ip_driver_ptr: ?*NX_IP = null,
    nx_ip_driver_packet: ?*NX_PACKET = null,
    nx_ip_driver_interface: ?*NX_INTERFACE = null,
    nx_ip_driver_physical_address_msw: ULONG = 0,
    nx_ip_driver_physical_address_lsw: ULONG = 0,
    nx_ip_driver_return_ptr: ?*ULONG = null,
    nx_ip_driver_status: UINT = 0,
};

pub const NX_TCP_SOCKET = extern struct {
    nx_tcp_socket_id: ULONG = 0,
    _nx_tcp_socket_reserved: [if (@sizeOf(usize) == 4) (316 - @sizeOf(ULONG)) else 512]UCHAR = @splat(0),
};

pub const NX_DHCP = extern struct {
    nx_dhcp_id: ULONG = 0,
    _nx_dhcp_reserved: [if (@sizeOf(usize) == 4) (8020 - @sizeOf(ULONG)) else 8192]UCHAR = @splat(0),
};

pub const ra8_ipif_cfg_t = extern struct {
    name: ?[*:0]const u8 = null,
    driver: ?*const fn (?*NX_IP_DRIVER) callconv(.c) void = null,
    pool_mem: ?*anyopaque = null,
    pool_bytes: u32 = 0,
    pkt_payload: u32 = 0,
    ip_stack: ?*anyopaque = null,
    ip_stack_bytes: u32 = 0,
    ip_prio: u32 = 0,
    arp_cache: ?*anyopaque = null,
    arp_bytes: u32 = 0,
    ip_address: u32 = 0,
    ip_netmask: u32 = 0,
    enable_tcp: bool = false,
    disable_udp: bool = false,
    dhcp_wait_ms: u32 = 0,
};

pub const ra8_ipif_t = extern struct {
    pool: NX_PACKET_POOL = .{},
    ip: NX_IP = .{},
    dhcp: NX_DHCP = .{},
    pool_name: [k_ra8_ipif_name_max]CHAR = @splat(0),
    ip_name: [k_ra8_ipif_name_max]CHAR = @splat(0),
    dhcp_name: [k_ra8_ipif_name_max]CHAR = @splat(0),
    dhcp_wait_ms: u32 = 0,
    up: bool = false,
    dhcp_started: bool = false,
};

pub const ra8_ipif_wifi_t = extern struct {
    ipif: ?*ra8_ipif_t = null,
    cfg: ?*const ra8_ipif_cfg_t = null,
    link: ?*fw_c6link_t = null,
};

pub extern fn nx_ether_driver_c6_rx(ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void;
pub extern fn ra8_ipif_down(ipif: ?*ra8_ipif_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ipif_wifi_bind(
    ip_ctx: ?*anyopaque,
    mac: ?*const fw_wifi_mac_t,
    out: ?*fw_wifi_lease_t,
) callconv(.c) ra8_err_t;

pub extern fn nx_packet_allocate(
    pool_ptr: ?*NX_PACKET_POOL,
    packet_ptr: ?*?*NX_PACKET,
    packet_type: UINT,
    wait_option: ULONG,
) callconv(.c) UINT;
pub extern fn nx_packet_data_append(
    packet_ptr: ?*NX_PACKET,
    data_start: ?*const anyopaque,
    data_size: ULONG,
    pool_ptr: ?*NX_PACKET_POOL,
    wait_option: ULONG,
) callconv(.c) UINT;
pub extern fn nx_packet_data_extract_offset(
    packet_ptr: ?*NX_PACKET,
    offset: ULONG,
    buffer_start: ?*anyopaque,
    buffer_length: ULONG,
    bytes_copied: ?*ULONG,
) callconv(.c) UINT;
pub extern fn nx_packet_length_get(packet_ptr: ?*NX_PACKET, length: ?*ULONG) callconv(.c) UINT;
pub extern fn _nxe_packet_release(packet_ptr: ?*?*NX_PACKET) callconv(.c) UINT;
pub extern fn _nx_tcp_socket_create(
    ip_ptr: ?*NX_IP,
    socket_ptr: ?*NX_TCP_SOCKET,
    name: ?[*:0]CHAR,
    type_of_service: ULONG,
    fragment: ULONG,
    time_to_live: UINT,
    window_size: ULONG,
    tcp_urgent_data_callback: ?*const fn (?*NX_TCP_SOCKET) callconv(.c) void,
    tcp_disconnect_callback: ?*const fn (?*NX_TCP_SOCKET) callconv(.c) void,
) callconv(.c) UINT;
pub const nx_tcp_socket_create = _nx_tcp_socket_create;
pub extern fn nx_tcp_server_socket_listen(
    ip_ptr: ?*NX_IP,
    port: UINT,
    socket_ptr: ?*NX_TCP_SOCKET,
    listen_queue_size: UINT,
    tcp_listen_callback: ?*const fn (?*NX_TCP_SOCKET, UINT) callconv(.c) void,
) callconv(.c) UINT;
pub extern fn nx_tcp_server_socket_accept(socket_ptr: ?*NX_TCP_SOCKET, wait_option: ULONG) callconv(.c) UINT;
pub extern fn nx_tcp_server_socket_unaccept(socket_ptr: ?*NX_TCP_SOCKET) callconv(.c) UINT;
pub extern fn nx_tcp_server_socket_relisten(
    ip_ptr: ?*NX_IP,
    port: UINT,
    socket_ptr: ?*NX_TCP_SOCKET,
) callconv(.c) UINT;
pub extern fn _nxe_tcp_socket_send(
    socket_ptr: ?*NX_TCP_SOCKET,
    packet_ptr: ?*?*NX_PACKET,
    wait_option: ULONG,
) callconv(.c) UINT;
pub extern fn nx_tcp_socket_receive(
    socket_ptr: ?*NX_TCP_SOCKET,
    packet_ptr: ?*?*NX_PACKET,
    wait_option: ULONG,
) callconv(.c) UINT;
pub extern fn nx_tcp_socket_disconnect(socket_ptr: ?*NX_TCP_SOCKET, wait_option: ULONG) callconv(.c) UINT;

comptime {
    if (@sizeOf(usize) == 4) {
        if (@sizeOf(TX_THREAD) != 176) @compileError("TX_THREAD 32-bit size != 176");
        if (@sizeOf(NX_PACKET) != 60) @compileError("NX_PACKET 32-bit size != 60");
        if (@sizeOf(NX_PACKET_POOL) != 60) @compileError("NX_PACKET_POOL 32-bit size != 60");
        if (@sizeOf(NX_IP) != 3796) @compileError("NX_IP 32-bit size != 3796");
        if (@sizeOf(NX_TCP_SOCKET) != 316) @compileError("NX_TCP_SOCKET 32-bit size != 316");
        if (@sizeOf(NX_DHCP) != 8020) @compileError("NX_DHCP 32-bit size != 8020");
    }
}
