//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cross-build applications added after app_table.zig reached its 1000-line
//! ceiling (RA8FW-846). Data only, in declaration order; app_table appends
//! these after the M85 TXM apps so the positional picks stay put.

const CrossApp = @import("app_table.zig").CrossApp;

pub const apps = [_]CrossApp{
    .{
        // RA8FW-809: CPU0 routes GPT0's overflow (event 0xC1) to CPU1 through
        // INTSELR; CPU1's IRQ handler records it in shared SRAM and CPU0
        // prints the verdict. Zig on both cores, so no CMakeLists.
        .name = "cpu1_routed_irq",
        .dir = "examples/ek_ra8d2/hw_pending/cpu1_routed_irq",
        .cpu1_image = true,
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_hal"},
        .zig_libraries = &.{"ra8_hal"},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
        },
    },
    .{
        // RA8FW-624: two ThreadX workers keep distinct S0-S31 values live
        // across real M85 PendSV switches with lazy stacking on. Zig main
        // (its switch routine is module-level asm), ThreadX only.
        .name = "threadx_fpu_context",
        .dir = "examples/ek_ra8d2/hil_needs_revalidation/threadx_fpu_context",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .uses = &.{"threadx"},
        .threadx_heap = "SDRAM",
        .zig_main = "src/main.zig",
    },
    .{
        // RA8FW-353: immutable 128 KiB USB-DFU MRAM bootloader linking ThreadX,
        // USBX, ra8_dfu_device, ra8_dfu, ra8_psa_crypto, ra8_rot_launch, ra8_rot,
        // and the trimmed p256-m TF-PSA-Crypto archive.
        .name = "dfu_bootloader",
        .dir = "examples/ek_ra8d2/hw_validated/hil/dfu_bootloader",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_dfu_device", "ra8_dfu", "ra8_psa_crypto", "ra8_rot_launch", "ra8_rot" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .min_build_type = .relwithdebinfo,
        .stack_bytes = 32768,
        .uses = &.{ "threadx", "usbx" },
        .threadx_heap = "SDRAM",
        .mram_length = "128K",
        .sram_text = &.{"ra8_flash.c"},
        .local = .{
            .defines = &.{"-DRA8_ENABLE_ROOT_OF_TRUST"},
            .include_dirs = &.{
                "libs/ra8_psa_crypto/inc",
                "libs/ra8_dfu/inc",
            },
            .vendored = .{
                .name = "tfpsa_dfu",
                .source_dirs = &.{
                    "pkg:tf_psa_crypto/core",
                    "pkg:tf_psa_crypto/drivers/builtin/src",
                    "pkg:tf_psa_crypto/drivers/p256-m",
                    "pkg:tf_psa_crypto/drivers/p256-m/p256-m",
                    "pkg:tf_psa_crypto/platform",
                    "pkg:tf_psa_crypto/utilities",
                    "pkg:tf_psa_crypto/extras",
                },
                .system_include_dirs = &.{
                    "examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/inc",
                    "pkg:tf_psa_crypto/include",
                    "pkg:tf_psa_crypto/drivers/builtin/include",
                    "pkg:tf_psa_crypto/drivers/p256-m",
                    "pkg:tf_psa_crypto/drivers/p256-m/p256-m",
                    "pkg:tf_psa_crypto/core",
                    "pkg:tf_psa_crypto/dispatch",
                    "pkg:tf_psa_crypto/drivers/builtin/src",
                    "pkg:tf_psa_crypto/platform",
                    "pkg:tf_psa_crypto/utilities",
                    "pkg:tf_psa_crypto/extras",
                    "pkg:mbedtls/include",
                    "port/mbedtls/inc",
                },
                .defines = &.{
                    "-DMBEDTLS_CONFIG_FILE=\"mbedtls_config.h\"",
                    "-DTF_PSA_CRYPTO_CONFIG_FILE=\"tf_psa_crypto_config_dfu.h\"",
                    "-DMBEDTLS_PLATFORM_MEMORY",
                    "-DMBEDTLS_MEMORY_BUFFER_ALLOC_C",
                },
                .compile_options = &.{"-fno-strict-aliasing"},
            },
        },
    },
    .{
        // Bidirectional M85 <-> M33 ra8_rpc calls, events, and coordinated reset
        // over the shared-SRAM ring transport and IPC FIFO doorbells with
        // active MPU/D-cache mapping shared SRAM Normal Non-cacheable.
        .name = "rpc_ring_dualcore",
        .dir = "examples/ek_ra8d2/hw_pending/rpc_ring_dualcore",
        .cpu1_image = true,
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_hal"},
        .zig_libraries = &.{"ra8_hal"},
        .cache_mpu = true,
        .zig_main = "src/main.zig",
        .zig_main_imports = &.{
            .{ .name = "ra8_rpc", .dep = "ra8_rpc", .module = "ra8_rpc" },
        },
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .zig_imports = &.{
                .{ .name = "ra8_rpc", .dep = "ra8_rpc", .module = "ra8_rpc" },
            },
        },
    },
    .{
        // RA8FW-997: C client of the ra8_box Zig C ABI executing shared
        // vectors from tests/zig_abi_pairs/ra8_box_pair/vectors.json.
        .name = "ra8_box_pair_c",
        .dir = "examples/ek_ra8d2/hw_validated/hil/ra8_box_pair_c",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_box"},
        .zig_libraries = &.{"ra8_box"},
        .zig_main = "src/main.zig",
        .stack_bytes = 4096,
        .extra_srcs = &.{"tests/zig_abi_pairs/ra8_box_pair/src/ra8_box_pair_runner.c"},
        .local = .{
            .include_dirs = &.{
                "libs/ra8_ui/inc",
                "tests/zig_abi_pairs/ra8_box_pair/inc",
            },
        },
    },
    .{
        // A/B OTA orchestration firmware running ra8_flash.c out of SRAM.
        .name = "ota_ab_orchestration",
        .dir = "examples/ek_ra8d2/hw_pending/ota_ab_orchestration",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_board_ek_ra8d2", "ra8_ota" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .stack_bytes = 3072,
        .sram_text = &.{"ra8_flash.c"},
    },
    .{
        // Native USB composite printer + vendor device using SDRAM heap composition.
        .name = "usb_printer_vendor",
        .dir = "examples/ek_ra8d2/hw_pending/manual/usb_printer_vendor",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_board_ek_ra8d2"},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .threadx_heap = "SDRAM",
        .stack_bytes = 4000,
    },
    .{
        // Copy-to-run HIL proof launching an embedded SRAM payload via ra8_dfu.
        .name = "dfu_copy_to_run",
        .dir = "examples/ek_ra8d2/hw_validated/hil/dfu_copy_to_run",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_dfu"},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/payload.zig"},
        .mram_length = "128K",
        .sram_text = &.{"ra8_flash.c"},
    },
    .{
        // Two-project TrustZone ThreadX demo (Secure + Non-Secure ThreadX).
        .name = "tz_threadx_demo",
        .dir = "examples/ek_ra8d2/hw_pending/tz_threadx_demo",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_mpu", "ra8_tz_secure_boot" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/ns_main.zig"},
        .mram_length = "512K",
        .boot_profile = "ns_usb_handoff",
        .trust_zone = true,
        .cmse_implib = "tz_threadx_demo_cmse_import.o",
        .local = .{
            .defines = &.{"-DRA8_APP_UART_LOG"},
            .ns_memory_map = true,
        },
        .ns = .{
            .name = "tz_threadx_demo_ns",
            .app_sources = &.{"src/ns_main.zig"},
            .private_sources = &.{},
            .vendored = &.{},
            .defines = &.{
                "-DRA8_TRUSTZONE_ENABLE",
                "-DRA8_PERIPH_NS_ALIAS",
            },
            .app_include_dirs = &.{ "inc", "src" },
            .include_dirs = &.{
                "arch/armv8m/inc",
                "libs/ra8_core/inc",
                "soc/ra8/inc",
                "libs/ra8_hal/inc",
                "libs/ra8_nsc/inc",
                "libs/ra8_board_ek_ra8d2/inc",
            },
            .system_include_dirs = &.{},
            .uses = "threadx_ns",
            .stack_bytes = 2200,
            .link_flags = &.{"-nostartfiles"},
        },
    },
    .{
        // Dual-core M85 + M33 e-reader with a 768K M85 MRAM window and CPU1 ra8_gfx.
        .name = "ereader_m33",
        .dir = "examples/ek_ra8d2/hw_pending/ereader_m33",
        .cpu1_image = true,
        .mram_length = "768K",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/cpu1_main.zig"},
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .entry_language = .zig,
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .zig_libraries = &.{ "ra8_gfx", "ra8_hal" },
            .extra_include_dirs = &.{
                "apps/shared_libs/book/inc",
                "libs/ra8_gfx/inc",
            },
            .extra_defines = &.{"-DRA8_LOG_LEVEL=0"},
        },
    },
    .{
        // Persistent key-blob cache store over standalone LevelX NOR.
        .name = "ra8_cache_store_demo",
        .dir = "examples/ek_ra8d2/hw_validated/hil/ra8_cache_store_demo",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_cache_store", "ra8_board_ek_ra8d2" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .uses = &.{"levelx_standalone"},
    },
    .{
        // ThreadX + ra8_fs over LevelX OSPI flash wear-levelling.
        .name = "threadx_fs_demo",
        .dir = "examples/ek_ra8d2/hw_validated/hil/threadx_fs_demo",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_fs"},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .uses = &.{ "threadx", "levelx" },
        .threadx_heap = "SDRAM",
        .local = .{
            .extra_sources = &.{"port/levelx/src/lx_fs_backend.zig"},
        },
    },
    .{
        // ThreadX + LevelX OSPI wear-levelling demo excluding NSC veneers.
        .name = "threadx_levelx_demo",
        .dir = "examples/ek_ra8d2/hw_validated/hil/threadx_levelx_demo",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .uses = &.{ "threadx", "levelx" },
        .threadx_heap = "SDRAM",
        .no_nsc = true,
    },
    .{
        // ThreadX + NetX Duo TCP echo demo over the on-chip Ethernet driver.
        .name = "threadx_netx_tcp_echo",
        .dir = "examples/ek_ra8d2/hw_validated/hil/threadx_netx_tcp_echo",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .uses = &.{ "threadx", "netxduo" },
        .threadx_heap = "SDRAM",
    },
    .{
        // ThreadX + NetX Duo + Mbed TLS HTTPS client demo.
        .name = "threadx_https_client",
        .dir = "examples/_unsupported/threadx_https_client",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .stack_bytes = 4096,
        .uses = &.{ "threadx", "netxduo", "mbedtls" },
        .threadx_heap = "SDRAM",
    },
    .{
        // USBX-on-ThreadX DFU self-test image placing ra8_flash.c in SRAM_TEXT.
        .name = "dfu_selftest_boot",
        .dir = "examples/ek_ra8d2/hw_validated/hil/dfu_selftest_boot",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_dfu_device", "ra8_dfu", "ra8_rot", "ra8_psa_crypto", "ra8_board_ek_ra8d2" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .stack_bytes = 4000,
        .uses = &.{ "threadx", "usbx" },
        .threadx_heap = "SDRAM",
        .sram_text = &.{"ra8_flash.c"},
        .local = .{
            .include_dirs = &.{
                "libs/ra8_psa_crypto/inc",
                "libs/ra8_dfu/inc",
            },
            .vendored = .{
                .name = "tfpsa_dfu_selftest",
                .source_dirs = &.{
                    "pkg:tf_psa_crypto/core",
                    "pkg:tf_psa_crypto/drivers/builtin/src",
                    "pkg:tf_psa_crypto/drivers/p256-m",
                    "pkg:tf_psa_crypto/drivers/p256-m/p256-m",
                    "pkg:tf_psa_crypto/platform",
                    "pkg:tf_psa_crypto/utilities",
                    "pkg:tf_psa_crypto/extras",
                },
                .system_include_dirs = &.{
                    "examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/inc",
                    "pkg:tf_psa_crypto/include",
                    "pkg:tf_psa_crypto/drivers/builtin/include",
                    "pkg:tf_psa_crypto/drivers/p256-m",
                    "pkg:tf_psa_crypto/drivers/p256-m/p256-m",
                    "pkg:tf_psa_crypto/core",
                    "pkg:tf_psa_crypto/dispatch",
                    "pkg:tf_psa_crypto/drivers/builtin/src",
                    "pkg:tf_psa_crypto/platform",
                    "pkg:tf_psa_crypto/utilities",
                    "pkg:tf_psa_crypto/extras",
                    "pkg:mbedtls/include",
                    "port/mbedtls/inc",
                },
                .defines = &.{
                    "-DMBEDTLS_CONFIG_FILE=\"mbedtls_config.h\"",
                    "-DTF_PSA_CRYPTO_CONFIG_FILE=\"tf_psa_crypto_config_dfu.h\"",
                    "-DMBEDTLS_PLATFORM_MEMORY",
                    "-DMBEDTLS_MEMORY_BUFFER_ALLOC_C",
                },
                .compile_options = &.{"-fno-strict-aliasing"},
            },
        },
    },
    .{
        // ESP32-C6 esp-hosted RPC round-trip over SPI and ThreadX.
        .name = "c6_fw_version",
        .dir = "examples/ek_ra8d2/hw_validated/c6/c6_fw_version",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_board_ek_ra8d2"},
        .zig_libraries = &.{},
        .stack_bytes = 8192,
        .uses = &.{ "threadx", "esp_hosted" },
        .threadx_heap = "SDRAM",
        .zig_main = "src/main.zig",
    },
    .{
        // BLE HCI over ESP32-C6 SPI via ra8_ble and ble_hci_c6link.
        .name = "c6_ble_hci",
        .dir = "examples/ek_ra8d2/hw_validated/c6/c6_ble_hci",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_board_ek_ra8d2", "ra8_c6link", "ra8_nimble_c6link" },
        .zig_libraries = &.{},
        .stack_bytes = 8192,
        .uses = &.{ "threadx", "esp_hosted" },
        .threadx_heap = "SDRAM",
        .zig_main = "src/main.zig",
        .local = .{
            .include_dirs = &.{"port/nimble/inc"},
        },
    },
    .{
        // C6 Wi-Fi join over esp-hosted + NetX Duo + DHCP client.
        .name = "c6_wifi_join",
        .dir = "examples/ek_ra8d2/hw_validated/c6/c6_wifi_join",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_board_ek_ra8d2", "ra8_c6link", "ra8_wifi" },
        .zig_libraries = &.{"ra8_net_provision"},
        .stack_bytes = 8192,
        .uses = &.{ "threadx", "netxduo", "esp_hosted" },
        .threadx_heap = "SDRAM",
        .zig_main = "src/main.zig",
        .local = .{
            .include_dirs = &.{
                "examples/ek_ra8d2/common/network_provision/inc",
                "port/netxduo/inc",
                "pkg:netxduo/addons/dhcp",
            },
            .extra_sources = &.{
                "port/netxduo/src/nx_ether_driver_c6.zig",
                "port/netxduo/src/ra8_ipif.zig",
                "port/netxduo/src/ra8_ipif_wifi.zig",
            },
            .suppressed_sources = &.{.{
                .path = "pkg:netxduo/addons/dhcp/nxd_dhcp_client.c",
                .suppressions = &.{
                    "-Wno-discarded-qualifiers",
                    "-Wno-cast-align",
                    "-Wno-cast-qual",
                },
            }},
        },
    },
    .{
        // ThreadX + Apache NimBLE Battery Service GATT peripheral demo.
        .name = "threadx_nimble_peripheral",
        .dir = "examples/_unsupported/threadx_nimble_peripheral",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_board_ek_ra8d2"},
        .zig_libraries = &.{},
        .uses = &.{ "threadx", "nimble" },
        .threadx_heap = "SDRAM",
    },
    .{
        // Apache NimBLE GATT peripheral over ESP32-C6 SPI HCI.
        .name = "c6_ble_nimble",
        .dir = "examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble",
        .board = "libs/ra8_board_ek_ra8d2",
        .linker_script = "libs/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_board_ek_ra8d2", "ra8_c6link", "ra8_nimble_c6link" },
        .zig_libraries = &.{},
        .stack_bytes = 8192,
        .uses = &.{ "threadx", "esp_hosted", "nimble" },
        .threadx_heap = "SDRAM",
        .zig_main = "src/main.zig",
    },
    .{
        // RA8P1 Ethos-U55 inference runtime linking TFLite Micro (C++17).
        .name = "npu_infer",
        .dir = "examples/ra8p1_foundation/npu_infer",
        .board = "libs/ra8_board_ra8p1",
        .linker_script = "libs/ra8_board_ra8p1/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .stack_bytes = 3072,
        .uses = &.{"tflite_micro"},
        .zig_main = "src/main.zig",
    },
};
