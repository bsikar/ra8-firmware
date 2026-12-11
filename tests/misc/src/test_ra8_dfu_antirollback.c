/**
 * @file test_ra8_dfu_antirollback.c
 * @brief Host unit tests for the DFU anti-rollback (downgrade) gate.
 *
 * @details
 * Drives ``ra8_rot_antirollback_check`` (the pure downgrade policy) and
 * ``ra8_rot_antirollback_verify`` (read -> policy -> commit over an injected
 * storage vtable). A file-local mock store exercises the accept-and-commit,
 * equal-accept, downgrade-reject, null-store, and read-failure paths. The
 * hardware ``ARC_SEC``-backed default store is then driven through its full
 * monotonic contract (initial 0, commit persists monotonically up to 64,
 * same/older is a no-op, versions above 64 fail closed with
 * ``k_ra8_err_out_of_range``, and verify denies a downgrade and accepts
 * same-or-newer).
 *
 * @note On target the durable counter lives in the dedicated 64-bit hardware
 *       Secure Anti-Rollback Counter ``ARC_SEC`` at ``0x02F27E00`` (values
 *       0..64, accessed via ``ra8_flash_arc_read`` and
 *       ``ra8_flash_arc_increment``). Under ``RA8_OFF_TARGET`` the default
 *       store drives the same sequencing logic over an in-RAM 64-step shadow;
 *       silicon and ``ra8_emulator`` exercise the real MACI path.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

/*
 * Anti-rollback is a Zig archive: this suite links ``ra8_rot``
 * and drives the gate through the declarations in ra8_dfu_antirollback.h.
 * It used to #define RA8_ENABLE_ROOT_OF_TRUST and #include the .c, because
 * the implementation compiled to an empty translation unit with the flag
 * off. The opt-in is a link decision now -- which apps link the archive --
 * so neither the define nor the white-box include has anything left to do.
 */

#include <stdint.h>

#include "ra8_dfu_antirollback.h"
#include "ra8_err.h"
#include "unity_minimal.h"

/**
 * @enum test_arb_const_t
 * @brief Stored / image version fixtures used by the anti-rollback tests.
 */
typedef enum : uint32_t {
  k_test_arb_stored   = 5U,  /**< Baseline stored highest-accepted version.   */
  k_test_arb_newer    = 7U,  /**< A newer image version (accepted).           */
  k_test_arb_older    = 3U,  /**< An older image version (rejected).          */
  k_test_arb_arc_max  = 64U, /**< Maximum 64-bit ARC_SEC monotonic version.   */
  k_test_arb_arc_over = 65U, /**< First version above 64-bit ARC_SEC ceiling. */
} test_arb_const_t;

/** @brief Mock backing: the value the mock read reports as the stored minimum. */
static uint32_t s_mock_stored = 0U;
/** @brief Mock backing: status the mock read returns (injects read failures). */
static ra8_err_t s_mock_read_result = k_ra8_ok;
/** @brief Mock backing: status the mock commit returns (injects commit fails). */
static ra8_err_t s_mock_commit_result = k_ra8_ok;
/** @brief Mock backing: set true once the mock commit has been invoked. */
static bool s_mock_commit_called = false;
/** @brief Mock backing: the version value passed to the mock commit. */
static uint32_t s_mock_committed = 0U;

/**
 * @brief Mock store read: report ::s_mock_stored with ::s_mock_read_result.
 * @param[out] out_min_version Receives the mock stored version; non-NULL.
 * @return ::s_mock_read_result (``k_ra8_ok`` unless a failure was injected).
 * @retval k_ra8_ok           Stored value reported.
 * @retval k_ra8_err_null_ptr ``out_min_version`` is NULL.
 * @pre ``mock_reset`` ran to seed the backing state.
 * @pre ``out_min_version`` is the caller's sink.
 * @post ``*out_min_version`` holds ::s_mock_stored when non-NULL.
 * @post No global mock state is mutated.
 * @note Test-only helper.
 * @since 0.1.0
 */
static ra8_err_t mock_read(uint32_t* out_min_version)
{
  if (out_min_version == nullptr) {
    return k_ra8_err_null_ptr;
  }
  *out_min_version = s_mock_stored;
  return s_mock_read_result;
}

/**
 * @brief Mock store commit: record the version and return ::s_mock_commit_result.
 * @param[in] new_version Version the gate asks to persist.
 * @return ::s_mock_commit_result (``k_ra8_ok`` unless a failure was injected).
 * @retval k_ra8_ok Commit recorded.
 * @pre ``mock_reset`` ran to seed the backing state.
 * @pre The gate accepted the image before reaching commit.
 * @post ::s_mock_committed holds ``new_version`` and ::s_mock_commit_called is true.
 * @post No other global state is mutated.
 * @note Test-only helper.
 * @since 0.1.0
 */
