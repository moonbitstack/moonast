// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#proof_pure
fn crlf_norm_lf(lf_count : Int32, crlf_count : Int32) -> Int32 {
  lf_count + crlf_count
}

///|
#proof_pure
fn crlf_norm_crlf(_lf_count : Int32, _crlf_count : Int32) -> Int32 {
  0
}

///|
#proof_pure
fn attr_key_bucket(is_required : Bool, is_optional : Bool) -> Int32 {
  if is_required {
    0
  } else if is_optional {
    1
  } else {
    2
  }
}

///|
#proof_pure
fn bool_eq(a : Bool, b : Bool) -> Bool {
  if a {
    b
  } else {
    !b
  }
}

///|
#proof_pure
fn cache_needs_write(has_file : Bool, same_digest : Bool) -> Bool {
  !(has_file && same_digest)
}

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

///|
/// Variadic splice `$xs*` replacing one hole in a list of `list_len >= 1` items
/// with `splice_len >= 0` elements conserves exact count `list_len - 1 + splice_len`.
pub fn law_variadic_splice_len(
  list_len : Int32,
  splice_len : Int32,
) -> Bool where {
  proof_require: list_len >= 1 &&
  splice_len >= 0 &&
  list_len <= 1000000 &&
  splice_len <= 1000000,
  proof_ensure: res => res == true,
} {
  let expanded = list_len - 1 + splice_len
  expanded == list_len + splice_len - 1 &&
  expanded >= list_len - 1 &&
  expanded >= splice_len
}

///|
/// Normalizing CRLF line endings to LF is idempotent and preserves total line breaks.
pub fn law_crlf_norm_idempotent(
  lf_count : Int32,
  crlf_count : Int32,
) -> Bool where {
  proof_require: lf_count >= 0 &&
  crlf_count >= 0 &&
  lf_count <= 1000000 &&
  crlf_count <= 1000000,
  proof_ensure: res => res == true,
} {
  let lf1 = crlf_norm_lf(lf_count, crlf_count)
  let cr1 = crlf_norm_crlf(lf_count, crlf_count)
  let lf2 = crlf_norm_lf(lf1, cr1)
  let cr2 = crlf_norm_crlf(lf1, cr1)
  lf1 == lf2 && cr1 == cr2 && cr2 == 0 && lf2 == lf_count + crlf_count
}

///|
/// Every attribute key partitions exhaustively and mutually exclusively into
/// required (0), optional (1), or unknown (2).
pub fn law_attr_key_partition(
  is_required : Bool,
  is_optional : Bool,
) -> Bool where {
  proof_require: !(is_required && is_optional),
  proof_ensure: res => res == true,
} {
  let bucket = attr_key_bucket(is_required, is_optional)
  let in_range = bucket >= 0 && bucket <= 2
  let req_ok = bool_eq(bucket == 0, is_required)
  let opt_ok = bool_eq(bucket == 1, is_optional)
  let unk_ok = bool_eq(bucket == 2, !is_required && !is_optional)
  in_range && req_ok && opt_ok && unk_ok
}

///|
/// Digest cache hit (`has_file && same_digest`) skips disk writes monotonically
/// while any miss triggers a write.
pub fn law_digest_cache_hit(
  has_file : Bool,
  same_digest : Bool,
) -> Bool where {
  proof_ensure: res => res == true,
} {
  let hit_skips = !cache_needs_write(true, true)
  let miss_writes = cache_needs_write(false, same_digest) &&
    cache_needs_write(has_file, false)
  let decision = cache_needs_write(has_file, same_digest)
  let exact = bool_eq(decision, !(has_file && same_digest))
  hit_skips && miss_writes && exact
}
