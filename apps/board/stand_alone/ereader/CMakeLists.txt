# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# CMakeLists.txt for the main e-reader application (apps/board/stand_alone/ereader).
#
# Configures a two-project TrustZone build:
# 1. ra8d2-ereader.elf (Secure Boot + Key Vault + NSC Veneers)
#    Note: This is named to match the app name so standard emulator
#          and flashing tools boot the Secure entry.
# 2. ra8d2-ereader_ns.elf (Non-Secure UI + ThreadX + Graphics)
#

cmake_minimum_required(VERSION 3.20)

get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
if(NOT _ra8_has_parent)
  project(ra8d2-ereader LANGUAGES C CXX ASM)
endif()

# Dynamically resolve repository root directory
set(RA8_REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${RA8_REPO_ROOT}/cmake/ra8_add_app.cmake" AND NOT "${RA8_REPO_ROOT}" STREQUAL "/")
  get_filename_component(RA8_REPO_ROOT "${RA8_REPO_ROOT}" DIRECTORY)
endwhile()

# Include the shared per-app build macro
include("${RA8_REPO_ROOT}/cmake/ra8_add_app.cmake")

# ---- OSPI XIP (execute-in-place) variant ----------------------------------
# RA8_EREADER_NS_XIP=ON links the Non-Secure image to run execute-in-place from
# OSPI flash (NS alias 0x9000_0000) instead of the default copy-to-SRAM run
# model: the Secure boot skips the MRAM->SRAM copy and BLXNS-es to OSPI, and
# ns_reset_handler copies only .data into SRAM. OFF by default so the proven
# SRAM-run e-reader stays the default build. Set before ra8_add_app() so the
# shared ns_usb_handoff Zig boot object receives trust_zone + ns_xip.
option(RA8_EREADER_NS_XIP "Run the Non-Secure e-reader XIP from OSPI flash" OFF)
option(RA8_EREADER_LP_EMU_SOAK "Enable periodic M33 wake cadence for headless emulator soak" OFF)
set(RA8_APP_BOOT_TRUST_ZONE ON)
if(RA8_EREADER_NS_XIP)
  set(RA8_APP_BOOT_NS_XIP ON)
  set(_ra8_ns_xip XIP)
else()
  set(_ra8_ns_xip)
endif()

# ---- Secure Target --------------------------------------------------------
# Use the repository's standard macro to build the Secure side.
# This automatically handles include paths for ra8_core, ra8_hal, ra8_net_pal, ra8_usb_pal,
# ra8_board_ek_ra8d2, and compiles the Ring 5 libs/ra8_secure_app/ sources.
ra8_add_app(
  NAME ra8d2-ereader BOOT_PROFILE ns_usb_handoff CPU1_IMAGE
  STACK_BYTES 2200 MRAM_LENGTH 512K
  DESCRIPTION "Main e-reader Secure application (Bootloader + Vault)"
  LIBS ra8_mpu
       ra8_tz_secure_boot
       ra8_io_bus
       AUX_SRCS
       src/ns_main.zig
       src/ns_reader.zig
       src/er_types.zig
       src/er_nsc_guard.zig
       src/er_figure_fixture.zig
       src/er_panel.zig
       src/er_render_accel.zig
       src/er_render_accel_ns.zig
       src/er_lowpower.zig
       src/er_lowpower_ns.zig
       src/ns_pal_shims.zig
       src/cpu1_main.zig
)

# RA8_APP_UART_LOG mirrors ra8_log onto the SCI8 console (in ra8_nsc_periph_init) so
# the e-reader's logs appear on the UART -- ra8_emulator's on-screen console panel
# and a real serial terminal -- not only on the ITM/SWO trace.
target_compile_definitions(ra8d2-ereader.elf PRIVATE RA8_TRUSTZONE_ENABLE RA8_APP_UART_LOG)
target_compile_options(ra8d2-ereader.elf PRIVATE -mcmse -fshort-enums -ffreestanding)

# ---- Post-build: verify the NSC SG-veneer layout (T5-08) ------------------
add_custom_command(
  TARGET ra8d2-ereader.elf
  POST_BUILD
  COMMAND ${RA8_REPO_ROOT}/scripts/checks/check_sg_offsets.py $<TARGET_FILE:ra8d2-ereader.elf> --nm
          ${CMAKE_NM}
  VERBATIM
  COMMENT "check_sg_offsets: verifying NSC SG-veneer slot offsets (T5-08)"
)

# ---- Non-Secure Target ----------------------------------------------------
# Configures the Non-Secure ThreadX OS and the e-reader UI. ra8_add_ns_image()
# owns the CMSE implib handshake at both ends, the NS warning profile, the
# build ordering, and the merged-hex staple.
include(${RA8_REPO_ROOT}/cmake/threadx_ns.cmake)
if(NOT _ra8_has_parent
   AND CMAKE_BUILD_TYPE STREQUAL "Debug"
   AND TARGET threadx_ns
)
  target_compile_options(threadx_ns PRIVATE -Os)
endif()

# Bake the Latin-1 subset font into .rodata so the Reading body reflows real text
# with or without a microSD card present.
set(_ra8_font_zig_target "thumb-freestanding-eabihf")
set(_ra8_font_zig_cpu "cortex_m85+fp_armv8d16sp")
if(COMMAND _ra8_zig_target_for_toolchain)
  _ra8_zig_target_for_toolchain(_ra8_font_zig_target _ra8_font_zig_cpu)
endif()
set(_ra8_baked_font_obj "${CMAKE_CURRENT_BINARY_DIR}/ra8_font_literata_latin1.o")
add_custom_command(
  OUTPUT "${_ra8_baked_font_obj}"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${CMAKE_CURRENT_BINARY_DIR}/zig"
  COMMAND
    ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj -target ${_ra8_font_zig_target} -mcpu
    ${_ra8_font_zig_cpu} -O ${RA8_ZIG_OPTIMIZE} -ffunction-sections -fdata-sections
    -fno-unwind-tables -fno-compiler-rt "-Mroot=${RA8_REPO_ROOT}/libs/ra8_fonts/literata_latin1.zig"
    --cache-dir "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache" "-femit-bin=${_ra8_baked_font_obj}"
  DEPENDS "${RA8_REPO_ROOT}/libs/ra8_fonts/literata_latin1.zig"
          "${RA8_REPO_ROOT}/libs/ra8_fonts/literata_latin1.ttf"
  COMMENT "Embedding Latin-1 font via @embedFile (ra8d2-ereader)"
  VERBATIM
)
set_source_files_properties("${_ra8_baked_font_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

# ---- Non-Secure & CPU1 Zig Compilation Units -------------------------------
if(RA8_EREADER_LP_EMU_SOAK)
  set(_er_lp_emu_soak "true")
else()
  set(_er_lp_emu_soak "false")
endif()
if(RA8_EREADER_NS_XIP)
  set(_er_ns_xip_bool "true")
else()
  set(_er_ns_xip_bool "false")
endif()

set(_er_ns_zig_target "thumb-freestanding-eabihf")
set(_er_ns_zig_cpu "cortex_m85+fp_armv8d16sp")
if(COMMAND _ra8_zig_target_for_toolchain)
  _ra8_zig_target_for_toolchain(_er_ns_zig_target _er_ns_zig_cpu)
endif()

set(_er_zig_dir "${CMAKE_CURRENT_BINARY_DIR}/zig/ereader/${_er_lp_emu_soak}_${_er_ns_xip_bool}")
set(_er_lp_options_zig "${_er_zig_dir}/lp_options.zig")
file(MAKE_DIRECTORY "${_er_zig_dir}")
file(WRITE "${_er_lp_options_zig}" "pub const emu_soak: bool = ${_er_lp_emu_soak};\n"
                                   "pub const ns_xip: bool = ${_er_ns_xip_bool};\n"
)

set(_er_src_dir "${CMAKE_CURRENT_SOURCE_DIR}/src")
set(_er_zig_flags
    -target
    ${_er_ns_zig_target}
    -mcpu
    ${_er_ns_zig_cpu}
    -O
    ${RA8_ZIG_OPTIMIZE}
    -ffunction-sections
    -fdata-sections
    -fno-unwind-tables
    -fno-compiler-rt
)

set(_er_ns_main_obj "${_er_zig_dir}/ns_main.o")
add_custom_command(
  OUTPUT "${_er_ns_main_obj}"
  COMMAND
    ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj ${_er_zig_flags} --dep er_types --dep
    er_nsc_guard --dep er_figure_fixture --dep lp_options --dep ns_reader
    "-Mroot=${_er_src_dir}/ns_main.zig" ${_er_zig_flags} "-Mer_types=${_er_src_dir}/er_types.zig"
    ${_er_zig_flags} "-Mer_nsc_guard=${_er_src_dir}/er_nsc_guard.zig" ${_er_zig_flags}
    "-Mer_figure_fixture=${_er_src_dir}/er_figure_fixture.zig" ${_er_zig_flags}
    "-Mlp_options=${_er_lp_options_zig}" ${_er_zig_flags} --dep lp_options --dep er_types --dep
    er_nsc_guard --dep er_figure_fixture "-Mns_reader=${_er_src_dir}/ns_reader.zig" --cache-dir
    "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache" "-femit-bin=${_er_ns_main_obj}"
  DEPENDS "${_er_src_dir}/ns_main.zig"
          "${_er_src_dir}/ns_reader.zig"
          "${_er_src_dir}/er_types.zig"
          "${_er_src_dir}/er_nsc_guard.zig"
          "${_er_src_dir}/er_figure_fixture.zig"
          "${_er_lp_options_zig}"
  COMMENT "Building Zig Non-Secure entry unit ns_main.zig"
  VERBATIM
)

set(_er_lp_ns_obj "${_er_zig_dir}/er_lowpower_ns.o")
add_custom_command(
  OUTPUT "${_er_lp_ns_obj}"
  COMMAND
    ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj ${_er_zig_flags} --dep lp_options --dep
    er_types --dep er_nsc_guard "-Mroot=${_er_src_dir}/er_lowpower_ns.zig" ${_er_zig_flags}
    "-Mlp_options=${_er_lp_options_zig}" ${_er_zig_flags} "-Mer_types=${_er_src_dir}/er_types.zig"
    ${_er_zig_flags} "-Mer_nsc_guard=${_er_src_dir}/er_nsc_guard.zig" --cache-dir
    "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache" "-femit-bin=${_er_lp_ns_obj}"
  DEPENDS "${_er_src_dir}/er_lowpower_ns.zig" "${_er_src_dir}/er_types.zig"
          "${_er_src_dir}/er_nsc_guard.zig" "${_er_lp_options_zig}"
  COMMENT "Building Zig Non-Secure lowpower glue er_lowpower_ns.zig"
  VERBATIM
)

set(_er_accel_ns_obj "${_er_zig_dir}/er_render_accel_ns.o")
add_custom_command(
  OUTPUT "${_er_accel_ns_obj}"
  COMMAND
    ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj ${_er_zig_flags} --dep er_types --dep
    er_nsc_guard "-Mroot=${_er_src_dir}/er_render_accel_ns.zig" ${_er_zig_flags}
    "-Mer_types=${_er_src_dir}/er_types.zig" ${_er_zig_flags}
    "-Mer_nsc_guard=${_er_src_dir}/er_nsc_guard.zig" --cache-dir
    "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache" "-femit-bin=${_er_accel_ns_obj}"
  DEPENDS "${_er_src_dir}/er_render_accel_ns.zig" "${_er_src_dir}/er_types.zig"
          "${_er_src_dir}/er_nsc_guard.zig"
  COMMENT "Building Zig Non-Secure accel glue er_render_accel_ns.zig"
  VERBATIM
)

set(_er_pal_shims_obj "${_er_zig_dir}/ns_pal_shims.o")
add_custom_command(
  OUTPUT "${_er_pal_shims_obj}"
  COMMAND
    ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj ${_er_zig_flags} --dep er_types --dep
    er_nsc_guard "-Mroot=${_er_src_dir}/ns_pal_shims.zig" ${_er_zig_flags}
    "-Mer_types=${_er_src_dir}/er_types.zig" ${_er_zig_flags}
    "-Mer_nsc_guard=${_er_src_dir}/er_nsc_guard.zig" --cache-dir
    "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache" "-femit-bin=${_er_pal_shims_obj}"
  DEPENDS "${_er_src_dir}/ns_pal_shims.zig" "${_er_src_dir}/er_types.zig"
          "${_er_src_dir}/er_nsc_guard.zig"
  COMMENT "Building Zig Non-Secure PAL shims ns_pal_shims.zig"
  VERBATIM
)

set_source_files_properties(
  "${_er_ns_main_obj}" "${_er_lp_ns_obj}" "${_er_accel_ns_obj}" "${_er_pal_shims_obj}"
  PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE
)

ra8_zig_archive_for_cpu(
  _ra8_ns_ereader
  LIB
  ereader
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/board/stand_alone/ereader
)

ra8_zig_archive_for_cpu(
  _ra8_ns_wdt_sup
  LIB
  ra8_wdt_supervisor
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_display_pal
  LIB
  ra8_display_pal
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_gfx
  LIB
  ra8_gfx
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_zoom
  LIB
  zoom
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/zoom
)

ra8_zig_archive_for_cpu(
  _ra8_ns_reflow
  LIB
  ra8_reflow_parse
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/reflow
)

ra8_zig_archive_for_cpu(
  _ra8_ns_ui
  LIB
  ra8_ui
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_mem
  LIB
  ra8_mem
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_imgdec
  LIB
  ra8_imgdec
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub_fs
  LIB
  ra8_epub_fs
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub_open
  LIB
  ra8_epub_open
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub_chapter
  LIB
  ra8_epub_chapter
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub_entry
  LIB
  ra8_epub_entry
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub_xml
  LIB
  ra8_epub_xml
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub_toc
  LIB
  ra8_epub_toc
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub_miniz
  LIB
  ra8_epub_miniz
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_epub
  LIB
  ra8_epub
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/epub
)

ra8_zig_archive_for_cpu(
  _ra8_ns_xml
  LIB
  xml_reader
  CPU
  cortex_m85
  FLOAT
  hard
  DIR
  apps/shared_libs/xml
)

ra8_zig_archive_for_cpu(
  _ra8_ns_core
  LIB
  ra8_core
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_io
  LIB
  ra8_io
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_fs
  LIB
  ra8_fs
  CPU
  cortex_m85
  FLOAT
  hard
)

ra8_zig_archive_for_cpu(
  _ra8_ns_hal
  LIB
  ra8_hal
  CPU
  cortex_m85
  FLOAT
  hard
  NS_ALIAS
)

ra8_add_ns_image(
  SECURE_TARGET
  ra8d2-ereader.elf
  NAME
  ra8d2-ereader_ns
  ${_ra8_ns_xip}
  STACK_BYTES
  2200
  IMPLIB
  ${CMAKE_CURRENT_BINARY_DIR}/ra8d2_cmse_import.o
  MERGED_HEX
  ra8d2-ereader.hex
  SOURCES
  ${_er_ns_main_obj}
  ${_er_lp_ns_obj}
  ${_er_accel_ns_obj}
  ${_er_pal_shims_obj}
  ${RA8_REPO_ROOT}/apps/shared_libs/third_party/miniz/miniz.c
  ${RA8_REPO_ROOT}/apps/shared_libs/third_party/stb/stb_image_impl.c
  ${RA8_REPO_ROOT}/apps/shared_libs/third_party/stb/stb_truetype_impl.c
  ${_ra8_baked_font_obj}
  DEFINES
  RA8_TRUSTZONE_ENABLE
  RA8_PERIPH_NS_ALIAS
  RA8_USB_POLLED_ONLY
  MINIZ_NO_STDIO
  MINIZ_NO_TIME
  MINIZ_NO_MALLOC
  MINIZ_NO_DEFLATE_APIS
  MINIZ_NO_ARCHIVE_WRITING_APIS
  STBI_NO_GIF
  STBI_NO_BMP
  STBI_NO_PSD
  STBI_NO_TGA
  STBI_NO_PIC
  STBI_NO_PNM
  $<$<BOOL:${RA8_EREADER_NS_XIP}>:RA8_EREADER_NS_XIP>
  $<$<BOOL:${RA8_EREADER_LP_EMU_SOAK}>:RA8_EREADER_LP_EMU_SOAK>
  COMPILE_OPTIONS
  -Os
  INCLUDES
  ${CMAKE_CURRENT_SOURCE_DIR}/inc
  ${CMAKE_CURRENT_SOURCE_DIR}/src
  ${RA8_REPO_ROOT}/arch/armv8m/inc
  ${RA8_REPO_ROOT}/libs/ra8_core/inc
  ${RA8_REPO_ROOT}/libs/ra8_ui/inc
  ${RA8_REPO_ROOT}/libs/ra8_mem/inc
  ${RA8_REPO_ROOT}/libs/ra8_imgdec/inc
  ${RA8_REPO_ROOT}/libs/ra8_jpeg/inc
  ${RA8_REPO_ROOT}/apps/shared_libs/webp/inc
  ${RA8_REPO_ROOT}/apps/shared_libs/third_party/stb
  ${RA8_REPO_ROOT}/soc/ra8/inc
  ${RA8_REPO_ROOT}/libs/ra8_hal/inc
  ${RA8_REPO_ROOT}/libs/ra8_nsc/inc
  ${RA8_REPO_ROOT}/libs/ra8_board_ek_ra8d2/inc
  ${RA8_REPO_ROOT}/libs/ra8_wdt_supervisor/inc
  ${RA8_REPO_ROOT}/libs/ra8_display_pal/inc
  ${RA8_REPO_ROOT}/libs/ra8_gfx/inc
  ${RA8_REPO_ROOT}/libs/ra8_io/inc
  ${RA8_REPO_ROOT}/libs/ra8_fs/inc
  ${RA8_REPO_ROOT}/apps/shared_libs/zoom/inc
  ${RA8_REPO_ROOT}/apps/shared_libs/reflow/inc
  ${RA8_REPO_ROOT}/apps/shared_libs/reflow/src
  ${RA8_REPO_ROOT}/apps/shared_libs/epub/inc
  ${RA8_REPO_ROOT}/apps/shared_libs/epub/src
  ${RA8_REPO_ROOT}/apps/shared_libs/xml/inc
  ${RA8_REPO_ROOT}/apps/shared_libs/third_party/miniz
  ${RA8_REPO_ROOT}/examples/ek_ra8d2/hw_validated/hil/ereader_ui/inc
  ${RA8_REPO_ROOT}/libs/if/inc
  LINK_LIBS
  ${_ra8_ns_ereader}
  ${_ra8_ns_wdt_sup}
  ${_ra8_ns_display_pal}
  ${_ra8_ns_gfx}
  ${_ra8_ns_zoom}
  ${_ra8_ns_reflow}
  ${_ra8_ns_ui}
  ${_ra8_ns_epub_fs}
  ${_ra8_ns_epub_open}
  ${_ra8_ns_epub_chapter}
  ${_ra8_ns_epub_entry}
  ${_ra8_ns_epub_xml}
  ${_ra8_ns_epub_toc}
  ${_ra8_ns_epub_miniz}
  ${_ra8_ns_epub}
  ${_ra8_ns_xml}
  ${_ra8_ns_imgdec}
  ${_ra8_ns_mem}
  ${_ra8_ns_core}
  ${_ra8_ns_io}
  ${_ra8_ns_fs}
  ${_ra8_ns_hal}
  m
  gcc
  threadx_ns
)

set_property(
  SOURCE ${RA8_REPO_ROOT}/apps/shared_libs/third_party/miniz/miniz.c
         ${RA8_REPO_ROOT}/apps/shared_libs/third_party/stb/stb_image_impl.c
  APPEND
  PROPERTY COMPILE_OPTIONS "-w"
)

set_property(
  SOURCE ${RA8_REPO_ROOT}/apps/shared_libs/third_party/stb/stb_truetype_impl.c
  APPEND
  PROPERTY COMPILE_OPTIONS
           "-w"
           "-include"
           "${RA8_REPO_ROOT}/apps/shared_libs/reflow/inc/ra8_stbtt_alloc.h"
           "-DSTBTT_malloc(x,u)=ra8_stbtt_malloc(x)"
           "-DSTBTT_free(x,u)=ra8_stbtt_free(x)"
)

add_custom_target(ra8d2-ereader_ns_zig_ereader DEPENDS ${_ra8_ns_ereader})
add_custom_target(ra8d2-ereader_ns_zig_wdt_supervisor DEPENDS ${_ra8_ns_wdt_sup})
add_custom_target(ra8d2-ereader_ns_zig_display_pal DEPENDS ${_ra8_ns_display_pal})
add_custom_target(ra8d2-ereader_ns_zig_gfx DEPENDS ${_ra8_ns_gfx})
add_custom_target(ra8d2-ereader_ns_zig_zoom DEPENDS ${_ra8_ns_zoom})
add_custom_target(ra8d2-ereader_ns_zig_reflow DEPENDS ${_ra8_ns_reflow})
add_custom_target(ra8d2-ereader_ns_zig_ui DEPENDS ${_ra8_ns_ui})
add_custom_target(ra8d2-ereader_ns_zig_mem DEPENDS ${_ra8_ns_mem})
add_custom_target(ra8d2-ereader_ns_zig_imgdec DEPENDS ${_ra8_ns_imgdec})
add_custom_target(ra8d2-ereader_ns_zig_epub_fs DEPENDS ${_ra8_ns_epub_fs})
add_custom_target(ra8d2-ereader_ns_zig_epub_open DEPENDS ${_ra8_ns_epub_open})
add_custom_target(ra8d2-ereader_ns_zig_epub_chapter DEPENDS ${_ra8_ns_epub_chapter})
add_custom_target(ra8d2-ereader_ns_zig_epub_entry DEPENDS ${_ra8_ns_epub_entry})
add_custom_target(ra8d2-ereader_ns_zig_epub_xml DEPENDS ${_ra8_ns_epub_xml})
add_custom_target(ra8d2-ereader_ns_zig_epub_toc DEPENDS ${_ra8_ns_epub_toc})
add_custom_target(ra8d2-ereader_ns_zig_epub_miniz DEPENDS ${_ra8_ns_epub_miniz})
add_custom_target(ra8d2-ereader_ns_zig_epub DEPENDS ${_ra8_ns_epub})
add_custom_target(ra8d2-ereader_ns_zig_xml DEPENDS ${_ra8_ns_xml})
add_custom_target(ra8d2-ereader_ns_zig_core DEPENDS ${_ra8_ns_core})
add_custom_target(ra8d2-ereader_ns_zig_io DEPENDS ${_ra8_ns_io})
add_custom_target(ra8d2-ereader_ns_zig_fs DEPENDS ${_ra8_ns_fs})
add_custom_target(ra8d2-ereader_ns_zig_hal DEPENDS ${_ra8_ns_hal})
add_dependencies(
  ra8d2-ereader_ns.elf
  ra8d2-ereader_ns_zig_ereader
  ra8d2-ereader_ns_zig_wdt_supervisor
  ra8d2-ereader_ns_zig_display_pal
  ra8d2-ereader_ns_zig_gfx
  ra8d2-ereader_ns_zig_zoom
  ra8d2-ereader_ns_zig_reflow
  ra8d2-ereader_ns_zig_ui
  ra8d2-ereader_ns_zig_mem
  ra8d2-ereader_ns_zig_imgdec
  ra8d2-ereader_ns_zig_epub_fs
  ra8d2-ereader_ns_zig_epub_open
  ra8d2-ereader_ns_zig_epub_chapter
  ra8d2-ereader_ns_zig_epub_entry
  ra8d2-ereader_ns_zig_epub_xml
  ra8d2-ereader_ns_zig_epub_toc
  ra8d2-ereader_ns_zig_epub_miniz
  ra8d2-ereader_ns_zig_epub
  ra8d2-ereader_ns_zig_xml
  ra8d2-ereader_ns_zig_core
  ra8d2-ereader_ns_zig_io
  ra8d2-ereader_ns_zig_fs
  ra8d2-ereader_ns_zig_hal
)

# ---- Secondary Cortex-M33 Image (RA8FW-250 hold-page supervisor) ----------
set(_er_cpu1_zig_dir "${CMAKE_CURRENT_BINARY_DIR}/zig/cpu1")
set(_er_cpu1_zig_flags
    -target
    thumb-freestanding-eabihf
    -mcpu
    cortex_m33+fp_armv8d16sp
    -O
    ${RA8_ZIG_OPTIMIZE}
    -fno-unwind-tables
    -fno-compiler-rt
)
set(_er_cpu1_obj "${_er_cpu1_zig_dir}/cpu1_main.o")
add_custom_command(
  OUTPUT "${_er_cpu1_obj}"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${_er_cpu1_zig_dir}"
  COMMAND
    ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj ${_er_cpu1_zig_flags} --dep er_types
    "-Mroot=${_er_src_dir}/cpu1_main.zig" ${_er_cpu1_zig_flags}
    "-Mer_types=${_er_src_dir}/er_types.zig" --cache-dir "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache"
    "-femit-bin=${_er_cpu1_obj}"
  DEPENDS "${_er_src_dir}/cpu1_main.zig" "${_er_src_dir}/er_types.zig"
  COMMENT "Building Zig Cortex-M33 supervisor cpu1_main.zig"
  VERBATIM
)
set_source_files_properties("${_er_cpu1_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

ra8_add_cpu1_image(
  PARENT ra8d2-ereader
  NAME ra8d2-ereader_cpu1
  INCLUDES ${CMAKE_CURRENT_SOURCE_DIR}/inc ${RA8_REPO_ROOT}/soc/ra8/inc
           ${RA8_REPO_ROOT}/libs/ra8_hal/inc
)

if(TARGET ra8d2-ereader_cpu1.elf)
  target_sources(ra8d2-ereader_cpu1.elf PRIVATE "${_er_cpu1_obj}")
  set_target_properties(ra8d2-ereader_cpu1.elf PROPERTIES LINKER_LANGUAGE C)
  target_compile_definitions(ra8d2-ereader_cpu1.elf PRIVATE RA8_BUILD_FOR_CPU1 RA8_LOG_LEVEL=0)
  if(NOT TARGET ra8d2-ereader_cpu1.elf_zig_ra8_hal_cortex_m33)
    ra8_link_zig_library_for_cpu(
      TARGET
      ra8d2-ereader_cpu1.elf
      LIB
      ra8_hal
      CPU
      cortex_m33
      FLOAT
      hard
    )
  endif()
  ra8_zig_archive_for_cpu(
    _ereader_c1_core
    LIB
    ra8_core
    CPU
    cortex_m33
    FLOAT
    hard
  )
  target_link_libraries(ra8d2-ereader_cpu1.elf PRIVATE "${_ereader_c1_core}")
endif()
