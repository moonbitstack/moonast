// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Normalize Windows `CRLF` line endings to Unix `LF` for deterministic
/// comparison and content hashing across platforms.
pub fn normalize_lf(text : String) -> String {
  text.replace_all(old="\r\n", new="\n")
}

///|
fn hex_nibble(n : Int32) -> Char {
  if n < 10 {
    ('0'.to_int() + n).unsafe_to_char()
  } else {
    ('a'.to_int() + n - 10).unsafe_to_char()
  }
}

///|
fn fnv1a_update(hash : UInt64, text : String) -> UInt64 {
  let prime : UInt64 = 0x00000100000001B3UL
  let mut h = hash
  for ch in text {
    let code = ch.to_int().to_uint64()
    h = (h ^ (code & 0xFFUL)) * prime
    if code > 0xFFUL {
      h = (h ^ ((code >> 8) & 0xFFUL)) * prime
      h = (h ^ ((code >> 16) & 0xFFUL)) * prime
    }
  }
  h
}

///|
fn u64_hex(n : UInt64) -> String {
  let sb = StringBuilder()
  for shift = 60; shift >= 0; shift = shift - 4 {
    let nib = ((n >> shift) & 0xFUL).to_int()
    sb.write_char(hex_nibble(nib))
  }
  sb.to_string()
}

///|
/// Deterministic 64-bit FNV-1a content digest (16 lowercase hex chars) computed
/// over `LF`-normalized text so `CRLF` checkouts hash identically to `LF`.
pub fn content_digest(text : String) -> String {
  let normalized = normalize_lf(text)
  let offset_basis : UInt64 = 0xCBF29CE484222325UL
  let h = fnv1a_update(offset_basis, normalized)
  let h2 = h ^ normalized.length().to_uint64()
  u64_hex(h2)
}

///|
/// Deterministic composite digest over a generator name and ordered
/// `(filename, source)` inputs.
pub fn inputs_digest(
  generator_name : String,
  inputs : ArrayView[(String, String)],
) -> String {
  let offset_basis : UInt64 = 0xCBF29CE484222325UL
  let mut h = fnv1a_update(offset_basis, generator_name)
  for pair in inputs {
    let (file, source) = pair
    h = fnv1a_update(h, "\u{0000}")
    h = fnv1a_update(h, file)
    h = fnv1a_update(h, "\u{0000}")
    h = fnv1a_update(h, normalize_lf(source))
  }
  u64_hex(h)
}

///|
/// Content-hash incremental build cache that skips disk writes when an output
/// file already exists with identical normalized content, preserving `mtime`
/// and preventing unnecessary downstream rebuild cascades.
struct DigestCache {
  entries : Map[String, (String, String)]
}

///|
/// Create an empty `DigestCache`.
pub fn DigestCache::new() -> DigestCache {
  { entries: Map([]), }
}

///|
/// Number of output paths tracked in this cache.
pub fn DigestCache::len(self : DigestCache) -> Int32 {
  self.entries.length()
}

///|
/// Record the latest `(input_digest, output_digest)` pair for `output`.
pub fn DigestCache::record(
  self : DigestCache,
  output : String,
  input_digest : String,
  output_digest : String,
) -> Unit {
  self.entries[output] = (input_digest, output_digest)
}

///|
/// Whether `output` was already recorded with the exact `input_digest`.
pub fn DigestCache::is_fresh(
  self : DigestCache,
  output : String,
  input_digest : String,
) -> Bool {
  match self.entries.get(output) {
    Some((seen_in, _)) => seen_in == input_digest
    None => false
  }
}

///|
/// Decide whether `output` must be written to disk given optional `existing`
/// file text and freshly `rendered` text. Returns `false` (skipping the write
/// to preserve `mtime`) when `existing` matches `rendered` in both content
/// digest and LF-normalized text.
pub fn DigestCache::should_write(
  self : DigestCache,
  output : String,
  existing : String?,
  rendered : String,
) -> Bool {
  ignore(self)
  ignore(output)
  match existing {
    None => true
    Some(cur) => {
      let cur_lf = normalize_lf(cur)
      let ren_lf = normalize_lf(rendered)
      !(content_digest(cur_lf) == content_digest(ren_lf) && cur_lf == ren_lf)
    }
  }
}

///|
/// Configuration knobs for generator CLI execution, merged across presets,
/// record configs and flat call-site overrides via `@moonknob.Merge`.
#derive(Eq, Debug)
pub(all) struct GenConfig {
  check : Bool
  verify_syntax : Bool
  use_cache : Bool
  multi_file : Bool
  suffix : String
}

///|
pub extend GenConfig with Eq::{equal, not_equal}

///|
pub extend GenConfig with Debug::{to_repr}

///|
/// Default preset constructor for `GenConfig` (`check=false`,
/// `verify_syntax=true`, `use_cache=true`, `multi_file=false`,
/// `suffix=".g.mbt"`).
pub fn gen_config(
  check~ : Bool = false,
  verify_syntax~ : Bool = true,
  use_cache~ : Bool = true,
  multi_file~ : Bool = false,
  suffix~ : String = ".g.mbt",
) -> GenConfig {
  { check, verify_syntax, use_cache, multi_file, suffix, }
}

///|
pub impl @moonknob.Mergeable for GenConfig with fn merge_into(
  self,
  extra,
  merge,
  prefix,
) {
  {
    check: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "check"),
      self.check,
      Some(extra.check),
    ),
    verify_syntax: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "verify_syntax"),
      self.verify_syntax,
      Some(extra.verify_syntax),
    ),
    use_cache: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "use_cache"),
      self.use_cache,
      Some(extra.use_cache),
    ),
    multi_file: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "multi_file"),
      self.multi_file,
      Some(extra.multi_file),
    ),
    suffix: merge.pick(
      @moonknob.Merge::scoped_name(prefix, "suffix"),
      self.suffix,
      Some(extra.suffix),
    ),
  }
}

///|
/// Resolve a `GenConfig` across `Preset < Config < Flat` precedence layers
/// using `@moonknob.Merge`.
pub fn resolve_config(
  base~ : GenConfig = gen_config(),
  config? : GenConfig,
  check? : Bool,
  verify_syntax? : Bool,
  use_cache? : Bool,
  multi_file? : Bool,
  suffix? : String,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[GenConfig] = Ignore,
) -> GenConfig {
  let cur = match config {
    Some(c) => c
    None => base
  }
  let merge = @moonknob.Merge::new(wins)
  let merged : GenConfig = {
    check: merge.pick("check", cur.check, check),
    verify_syntax: merge.pick("verify_syntax", cur.verify_syntax, verify_syntax),
    use_cache: merge.pick("use_cache", cur.use_cache, use_cache),
    multi_file: merge.pick("multi_file", cur.multi_file, multi_file),
    suffix: merge.pick("suffix", cur.suffix, suffix),
  }
  merge.settle(clash, cur, merged, "moonast.cli.GenConfig")
}
