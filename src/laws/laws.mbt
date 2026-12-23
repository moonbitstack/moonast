// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Merged source span encloses both input spans and stays well-formed.
pub fn law_span_merge_contains(
  s1 : Int32,
  e1 : Int32,
  s2 : Int32,
  e2 : Int32,
) -> Bool where {
  proof_require: s1 <= e1 && s2 <= e2,
  proof_ensure: res => res == true,
} {
  let lo = if s1 <= s2 { s1 } else { s2 }
  let hi = if e1 >= e2 { e1 } else { e2 }
  lo <= s1 && s1 <= hi && lo <= s2 && s2 <= hi && lo <= hi
}

///|
/// Merging a valid span with itself preserves both endpoints.
pub fn law_span_merge_idempotent(
  start : Int32,
  stop : Int32,
) -> Bool where {
  proof_require: start <= stop,
  proof_ensure: res => res == true,
} {
  let lo = if start <= start { start } else { start }
  let hi = if stop >= stop { stop } else { stop }
  lo == start && hi == stop
}