static ra8_err_t mock_commit(uint32_t new_version)
{
  s_mock_committed     = new_version;
  s_mock_commit_called = true;
  return s_mock_commit_result;
}

/** @brief A fully-wired mock store (both accessors non-NULL). */
static const ra8_rot_antirollback_store_t s_mock_store = {
  .read   = mock_read,
  .commit = mock_commit,
};

/**
 * @brief Reset the mock backing to a known-good state with the given stored min.
 * @param[in] stored Value the mock read will report as the stored minimum.
 * @pre The test is about to drive a fresh verify/check sequence.
 * @pre ``stored`` is the desired baseline highest-accepted version.
 * @post Read and commit results are ``k_ra8_ok``; commit-called is false.
 * @post ::s_mock_committed is cleared to zero.
 * @note Test-only helper.
 * @since 0.1.0
 */
static void mock_reset(uint32_t stored)
{
  s_mock_stored        = stored;
  s_mock_read_result   = k_ra8_ok;
  s_mock_commit_result = k_ra8_ok;
  s_mock_commit_called = false;
  s_mock_committed     = 0U;
}

/**
 * @brief Pure policy: newer / equal accept, older reject (MC/DC on the compare).
 *
 * @par MC/DC:
 * Decision: ``if (image_version < stored_min_version)`` (1 condition).
 * - Vector 1: image=7, stored=5 -> false -> ACCEPT (k_ra8_ok).
 * - Vector 2: image=3, stored=5 -> true  -> REJECT (k_ra8_err_validation_failed).
 * Vectors 1+2 flip the single condition and the outcome: minimal MC/DC
 * (N+1 = 2 for N=1). Vector 3 (image=5, stored=5) is the equality boundary --
 * still false -> ACCEPT, proving ``>=`` (not ``>``).
 *
 * @pre None.
 * @pre None.
 * @post No persistent side effects.
 * @post No global state changes.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_check_policy_mcdc(void)
{
  TEST_BEGIN("anti-rollback: check newer/equal accept, older reject (MC/DC)");

  /* Vector 1: newer -> condition false -> accept. */
  TEST_ASSERT_EQ(
    k_ra8_ok,
    ra8_rot_antirollback_check((uint32_t)k_test_arb_newer, (uint32_t)k_test_arb_stored));
  /* Vector 2: older -> condition true -> reject. */
  TEST_ASSERT_EQ(
    k_ra8_err_validation_failed,
    ra8_rot_antirollback_check((uint32_t)k_test_arb_older, (uint32_t)k_test_arb_stored));
  /* Vector 3: equal boundary -> condition false -> accept. */
  TEST_ASSERT_EQ(
    k_ra8_ok,
    ra8_rot_antirollback_check((uint32_t)k_test_arb_stored, (uint32_t)k_test_arb_stored));

  TEST_END("anti-rollback: check newer/equal accept, older reject (MC/DC)");
}

/**
 * @brief Verify: a newer image is accepted and the counter is advanced.
 *
 * @par MC/DC: not applicable -- happy-path control vector. Each guard in
 *      ``ra8_rot_antirollback_verify`` is a single condition; this establishes
 *      the all-false control the deny tests below vary against.
 *
 * @pre None.
 * @pre None.
 * @post No persistent side effects.
 * @post No global state changes.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_verify_newer_accept_commits(void)
{
  TEST_BEGIN("anti-rollback: verify newer -> accept + commit");

  mock_reset((uint32_t)k_test_arb_stored);
  TEST_ASSERT_EQ(k_ra8_ok, ra8_rot_antirollback_verify(&s_mock_store, (uint32_t)k_test_arb_newer));
  /* Accept advances the durable counter to the new version. */
  TEST_ASSERT(s_mock_commit_called);
  TEST_ASSERT_EQ(k_test_arb_newer, s_mock_committed);

  TEST_END("anti-rollback: verify newer -> accept + commit");
}

