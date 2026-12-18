//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig compatibility surface for `tests/mocks/src/*.zig` host mock libraries
//! (`ra8_test_mocks`, `ra8_fake_mmap`, `ra8_c6_model`).

const builtin = @import("builtin");
const common = @import("hal_mocks_common_compat");
const soc = @import("soc_ra8");
const rpc_types = @import("rpc_compat_types");

// ---- Common error codes, fakes, DMA, ISR, time, board memmap, target model --
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_spi_error = common.k_ra8_err_spi_error;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const k_ra8_dma_channel_count = common.k_ra8_dma_channel_count;
pub const ra8_dmac_width_t = common.ra8_dmac_width_t;
pub const k_ra8_dmac_width_byte = common.k_ra8_dmac_width_byte;
pub const k_ra8_dmac_width_half = common.k_ra8_dmac_width_half;
pub const ra8_dma_request_t = common.ra8_dma_request_t;
pub const ra8_dma_fake_peek_request = common.ra8_dma_fake_peek_request;
pub const ra8_dma_dispatch_complete = common.ra8_dma_dispatch_complete;

pub const r_dmac_channel_regs_t = soc.dmac.r_dmac_channel_regs_t;
pub const ra8_dmac = soc.dmac.ra8_dmac;

pub const ra8_elc_event_t = common.ra8_elc_event_t;
pub const k_ra8_isr_slot_none = common.k_ra8_isr_slot_none;
pub const ra8_isr_lookup_slot = common.ra8_isr_lookup_slot;
pub const ra8_isr_dispatch = common.ra8_isr_dispatch;

pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;

pub const ra8_time_init = common.ra8_time_init;
pub const ra8_time_on_tick = common.ra8_time_on_tick;

pub const k_ra8_fake_world_max_regions = common.k_ra8_fake_world_max_regions;
pub const ra8_fake_world_attr_t = common.ra8_fake_world_attr_t;
pub const k_ra8_fake_world_attr_secure = common.k_ra8_fake_world_attr_secure;
pub const k_ra8_fake_world_attr_ns = common.k_ra8_fake_world_attr_ns;

pub const k_ra8_fake_xspi_flash_bytes = common.k_ra8_fake_xspi_flash_bytes;
pub const k_ra8_fake_xspi_flash_status_idle = common.k_ra8_fake_xspi_flash_status_idle;

pub const r_xspi_regs_t = soc.ospi.r_xspi_regs_t;
pub const ra8_xspi = soc.ospi.ra8_xspi;
pub const k_ra8_xspi_instance_count = soc.ospi.k_ra8_xspi_instance_count;
pub const k_ra8_xspi_cdctl0_mask_trreq = soc.ospi.k_ra8_xspi_cdctl0_mask_trreq;
pub const k_ra8_xspi_cdt_mask_cmd = soc.ospi.k_ra8_xspi_cdt_mask_cmd;
pub const k_ra8_xspi_cdt_mask_cmdsize = soc.ospi.k_ra8_xspi_cdt_mask_cmdsize;
pub const k_ra8_xspi_cdt_mask_datasize = soc.ospi.k_ra8_xspi_cdt_mask_datasize;
pub const k_ra8_xspi_cdt_pos_cmd = soc.ospi.k_ra8_xspi_cdt_pos_cmd;
pub const k_ra8_xspi_cdt_pos_cmdsize = soc.ospi.k_ra8_xspi_cdt_pos_cmdsize;
pub const k_ra8_xspi_cdt_pos_datasize = soc.ospi.k_ra8_xspi_cdt_pos_datasize;
pub const k_ra8_xspi_ints_mask_cmdcmp = soc.ospi.k_ra8_xspi_ints_mask_cmdcmp;
pub const k_ra8_xspi_sector_len = soc.ospi.k_ra8_xspi_sector_len;

pub const k_ra8_xspi_cdbuf_idx_cdt: u8 = 0;
pub const k_ra8_xspi_cdbuf_idx_addr: u8 = 1;
pub const k_ra8_xspi_cdbuf_idx_data0: u8 = 2;
pub const k_ra8_xspi_cdbuf_idx_data1: u8 = 3;

