//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public module root for `fw_drv_comms`: standalone pure-Zig ESP32-C6 Wi-Fi
//! bridge, HTTP/1.1 chunked streaming client, and SDHI block-device driver.

const std = @import("std");

pub const bus = @import("bus.zig");
pub const esp32_c6 = @import("esp32_c6.zig");
pub const http_client = @import("http_client.zig");
pub const sdhi = @import("sdhi.zig");
pub const lan_server = @import("lan_server.zig");
pub const fat32 = @import("fat32.zig");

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
pub const HttpClient = http_client.HttpClient;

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

test {
    std.testing.refAllDecls(@This());
}