/**
 * @brief Verify: an equal version is accepted (re-flash) and committed.
 *
 * @par MC/DC: not applicable -- exercises the ``>=`` equality boundary through
 *      the full verify flow; the policy compare's MC/DC lives in
 *      ``test_check_policy_mcdc``.
 *
 * @pre None.
 * @pre None.
 * @post No persistent side effects.
 * @post No global state changes.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_verify_equal_accept_commits(void)
{
  TEST_BEGIN("anti-rollback: verify equal -> accept + commit");

  mock_reset((uint32_t)k_test_arb_stored);
  TEST_ASSERT_EQ(k_ra8_ok, ra8_rot_antirollback_verify(&s_mock_store, (uint32_t)k_test_arb_stored));
  TEST_ASSERT(s_mock_commit_called);
  TEST_ASSERT_EQ(k_test_arb_stored, s_mock_committed);

  TEST_END("anti-rollback: verify equal -> accept + commit");
}

/**
 * @brief Verify: an older image is rejected and the counter is NOT advanced.
 *
 * @par MC/DC:
 * Decision: policy result ``policy_err != k_ra8_ok`` inside verify (1 condition).
 * - Vector 1: image=7 (newer) -> false -> proceed to commit (accept test above).
 * - Vector 2: image=3 (older) -> true  -> DENY (this test); commit not reached.
 * N+1 = 2 vectors for N=1 condition: minimal MC/DC.
 *
 * @pre None.
 * @pre None.
 * @post No persistent side effects.
 * @post No global state changes.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_verify_older_rejected(void)
{
  TEST_BEGIN("anti-rollback: verify older -> reject, no commit");

  mock_reset((uint32_t)k_test_arb_stored);
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_rot_antirollback_verify(&s_mock_store, (uint32_t)k_test_arb_older));
  /* A rejected downgrade must never advance the counter. */
  TEST_ASSERT(!s_mock_commit_called);

  TEST_END("anti-rollback: verify older -> reject, no commit");
}

/**
 * @brief Verify: a NULL store / NULL accessor default-denies.
 *
 * @par MC/DC:
 * Three independent NULL guards (``RA8_CHECK_NULL_PTR``), each a single
 * condition:
 * - store=NULL                       -> deny (varies the store guard).
 * - store={read=NULL, commit=ok}     -> deny (varies the read guard).
 * - store={read=ok,   commit=NULL}   -> deny (varies the commit guard).
 * Combined with the valid-store accept control, each guard independently forces
 * the deny outcome.
 *
 * @pre None.
 * @pre None.
 * @post No persistent side effects.
 * @post No global state changes.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_verify_null_store_denied(void)
{
  TEST_BEGIN("anti-rollback: verify null store / accessor -> denied");

  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_rot_antirollback_verify(nullptr, (uint32_t)k_test_arb_newer));

  const ra8_rot_antirollback_store_t no_read = {.read = nullptr, .commit = mock_commit};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_rot_antirollback_verify(&no_read, (uint32_t)k_test_arb_newer));

  const ra8_rot_antirollback_store_t no_commit = {.read = mock_read, .commit = nullptr};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_rot_antirollback_verify(&no_commit, (uint32_t)k_test_arb_newer));

  TEST_END("anti-rollback: verify null store / accessor -> denied");
}

/**
 * @brief Verify: a store read failure default-denies (no policy, no commit).
 *
 * @par MC/DC:
 * Decision: ``read_err != k_ra8_ok`` inside verify (1 condition).
 * - Vector 1: read returns k_ra8_ok -> false -> proceed (accept test).
 * - Vector 2: read returns k_ra8_err_hw_error -> true -> DENY (this test).
 * N+1 = 2 vectors for N=1 condition: minimal MC/DC. The injected read error is
 * propagated verbatim and commit is never reached.
 *
 * @pre None.
 * @pre None.
 * @post No persistent side effects.
 * @post No global state changes.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_verify_read_failure_denied(void)
{
  TEST_BEGIN("anti-rollback: verify read failure -> denied");

  mock_reset((uint32_t)k_test_arb_stored);
  s_mock_read_result = k_ra8_err_hw_error; /* inject a backing-store read fault */
  TEST_ASSERT_EQ(k_ra8_err_hw_error,
                 ra8_rot_antirollback_verify(&s_mock_store, (uint32_t)k_test_arb_newer));
  /* A failed read must short-circuit before the policy and the commit. */
  TEST_ASSERT(!s_mock_commit_called);

  TEST_END("anti-rollback: verify read failure -> denied");
}

