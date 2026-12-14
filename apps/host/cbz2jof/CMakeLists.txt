# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# apps/host/cbz2jof -- CBZ to JOF host converter: native DEV MACHINE
# executables (x86_64 / arm64), NOT ARM ELFs.
#
# Both `cbz2jof` and `jof-worker` are built and tested through the package's
# pure-Zig build graph (RA8FW-1583).

cmake_minimum_required(VERSION 3.20)
project(cbz2jof NONE)

enable_testing()

find_program(ZIG_EXECUTABLE NAMES zig REQUIRED)

set(CBZ2JOF_ZIG_PREFIX ${CMAKE_CURRENT_BINARY_DIR}/zig-out)
set(CBZ2JOF_ZIG_WORKER ${CBZ2JOF_ZIG_PREFIX}/bin/jof-worker)
set(CBZ2JOF_ZIG_CLI ${CBZ2JOF_ZIG_PREFIX}/bin/cbz2jof)
set(CBZ2JOF_STAGED_SUBDIR_WORKER ${CMAKE_CURRENT_BINARY_DIR}/worker/jof-worker)
set(CBZ2JOF_STAGED_WORKER ${CMAKE_CURRENT_BINARY_DIR}/jof-worker)
set(CBZ2JOF_CLI ${CMAKE_CURRENT_BINARY_DIR}/cbz2jof)

add_custom_target(
  cbz2jof_zig ALL
  COMMAND ${ZIG_EXECUTABLE} build --prefix ${CBZ2JOF_ZIG_PREFIX}
  COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_CURRENT_BINARY_DIR}/worker
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${CBZ2JOF_ZIG_WORKER} ${CBZ2JOF_STAGED_SUBDIR_WORKER}
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${CBZ2JOF_ZIG_WORKER} ${CBZ2JOF_STAGED_WORKER}
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${CBZ2JOF_ZIG_CLI} ${CBZ2JOF_CLI}
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
  BYPRODUCTS ${CBZ2JOF_ZIG_WORKER} ${CBZ2JOF_ZIG_CLI} ${CBZ2JOF_STAGED_SUBDIR_WORKER} ${CBZ2JOF_STAGED_WORKER} ${CBZ2JOF_CLI}
  COMMENT "Building pure-Zig cbz2jof CLI and jof-worker"
  VERBATIM
)

add_test(
  NAME cbz2jof_zig_tests
  COMMAND ${ZIG_EXECUTABLE} build test
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
)
set_tests_properties(cbz2jof_zig_tests PROPERTIES TIMEOUT 180)
