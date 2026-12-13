# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# apps/host/cbz2jof -- CBZ to JOF host converter: a native DEV MACHINE
# executable (x86_64 / arm64), NOT an ARM ELF.
#
# Both the Go CLI and jof-worker are built through the package's Zig build graph
# (no standalone C source files remain in src/).

cmake_minimum_required(VERSION 3.20)
project(cbz2jof NONE)

enable_testing()

find_program(ZIG_EXECUTABLE NAMES zig REQUIRED)
find_program(CBZ2JOF_GO_EXECUTABLE NAMES go)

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
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
  BYPRODUCTS ${CBZ2JOF_ZIG_WORKER} ${CBZ2JOF_STAGED_SUBDIR_WORKER} ${CBZ2JOF_STAGED_WORKER}
  COMMENT "Building Zig jof-worker (and cbz2jof Go CLI if Go is available)"
  VERBATIM
)

if(CBZ2JOF_GO_EXECUTABLE)
  add_custom_target(
    cbz2jof_cli ALL
    DEPENDS cbz2jof_zig
    COMMAND ${CMAKE_COMMAND} -E copy_if_different ${CBZ2JOF_ZIG_CLI} ${CBZ2JOF_CLI}
    BYPRODUCTS ${CBZ2JOF_CLI}
    COMMENT "Staging cbz2jof CLI beside jof-worker"
    VERBATIM
  )

  set(CBZ2JOF_GO_DIR ${CMAKE_CURRENT_SOURCE_DIR}/go)
  add_test(
    NAME cbz2jof_go_unit
    COMMAND ${CBZ2JOF_GO_EXECUTABLE} test ./...
    WORKING_DIRECTORY ${CBZ2JOF_GO_DIR}
  )
  set_tests_properties(cbz2jof_go_unit PROPERTIES TIMEOUT 120)

  add_test(
    NAME cbz2jof_go_realworker
    COMMAND ${CBZ2JOF_GO_EXECUTABLE} test -tags realworker ./tests/
    WORKING_DIRECTORY ${CBZ2JOF_GO_DIR}
  )
  set_tests_properties(
    cbz2jof_go_realworker
    PROPERTIES TIMEOUT 180 LABELS "integration" ENVIRONMENT "CBZ2JOF_WORKER=${CBZ2JOF_STAGED_WORKER}"
  )
endif()