/**
 * @brief Default store: hardware ARC_SEC-backed, persistent, and monotonic.
 *
 * @par MC/DC: not applicable -- exercises the ARC_SEC-backed default store's
 *      read/commit round-trip, its monotonic (no-downgrade) commit, its 64-bit
 *      capacity ceiling, and the verify accept/deny it enforces.
 *
 * @pre The ARC_SEC counter starts at 0 (fresh shadow / device).
 * @pre The default store exposes non-null read and commit.
 * @post The durable counter holds the highest committed version (<= 64).
 * @post No unrelated global state changes.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_default_store_nv_backed(void)
{
  TEST_BEGIN("anti-rollback: default store ARC_SEC-backed + monotonic");

  const ra8_rot_antirollback_store_t* store = ra8_rot_antirollback_default_store();
  TEST_ASSERT(store != nullptr);
  TEST_ASSERT(store->read != nullptr);
  TEST_ASSERT(store->commit != nullptr);

  /* A fresh device: nothing else in this suite touches the default store and
   * this case runs last, so the ARC_SEC counter starts at 0. The null guard
   * still fires on a null output pointer. */
  uint32_t stored = k_test_arb_stored;
  TEST_ASSERT_EQ(k_ra8_ok, store->read(&stored));
  TEST_ASSERT_EQ(0U, stored);
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, store->read(nullptr));

  /* Commit advances ARC_SEC monotonically and reads back. */
  TEST_ASSERT_EQ(k_ra8_ok, store->commit((uint32_t)k_test_arb_newer));
  TEST_ASSERT_EQ(k_ra8_ok, store->read(&stored));
  TEST_ASSERT_EQ(k_test_arb_newer, stored);

  /* Re-committing an older version is a monotonic no-op -- the floor holds. */
  TEST_ASSERT_EQ(k_ra8_ok, store->commit((uint32_t)k_test_arb_older));
  TEST_ASSERT_EQ(k_ra8_ok, store->read(&stored));
  TEST_ASSERT_EQ(k_test_arb_newer, stored);

  /* Trial (no-commit) verifies newer without advancing stored floor. */
  const uint32_t trial_newer = (uint32_t)k_test_arb_newer + 1U;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_rot_antirollback_verify_no_commit(store, trial_newer));
  TEST_ASSERT_EQ(k_ra8_ok, store->read(&stored));
  TEST_ASSERT_EQ(k_test_arb_newer, stored);

  /* Because trial_newer was not committed, reverting to k_test_arb_newer still passes,
   * while older versions below the stored floor are still rejected. */
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_rot_antirollback_verify_no_commit(store, (uint32_t)k_test_arb_older));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_rot_antirollback_verify(store, (uint32_t)k_test_arb_newer));

  /* Once the trial is confirmed, a non-trial verify commits trial_newer. */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_rot_antirollback_verify(store, trial_newer));
  TEST_ASSERT_EQ(k_ra8_ok, store->read(&stored));
  TEST_ASSERT_EQ(trial_newer, stored);

  /* Versions above the 64-bit ARC_SEC capacity fail closed without moving floor. */
  TEST_ASSERT_EQ(k_ra8_err_out_of_range, store->commit((uint32_t)k_test_arb_arc_over));
  TEST_ASSERT_EQ(k_ra8_err_out_of_range,
                 ra8_rot_antirollback_verify(store, (uint32_t)k_test_arb_arc_over));
  TEST_ASSERT_EQ(k_ra8_ok, store->read(&stored));
  TEST_ASSERT_EQ(trial_newer, stored);

  /* Advancing up to the 64-bit ceiling succeeds and locks out older versions. */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_rot_antirollback_verify(store, (uint32_t)k_test_arb_arc_max));
  TEST_ASSERT_EQ(k_ra8_ok, store->read(&stored));
  TEST_ASSERT_EQ(k_test_arb_arc_max, stored);
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_rot_antirollback_verify(store, (uint32_t)k_test_arb_arc_max - 1U));

  TEST_END("anti-rollback: default store ARC_SEC-backed + monotonic");
}

/**
 * @brief Verify no-commit mode: enforces floor, never calls commit, tolerates NULL commit.
 *
 * @pre Mock store models the confirmed floor cleanly.
 * @post No persistent side effects.
 * @note Test-only.
 * @since 0.1.0
 */
static void test_verify_no_commit_preserves_floor(void)
{
  TEST_BEGIN("anti-rollback: verify_no_commit preserves floor");

  mock_reset((uint32_t)k_test_arb_stored);
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_rot_antirollback_verify_no_commit(&s_mock_store, (uint32_t)k_test_arb_newer));
  TEST_ASSERT(!s_mock_commit_called);
  TEST_ASSERT_EQ(k_test_arb_stored, s_mock_stored);

  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_rot_antirollback_verify_no_commit(&s_mock_store, (uint32_t)k_test_arb_older));
  TEST_ASSERT(!s_mock_commit_called);

  /* Reads still fault safely; commit=NULL is permitted since it is never called. */
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_rot_antirollback_verify_no_commit(nullptr, (uint32_t)k_test_arb_newer));
  const ra8_rot_antirollback_store_t no_read = {.read = nullptr, .commit = mock_commit};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_rot_antirollback_verify_no_commit(&no_read, (uint32_t)k_test_arb_newer));
  const ra8_rot_antirollback_store_t no_commit = {.read = mock_read, .commit = nullptr};
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_rot_antirollback_verify_no_commit(&no_commit, (uint32_t)k_test_arb_newer));

  TEST_END("anti-rollback: verify_no_commit preserves floor");
}

int main(void)
{
  test_check_policy_mcdc();
  test_verify_newer_accept_commits();
  test_verify_equal_accept_commits();
  test_verify_older_rejected();
  test_verify_null_store_denied();
  test_verify_read_failure_denied();
  test_verify_no_commit_preserves_floor();
  test_default_store_nv_backed();
  return 0;
}
