// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "all six formal laws hold on concrete samples" {
  assert_true(@laws.law_span_merge_contains(10, 20, 5, 15))
  assert_true(@laws.law_span_merge_contains(0, 0, 100, 200))
  assert_true(@laws.law_span_merge_idempotent(4, 9))
  assert_true(@laws.law_variadic_splice_len(3, 0))
  assert_true(@laws.law_variadic_splice_len(1, 5))
  assert_true(@laws.law_crlf_norm_idempotent(10, 4))
  assert_true(@laws.law_attr_key_partition(true, false))
  assert_true(@laws.law_attr_key_partition(false, true))
  assert_true(@laws.law_attr_key_partition(false, false))
  assert_true(@laws.law_digest_cache_hit(true, true))
  assert_true(@laws.law_digest_cache_hit(true, false))
  assert_true(@laws.law_digest_cache_hit(false, true))
}