pub const k_ra8_board_mram_base = common.k_ra8_board_mram_base;
pub const k_ra8_board_mram_size = common.k_ra8_board_mram_size;
pub const k_ra8_board_noinit_size = common.k_ra8_board_noinit_size;
pub const k_ra8_board_ns_mram_base = common.k_ra8_board_ns_mram_base;
pub const k_ra8_board_ns_mram_size = common.k_ra8_board_ns_mram_size;
pub const k_ra8_board_ns_sram_base = common.k_ra8_board_ns_sram_base;
pub const k_ra8_board_ns_sram_size = common.k_ra8_board_ns_sram_size;
pub const k_ra8_board_ofs_otp_base = common.k_ra8_board_ofs_otp_base;
pub const k_ra8_board_ofs_otp_size = common.k_ra8_board_ofs_otp_size;
pub const k_ra8_board_sdram_base = common.k_ra8_board_sdram_base;
pub const k_ra8_board_sdram_size = common.k_ra8_board_sdram_size;
pub const k_ra8_board_sram_base = common.k_ra8_board_sram_base;
pub const k_ra8_board_sram_size = common.k_ra8_board_sram_size;
pub const k_ra8_core_ppb_base_addr = common.k_ra8_core_ppb_base_addr;
pub const k_ra8_periph_bus_base_addr = common.k_ra8_periph_bus_base_addr;
pub const k_ra8_periph_bus_ns_base_addr = common.k_ra8_periph_bus_ns_base_addr;

// ---- POSIX mmap for ra8_fake_mmap.zig --------------------------------------
pub const PROT_READ: c_int = 0x1;
pub const PROT_WRITE: c_int = 0x2;
pub const MAP_PRIVATE: c_int = 0x02;
pub const MAP_FIXED: c_int = 0x10;
pub const MAP_ANONYMOUS: c_int = if (builtin.target.os.tag == .macos) 0x1000 else 0x20;

pub extern fn mmap(
    addr: ?*anyopaque,
    length: usize,
    prot: c_int,
    flags: c_int,
    fd: c_int,
    offset: i64,
) callconv(.c) *anyopaque;

// ---- fw_c6link & ra8_c6proto ABI for ra8_c6_model.zig ----------------------
pub const k_ra8_c6link_frame_bytes: u16 = 1600;
pub const k_ra8_c6link_header_bytes: u16 = 12;
pub const k_ra8_c6link_max_payload: u16 = 1588;
pub const k_ra8_c6link_mac_bytes: u16 = 6;
pub const k_ra8_c6link_ssid_max: u16 = 32;
pub const k_ra8_c6link_pass_max: u16 = 64;

