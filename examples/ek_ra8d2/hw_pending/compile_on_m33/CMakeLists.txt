# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-app CMake stub for `compile_on_m33`. The Cortex-M85 (CPU0) image is built
# by the shared cmake/ra8_add_app.cmake recipe and links book so it can run
# book_validate on the blob the M33 emits. The Cortex-M33 (CPU1) image is a
# second executable that links the zero-heap RABOOK1 emitter (rabook_compile)
# and is objcopy'd into the M85 ELF so one SWD flash drops both cores' images.
#
# Standalone:  cmake -S . -B build -DCMAKE_TOOLCHAIN_FILE=<repo>/cmake/toolchain-ra8d2.cmake
# Embedded:    pulled in by the top-level CMakeLists via add_subdirectory().
#
#
cmake_minimum_required(VERSION 3.20)

# A standalone `cmake -S . -B build` makes this file the top-level listfile,
# which CMake requires to contain a literal, direct project() call. The
# aggregate repo-root build instead pulls this app in via add_subdirectory()
# (project() is already called at the root), so guard on PARENT_DIRECTORY to
# avoid a redundant nested sub-project. ra8_add_app() below re-runs project() in
# the standalone case to apply the shared VERSION and the app description.
get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
if(NOT _ra8_has_parent)
  project(compile_on_m33 LANGUAGES C ASM)
endif()

# Find the repo root from this app dir, depth-independent.
set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")

ra8_add_app(
  NAME compile_on_m33 CPU1_IMAGE
  STACK_BYTES 4096 AUX_SRCS src/cpu1_main.zig
  DESCRIPTION "Dual-core M85 + M33: M33 runs the RABOOK1 emitter, M85 validates (#149b)"
)

# The M85 image needs book_validate plus the header-only book.h inline
# accessors. Link the migrated ra8_book archive directly rather than LIBS so
# the standalone image keeps its explicit dependency set.
_ra8_app_zig_library(
  ra8_book "${RA8_REPO_ROOT}/apps/shared_libs/book" _c0_book_archive _c0_book_stamp
)
add_custom_target(compile_on_m33_zig_ra8_book DEPENDS "${_c0_book_stamp}")
add_dependencies(compile_on_m33.elf compile_on_m33_zig_ra8_book)
target_link_libraries(compile_on_m33.elf PRIVATE "${_c0_book_archive}" gcc)
target_include_directories(compile_on_m33.elf PRIVATE ${RA8_REPO_ROOT}/apps/shared_libs/book/inc)

#############################################################################
# Second (Cortex-M33 / CPU1) image, embedded into the M85 ELF.
# The shared cmake/ra8_add_cpu1_image() helper builds cpu1_main.c as a
# freestanding M33 executable and links its .cpu1_image blob into the M85 ELF;
# linker_script.ld pins .cpu1_image at ORIGIN(MRAM_CPU1) (0x020C0000).
#
# Unlike the header-only ereader_m33 reader, this image actually LINKS the
# zero-heap RABOOK1 emitter (apps/shared_libs/rabook_compile/src/rabook_compile.c),
# so it needs book's and rabook_compile's include dirs. The emitter only
# leans on memcpy/memset/strlen (newlib) plus ra8_log/ra8_check macros; defining
# RA8_LOG_LEVEL=0 collapses every ra8_log call to a no-op so no logging backend is
# dragged into the second core (it would otherwise resolve to ra8_log_emit_*).
#############################################################################
ra8_add_cpu1_image(
  PARENT compile_on_m33
  NAME compile_on_m33_cpu1
  SOURCES src/cpu1_main.zig
  INCLUDES ${RA8_REPO_ROOT}/apps/shared_libs/book/inc
           ${RA8_REPO_ROOT}/soc/ra8/inc
           ${RA8_REPO_ROOT}/libs/ra8_hal/inc
           ${RA8_REPO_ROOT}/apps/shared_libs/rabook_compile/inc
           ${RA8_REPO_ROOT}/apps/shared_libs/epub/inc
           ${RA8_REPO_ROOT}/apps/shared_libs/epub/src
           ${RA8_REPO_ROOT}/libs/ra8_mem/inc
           ${RA8_REPO_ROOT}/apps/shared_libs/reflow/inc
           ${RA8_REPO_ROOT}/libs/ra8_imgdec/inc
           ${RA8_REPO_ROOT}/libs/ra8_fs/inc
           ${RA8_REPO_ROOT}/apps/shared_libs/xml/inc
           ${RA8_REPO_ROOT}/apps/shared_libs/third_party/miniz
)

