// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "ir law invariants" {
  assert_true(@laws.law_ssa_block_index_valid(0, 4))
  assert_true(@laws.law_ssa_block_index_valid(3, 4))
  assert_true(@laws.law_live_interval_disjoint(0, 5, 5, 10))
  assert_true(@laws.law_leb128_min_size(1))
  assert_true(@laws.law_entry_self_dominates(0))
  assert_true(@laws.law_wasm_header_len(8))
  assert_true(@laws.law_regalloc_bounds(2, 8))
  assert_true(@laws.law_elf64_header_size(64))
  assert_true(@laws.law_fuel_monotone_decrement(1))
}