pub const fw_c6link_transport_t = extern struct {
    transfer: ?*const fn (?*anyopaque, [*c]const u8, [*c]u8, u16) callconv(.c) ra8_err_t = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

// Opaque placeholders for ra8_c6_model_api.forC(c) extern prototypes unused in ra8_c6_model.zig
pub const fw_c6link_cfg_t = opaque {};
pub const fw_c6link_t = opaque {};
pub const fw_c6link_event_t = opaque {};

pub const ESP_STA_IF: u8 = 1;
pub const ESP_SERIAL_IF: u8 = 3;
pub const ESP_HCI_IF: u8 = 4;
pub const ESP_PRIV_IF: u8 = 5;

pub const RPC_TYPE__Req: c_int = 1;
pub const RPC_TYPE__Resp: c_int = 2;
pub const RPC_TYPE__Event: c_int = 3;

pub const RpcFeatureCommand = c_int;
pub const RPC_FEATURE__Feature_Bluetooth: c_int = 1;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Init: RpcFeatureCommand = 1;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Deinit: RpcFeatureCommand = 2;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Enable: RpcFeatureCommand = 3;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Disable: RpcFeatureCommand = 4;

pub const RPC_ID__Req_GetMACAddress: c_int = 257;
pub const RPC_ID__Req_SetWifiMode: c_int = 260;
pub const RPC_ID__Req_WifiInit: c_int = 278;
pub const RPC_ID__Req_WifiDeinit: c_int = 279;
pub const RPC_ID__Req_WifiStart: c_int = 280;
pub const RPC_ID__Req_WifiStop: c_int = 281;
pub const RPC_ID__Req_WifiConnect: c_int = 282;
pub const RPC_ID__Req_WifiDisconnect: c_int = 283;
pub const RPC_ID__Req_WifiSetConfig: c_int = 284;
pub const RPC_ID__Req_WifiScanStart: c_int = 286;
pub const RPC_ID__Req_WifiScanGetApNum: c_int = 288;
pub const RPC_ID__Req_WifiScanGetApRecords: c_int = 289;
pub const RPC_ID__Req_WifiStaGetApInfo: c_int = 294;
pub const RPC_ID__Req_GetCoprocessorFwVersion: c_int = 350;
pub const RPC_ID__Req_FeatureControl: c_int = 387;

pub const RPC_ID__Resp_GetMACAddress: c_int = 513;
pub const RPC_ID__Resp_SetWifiMode: c_int = 516;
pub const RPC_ID__Resp_WifiInit: c_int = 534;
pub const RPC_ID__Resp_WifiDeinit: c_int = 535;
pub const RPC_ID__Resp_WifiStart: c_int = 536;
pub const RPC_ID__Resp_WifiStop: c_int = 537;
pub const RPC_ID__Resp_WifiConnect: c_int = 538;
pub const RPC_ID__Resp_WifiDisconnect: c_int = 539;
pub const RPC_ID__Resp_WifiSetConfig: c_int = 540;
pub const RPC_ID__Resp_WifiScanStart: c_int = 542;
pub const RPC_ID__Resp_WifiScanGetApNum: c_int = 544;
pub const RPC_ID__Resp_WifiScanGetApRecords: c_int = 545;
pub const RPC_ID__Resp_WifiStaGetApInfo: c_int = 550;
pub const RPC_ID__Resp_GetCoprocessorFwVersion: c_int = 606;
pub const RPC_ID__Resp_FeatureControl: c_int = 643;

pub const RPC_ID__Event_ESPInit: c_int = 769;
pub const RPC_ID__Event_Heartbeat: c_int = 770;
pub const RPC_ID__Event_WifiEventNoArgs: c_int = 773;
pub const RPC_ID__Event_StaScanDone: c_int = 774;
pub const RPC_ID__Event_StaConnected: c_int = 775;
pub const RPC_ID__Event_StaDisconnected: c_int = 776;

pub const RPC__PAYLOAD_REQ_GET_COPROCESSOR_FWVERSION: c_int = 350;
pub const RPC__PAYLOAD_RESP_GET_MAC_ADDRESS: c_int = 513;
pub const RPC__PAYLOAD_RESP_SET_WIFI_MODE: c_int = 516;
pub const RPC__PAYLOAD_RESP_WIFI_INIT: c_int = 534;
pub const RPC__PAYLOAD_RESP_WIFI_DEINIT: c_int = 535;
pub const RPC__PAYLOAD_RESP_WIFI_START: c_int = 536;
pub const RPC__PAYLOAD_RESP_WIFI_STOP: c_int = 537;
pub const RPC__PAYLOAD_RESP_WIFI_CONNECT: c_int = 538;
pub const RPC__PAYLOAD_RESP_WIFI_DISCONNECT: c_int = 539;
pub const RPC__PAYLOAD_RESP_WIFI_SET_CONFIG: c_int = 540;
pub const RPC__PAYLOAD_RESP_WIFI_SCAN_START: c_int = 542;
pub const RPC__PAYLOAD_RESP_WIFI_SCAN_GET_AP_NUM: c_int = 544;
pub const RPC__PAYLOAD_RESP_WIFI_SCAN_GET_AP_RECORDS: c_int = 545;
pub const RPC__PAYLOAD_RESP_WIFI_STA_GET_AP_INFO: c_int = 550;
pub const RPC__PAYLOAD_RESP_GET_COPROCESSOR_FWVERSION: c_int = 606;
pub const RPC__PAYLOAD_RESP_FEATURE_CONTROL: c_int = 643;
pub const RPC__PAYLOAD_EVENT_ESP_INIT: c_int = 769;
pub const RPC__PAYLOAD_EVENT_WIFI_EVENT_NO_ARGS: c_int = 773;
pub const RPC__PAYLOAD_EVENT_STA_SCAN_DONE: c_int = 774;
pub const RPC__PAYLOAD_EVENT_STA_CONNECTED: c_int = 775;
pub const RPC__PAYLOAD_EVENT_STA_DISCONNECTED: c_int = 776;

pub const ProtobufCAllocator = rpc_types.Allocator;
pub const ProtobufCBinaryData = rpc_types.BinaryData;
pub const Rpc = rpc_types.Rpc;
pub const RpcEventESPInit = rpc_types.RpcEventESPInit;
pub const RpcEventStaConnected = rpc_types.RpcEventStaConnected;
pub const RpcEventStaDisconnected = rpc_types.RpcEventStaDisconnected;
pub const RpcEventStaScanDone = rpc_types.RpcEventStaScanDone;
pub const RpcEventWifiEventNoArgs = rpc_types.RpcEventWifiEventNoArgs;
pub const RpcReqGetCoprocessorFwVersion = rpc_types.RpcReqGetCoprocessorFwVersion;
pub const RpcReqWifiSetConfig = rpc_types.RpcReqWifiSetConfig;
pub const RpcRespFeatureControl = rpc_types.RpcRespFeatureControl;
pub const RpcRespGetCoprocessorFwVersion = rpc_types.RpcRespGetCoprocessorFwVersion;
pub const RpcRespGetMacAddress = rpc_types.RpcRespGetMacAddress;
pub const RpcRespWifiScanGetApNum = rpc_types.RpcRespWifiScanGetApNum;
pub const RpcRespWifiScanGetApRecords = rpc_types.RpcRespWifiScanGetApRecords;
pub const RpcRespWifiScanStart = rpc_types.RpcRespWifiScanStart;
pub const RpcRespWifiStaGetApInfo = rpc_types.RpcRespWifiStaGetApInfo;
pub const RpcRespWifiStart = rpc_types.RpcRespWifiStart;
pub const WifiApRecord = rpc_types.WifiApRecord;
pub const WifiEventStaConnected = rpc_types.WifiEventStaConnected;
pub const WifiEventStaDisconnected = rpc_types.WifiEventStaDisconnected;
pub const WifiEventStaScanDone = rpc_types.WifiEventStaScanDone;

pub inline fn compute_checksum(buf: [*]const u8, len: u16) u16 {
    var checksum: u16 = 0;
    var i: u16 = 0;
    while (i < len) : (i += 1) {
        checksum +%= buf[i];
    }
    return checksum;
}

pub extern fn priv_c6link_tlv_open(out: ?[*]u8, cap: u16, proto_len: u16, body_at: ?*u16) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_tlv_body(payload: ?[*]const u8, len: u16, proto_len: ?*u16) callconv(.c) ?[*]const u8;
pub extern fn priv_c6link_frame_filler(tx: ?[*]u8) callconv(.c) void;
pub extern fn priv_c6link_frame_seal(tx: ?[*]u8, if_type: u8, if_num: u8, len: u16) callconv(.c) void;
pub extern fn priv_c6link_copy_str(dst: ?[*]u8, cap: u8, src: ?*const ProtobufCBinaryData) callconv(.c) u8;

pub extern fn rpc__init(m: ?*Rpc) callconv(.c) void;
pub extern fn rpc__get_packed_size(m: ?*const Rpc) callconv(.c) usize;
pub extern fn rpc__pack(m: ?*const Rpc, out: ?[*]u8) callconv(.c) usize;
pub extern fn rpc__unpack(alloc: ?*ProtobufCAllocator, len: usize, data: ?[*]const u8) callconv(.c) ?*Rpc;
pub extern fn rpc__free_unpacked(m: ?*Rpc, alloc: ?*ProtobufCAllocator) callconv(.c) void;

pub extern fn rpc__event__espinit__init(m: ?*RpcEventESPInit) callconv(.c) void;
pub extern fn rpc__event__sta_connected__init(m: ?*RpcEventStaConnected) callconv(.c) void;
pub extern fn rpc__event__sta_disconnected__init(m: ?*RpcEventStaDisconnected) callconv(.c) void;
pub extern fn rpc__event__sta_scan_done__init(m: ?*RpcEventStaScanDone) callconv(.c) void;
pub extern fn rpc__event__wifi_event_no_args__init(m: ?*RpcEventWifiEventNoArgs) callconv(.c) void;
pub extern fn rpc__req__get_coprocessor_fw_version__init(m: ?*RpcReqGetCoprocessorFwVersion) callconv(.c) void;
pub extern fn rpc__resp__feature_control__init(m: ?*RpcRespFeatureControl) callconv(.c) void;
pub extern fn rpc__resp__get_coprocessor_fw_version__init(m: ?*RpcRespGetCoprocessorFwVersion) callconv(.c) void;
pub extern fn rpc__resp__get_mac_address__init(m: ?*RpcRespGetMacAddress) callconv(.c) void;
pub extern fn rpc__resp__wifi_scan_get_ap_num__init(m: ?*RpcRespWifiScanGetApNum) callconv(.c) void;
pub extern fn rpc__resp__wifi_scan_get_ap_records__init(m: ?*RpcRespWifiScanGetApRecords) callconv(.c) void;
pub extern fn rpc__resp__wifi_scan_start__init(m: ?*RpcRespWifiScanStart) callconv(.c) void;
pub extern fn rpc__resp__wifi_sta_get_ap_info__init(m: ?*RpcRespWifiStaGetApInfo) callconv(.c) void;
pub extern fn rpc__resp__wifi_start__init(m: ?*RpcRespWifiStart) callconv(.c) void;
pub extern fn wifi_ap_record__init(m: ?*WifiApRecord) callconv(.c) void;
pub extern fn wifi_event_sta_connected__init(m: ?*WifiEventStaConnected) callconv(.c) void;
pub extern fn wifi_event_sta_disconnected__init(m: ?*WifiEventStaDisconnected) callconv(.c) void;
pub extern fn wifi_event_sta_scan_done__init(m: ?*WifiEventStaScanDone) callconv(.c) void;