# Stage a1 -- the M33 runs the REAL text/CSS/SVG EPUB->RABOOK1 compile. It
# links the EPUB front end (miniz ZIP + bounded XML reader) plus the rabook pipeline
# and emitter, and cpu1_main.c calls rabook_compile_from_epub_to_buffer over
# the baked parity fixture (no filesystem -- it finalizes into the shared SRAM2
# buffer). RA8_RABOOK_NO_RASTER compiles out the stb_image raster path (the
# fixture cover is an SVG, stored verbatim), so stb is NOT linked; the FS-writing
# rabook_compile_from_epub is unreferenced and --gc-sections drops it, so
# ra8_fs.c is not linked either (only ra8_fs.h is on the include path).
if(TARGET compile_on_m33_cpu1.elf)
  # The assertion sink comes on through ra8_cpu1_add_first_party_sources(),
  # which bolts it onto the image AND applies the per-source first-party
  # profile (-Wall -Wextra -Werror ... -Wstack-usage=2048 -fstack-usage), the
  # same set ra8_add_cpu1_image() puts on cpu1_main.c. It compiles clean on it
  # under arm-none-eabi-gcc 13.3.1 at this image's -Os with RA8_LOG_LEVEL=0
  # (T1-09).
  # The assertion sink itself is Zig now: miniz MZ_ASSERT and core
  # assertions still route to ra8_fatal_error(), but it is a weak export of
  # the cross-built ra8_core archive ra8_add_cpu1_image() already links for
  # this core, not a hand-picked TU.
  # epub still guards its ZIP entries through the shared decompression-limits
  # policy (epub_zip_guard.c -> ra8_decomp_limits_*), but that policy is Zig
  # now, so it arrives in the cross-built ra8_core archive
  # ra8_add_cpu1_image() already links for this core rather than as a
  # hand-picked TU.
  #   - ra8_ipc.c: the M33 side of the RA8FW-250 mode-switch IPC path. It joins the
  #     bar here now that its channel-regs cast no longer trips
  #     -Wbad-function-cast; its inventory rows are gone.
  #   - the rabook_compile emitter and the xml parser: this image's whole
  #     reason to exist (cpu1_main.c calls rabook_compile_from_epub_to_buffer
  #     over the parser and emitter). Measured on the profile at this image's
  #     -Os: all eight compile clean, and none of the parse or emit frames
  #     reaches -Wstack-usage=2048, so the emitter path now carries real stack
  #     evidence instead of none. Their rows are gone from the inventory.
  #   - the epub front end: the ZIP reader, the XHTML/TOC shims and the image
  #     import path cpu1_main.c drives through
  #     rabook_compile_from_epub_to_buffer. The glob is still a glob, so a new
  #     epub TU lands on the profile the day it is written instead of
  #     escaping it. Measured on the profile at this image's -Os: all ten
  #     compile clean and none reaches -Wstack-usage=2048, so the EPUB parse
  #     path now carries real stack evidence. Their rows were the last ten in
  #     the inventory, which is now empty.
  _ra8_zig_build_archive(
    rabook_compile_no_raster
    "${RA8_REPO_ROOT}/apps/shared_libs/rabook_compile"
    thumb-freestanding-eabihf
    cortex_m33
    _c1_rabook_archive
  )
  add_custom_target(compile_on_m33_cpu1_zig_rabook DEPENDS "${_c1_rabook_archive}")
  add_dependencies(compile_on_m33_cpu1.elf compile_on_m33_cpu1_zig_rabook)
  # The XML reader and EPUB front end are Zig archives now: cross-build them
  # for cortex_m33 and link them inside --start-group/--end-group alongside
  # ra8_core so __aeabi_* helpers emitted in ARM release builds resolve even
  # across archive link-order edges.
  _ra8_zig_build_archive(
    xml_reader
    "${RA8_REPO_ROOT}/apps/shared_libs/xml"
    thumb-freestanding-eabihf
    cortex_m33
    _c1_xml_archive
  )
  add_custom_target(compile_on_m33_cpu1_zig_xml_reader DEPENDS "${_c1_xml_archive}")
  add_dependencies(compile_on_m33_cpu1.elf compile_on_m33_cpu1_zig_xml_reader)

  _ra8_zig_build_archive(
    ra8_epub
    "${RA8_REPO_ROOT}/apps/shared_libs/epub"
    thumb-freestanding-eabihf
    cortex_m33
    _c1_epub_archive
  )
  add_custom_target(compile_on_m33_cpu1_zig_ra8_epub DEPENDS "${_c1_epub_archive}")
  add_dependencies(compile_on_m33_cpu1.elf compile_on_m33_cpu1_zig_ra8_epub)

  ra8_zig_archive_for_cpu(
    _c1_core_archive
    LIB
    ra8_core
    CPU
    cortex_m33
    FLOAT
    hard
  )
  ra8_zig_archive_for_cpu(
    _c1_hal_archive
    LIB
    ra8_hal
    CPU
    cortex_m33
    FLOAT
    hard
  )
  add_custom_target(compile_on_m33_cpu1_zig_ra8_hal DEPENDS "${_c1_hal_archive}")
  add_dependencies(compile_on_m33_cpu1.elf compile_on_m33_cpu1_zig_ra8_hal)
  get_filename_component(_c1_epub_dir "${_c1_epub_archive}" DIRECTORY)
  target_link_directories(compile_on_m33_cpu1.elf PRIVATE "${_c1_epub_dir}")
  target_link_libraries(
    compile_on_m33_cpu1.elf
    PRIVATE -Wl,--start-group
            "${_c1_rabook_archive}"
            "${_c1_xml_archive}"
            -lra8_epub_open
            -lra8_epub_chapter
            -lra8_epub_entry
            -lra8_epub_xml
            -lra8_epub_toc
            -lra8_epub_miniz
            -lra8_epub_img_import
            "${_c1_epub_archive}"
            "${_c1_core_archive}"
            "${_c1_hal_archive}"
            gcc
            -Wl,--end-group
  )
  set_property(
    TARGET compile_on_m33_cpu1.elf
    APPEND
    PROPERTY LINK_DEPENDS
             "${_c1_rabook_archive}"
             "${_c1_xml_archive}"
             "${_c1_epub_archive}"
             "${_c1_core_archive}"
             "${_c1_hal_archive}"
  )
  # Still plain target_sources(): vendored miniz.c only (SOUP, deliberately
  # outside the first-party bar). Every first-party TU on this image now goes
  # through the opt-in above, so the escape inventory holds no rows for it.
  target_sources(
    compile_on_m33_cpu1.elf PRIVATE ${RA8_REPO_ROOT}/apps/shared_libs/third_party/miniz/miniz.c
  )
  # MINIZ_NO_STDIO/NO_TIME on EVERY TU that includes miniz.h (miniz.c + epub)
  # so the header ABI matches and miniz.c's fopen/utime file path (absent on
  # bare-metal newlib) is dropped -- epub uses only the in-memory reader.
  target_compile_definitions(
    compile_on_m33_cpu1.elf
    PRIVATE RA8_LOG_LEVEL=0
            MINIZ_NO_STDIO
            MINIZ_NO_TIME
            MINIZ_NO_MALLOC
            RA8_RABOOK_NO_RASTER
  )
  # miniz.c needs the same -fno-strict-aliasing the M85 SOUP build uses, or the
  # M33 blob diverges from the byte-identical M85 path (a prior host divergence
  # was exactly miniz strict-aliasing UB under -Os).
  #
  # It carries NO -Wno flags, deliberately. It used to carry six, under the note
  # "vendored miniz.c cannot satisfy the first-party -Werror set". There is no
  # -Werror set reaching miniz.c to satisfy: ra8_add_cpu1_image() applies the
  # project warning profile PER-SOURCE to the helper's own SOURCES, and this app
  # bolts its CPU1 translation units on with target_sources(), so every bolted-on
  # source -- miniz.c included -- compiles at -mcpu=cortex-m33 ... -Os with no
  # -Wall at all (the gap is the standing TODO(T1-09) in
  # cmake/ra8_add_app.cmake). src/cpu1_main.zig is NOT in that gap: it is a helper
  # SOURCES entry, so it does carry the full profile, which compile_commands.json
  # confirms. Compiling miniz.c with all six removed, under arm-none-eabi-gcc
  # 13.3.1 at the -Os this image uses, emits nothing. Six flags that mask nothing
  # are worse than none: they read as evidence that this image is warning-gated
  # when it is not. When T1-09 lands, re-measure and re-add whatever actually
  # fires.
  #
  # A first-party M33 source added here belongs on
  # ra8_cpu1_add_first_party_sources(); miniz.c is SOUP and stays off it.
  set_property(
    SOURCE ${RA8_REPO_ROOT}/apps/shared_libs/third_party/miniz/miniz.c
    APPEND
    PROPERTY COMPILE_OPTIONS -fno-strict-aliasing
  )
  # Force-keep the parser/emitter entry points the linker would otherwise
  # --gc-sections away (cpu1_main.c only calls the emitter PoC), so the .map
  # measures the real text/CSS/SVG back-end cost against the 256 KiB budget.
  target_link_options(
    compile_on_m33_cpu1.elf
    PRIVATE
    -Wl,--undefined=epub_open
    -Wl,--undefined=ra8_rabook_xml_parse_chapter
    -Wl,--undefined=ra8_rabook_finalize
  )
endif()
