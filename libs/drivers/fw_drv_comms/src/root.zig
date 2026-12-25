//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public module root for `fw_drv_comms`: standalone pure-Zig ESP32-C6 Wi-Fi
//! bridge, reconnect backoff & captive-portal FSM, HTTP/1.1 chunked/keep-alive
//! streaming client, OPDS TLS pinning, SDHI block device, LAN book-drop server,
//! and FAT32 reader + atomic temp-file writer.

const std = @import("std");

pub const bus = @import("bus.zig");
pub const esp32_c6 = @import("esp32_c6.zig");
pub const http_client = @import("http_client.zig");
pub const tls_pin = @import("tls_pin.zig");
pub const wifi_policy = @import("wifi_policy.zig");
pub const sdhi = @import("sdhi.zig");
pub const lan_server = @import("lan_server.zig");
pub const fat32 = @import("fat32.zig");
pub const fat32_atomic = @import("fat32_atomic.zig");

pub const BusError = bus.BusError;
pub const LinkTransport = bus.LinkTransport;
pub const GpioPin = bus.GpioPin;
pub const Clock = bus.Clock;
pub const BlockIo = bus.BlockIo;
pub const SECTOR_SIZE = bus.SECTOR_SIZE;

pub const WifiError = esp32_c6.WifiError;
pub const SecurityMode = esp32_c6.SecurityMode;
pub const PowerSaveMode = esp32_c6.PowerSaveMode;
pub const WifiState = esp32_c6.WifiState;
pub const SocketState = esp32_c6.SocketState;
pub const ScanEntry = esp32_c6.ScanEntry;
pub const Esp32C6Config = esp32_c6.Esp32C6Config;
pub const Esp32C6 = esp32_c6.Esp32C6;

pub const HttpError = http_client.HttpError;
pub const Transport = http_client.Transport;
pub const Method = http_client.Method;
pub const Header = http_client.Header;
pub const ByteRange = http_client.ByteRange;
pub const Request = http_client.Request;
pub const ResponseHead = http_client.ResponseHead;
pub const ConditionalStatus = http_client.ConditionalStatus;
pub const ConditionalResult = http_client.ConditionalResult;
pub const HttpClient = http_client.HttpClient;

pub const PinKind = tls_pin.PinKind;
pub const PinError = tls_pin.PinError;
pub const PinEntry = tls_pin.PinEntry;
pub const PinStoreConfig = tls_pin.PinStoreConfig;
pub const PinStore = tls_pin.PinStore;
pub const TlsPinVerifier = tls_pin.TlsPinVerifier;

pub const BackoffConfig = wifi_policy.BackoffConfig;
pub const DisconnectReason = wifi_policy.DisconnectReason;
pub const ReconnectBackoff = wifi_policy.ReconnectBackoff;
pub const PortalState = wifi_policy.PortalState;
pub const PortalConfig = wifi_policy.PortalConfig;
pub const CaptivePortalFsm = wifi_policy.CaptivePortalFsm;

pub const SdError = sdhi.SdError;
pub const CardKind = sdhi.CardKind;
pub const CidInfo = sdhi.CidInfo;
pub const CsdInfo = sdhi.CsdInfo;
pub const SdhiBlockDevice = sdhi.SdhiBlockDevice;

pub const LanServerError = lan_server.LanServerError;
pub const UploadSink = lan_server.UploadSink;
pub const LanServerConfig = lan_server.LanServerConfig;
pub const HandledRequest = lan_server.HandledRequest;
pub const LanDropServer = lan_server.LanDropServer;

pub const Fat32Error = fat32.Fat32Error;
pub const DirEntry = fat32.DirEntry;
pub const Fat32Bpb = fat32.Fat32Bpb;
pub const MountOptions = fat32.MountOptions;
pub const Fat32Volume = fat32.Fat32Volume;
pub const Fat32File = fat32.Fat32File;

pub const AtomicError = fat32_atomic.AtomicError;
pub const CommitOptions = fat32_atomic.CommitOptions;
pub const CommitReceipt = fat32_atomic.CommitReceipt;
pub const AtomicFileWriter = fat32_atomic.AtomicFileWriter;

test {
    std.testing.refAllDecls(@This());
}
