// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "span merge laws" {
  assert_true(@laws.law_span_merge_contains(10, 20, 5, 15))
  assert_true(@laws.law_span_merge_contains(0, 0, 100, 200))
  assert_true(@laws.law_span_merge_idempotent(4, 9))
}
