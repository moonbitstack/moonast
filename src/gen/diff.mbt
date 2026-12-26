// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pre-write syntax verification for generated source text: parses `source`
/// through `moonbitlang/parser` and raises `Refused::Syntax` on the first
/// malformed construct before anything is written to disk.
pub fn verify_generated_source(
  source : String,
  file~ : String = "<generated>",
) -> Unit raise Refused {
  let (_, reports) = @parser.parse_string(source, name=file)
  if reports.get(0) is Some(r) {
    raise Syntax(
      file~,
      line=r.loc.start.lnum,
      column=r.loc.start.column(),
      msg=r.msg,
    )
  }
}

///|
/// Pre-write syntax verification for a rendered `@quote.Code`: prints the code
/// and verifies it parses cleanly as top-level MoonBit declarations via
/// `moonbitlang/parser`, catching generator bugs before disk write.
pub fn verify_generated_syntax(code : @quote.Code) -> Unit raise Refused {
  verify_generated_source(code.to_string(), file="<generated>")
}

///|
/// One source-origin anchor mapping a 1-based inclusive line range
/// `[gen_start, gen_end]` in a generated `.g.mbt` file back to the hand-written
/// source location `(source_file, source_line, source_column)` and `#ns.attr`.
#derive(Eq, Debug)
pub(all) struct OriginEntry {
  gen_start : Int32
  gen_end : Int32
  source_file : String
  source_line : Int32
  source_column : Int32
  attr : String
}

///|
pub extend OriginEntry with Eq::{equal, not_equal}

///|
pub extend OriginEntry with Debug::{to_repr}

///|
/// Reverse mapping from generated `.g.mbt` line numbers back to the source
/// `#ns.attr` declaration locations that produced them.
#derive(Eq, Debug)
struct OriginMap {
  entries : Array[OriginEntry]
}

///|
pub extend OriginMap with Eq::{equal, not_equal}

///|
pub extend OriginMap with Debug::{to_repr}

///|
/// Create an empty `OriginMap`.
pub fn OriginMap::new() -> OriginMap {
  { entries: [], }
}

///|
/// Record a generated line range `[gen_start, gen_end]` produced from
/// `(source_file, source_line, source_column)` and optional `attr`.
pub fn OriginMap::record(
  self : OriginMap,
  gen_start~ : Int32,
  gen_end~ : Int32,
  source_file~ : String,
  source_line~ : Int32,
  source_column~ : Int32,
  attr~ : String = "",
) -> Unit {
  self.entries.push({
    gen_start,
    gen_end,
    source_file,
    source_line,
    source_column,
    attr,
  })
}

///|
/// Record a generated line range `[gen_start, gen_end]` directly from a `Decl`.
pub fn OriginMap::record_decl(
  self : OriginMap,
  gen_start~ : Int32,
  gen_end~ : Int32,
  decl : Decl,
  attr~ : String = "",
) -> Unit {
  let sp = decl.span()
  self.record(
    gen_start~,
    gen_end~,
    source_file=decl.file(),
    source_line=sp.line,
    source_column=sp.column,
    attr~,
  )
}

///|
/// Look up the source origin entry covering 1-based generated line `gen_line`.
pub fn OriginMap::lookup(self : OriginMap, gen_line : Int32) -> OriginEntry? {
  for entry in self.entries {
    if gen_line >= entry.gen_start && gen_line <= entry.gen_end {
      return Some(entry)
    }
  }
  None
}

///|
/// All recorded origin entries in insertion order.
pub fn OriginMap::entries(self : OriginMap) -> ArrayView[OriginEntry] {
  self.entries[:]
}

///|
/// Number of recorded origin ranges.
pub fn OriginMap::length(self : OriginMap) -> Int32 {
  self.entries.length()
}

///|
/// Format the mapped source location for `gen_line` as `file:line:column` (plus
/// ` (#attr)` when an attribute name was recorded).
pub fn OriginMap::format_loc(self : OriginMap, gen_line : Int32) -> String? {
  match self.lookup(gen_line) {
    None => None
    Some(e) => {
      let loc = "\{e.source_file}:\{e.source_line}:\{e.source_column}"
      Some(if e.attr == "" { loc } else { "\{loc} (#\{e.attr})" })
    }
  }
}

///|
/// Build a human-readable line diff summary between `actual` (on disk) and
/// `expected` (freshly rendered) for `--check` diagnostics. Returns `""` when
/// both texts match after CRLF-to-LF normalization.
pub fn diff_stale(
  expected : String,
  actual : String,
  output~ : String = "",
) -> String {
  let exp = expected.replace_all(old="\r\n", new="\n")
  let act = actual.replace_all(old="\r\n", new="\n")
  if exp == act {
    return ""
  }
  let exp_lines = exp.split("\n").map(l => l.to_owned()).to_array()
  let act_lines = act.split("\n").map(l => l.to_owned()).to_array()
  let max_len = if exp_lines.length() > act_lines.length() {
    exp_lines.length()
  } else {
    act_lines.length()
  }
  let label = if output == "" { "<output>" } else { output }
  let out : Array[String] = ["--- actual (\{label})", "+++ expected (\{label})"]
  let mut shown = 0
  let mut omitted = 0
  let limit = 20
  for i in 0..<max_len {
    let a = act_lines.get(i)
    let e = exp_lines.get(i)
    if a == e {
      continue
    }
    if shown >= limit {
      omitted = omitted + 1
      continue
    }
    let line_no = i + 1
    match (a, e) {
      (Some(al), Some(el)) => {
        out.push("@@ line \{line_no} @@")
        out.push("- \{al}")
        out.push("+ \{el}")
      }
      (Some(al), None) => {
        out.push("@@ line \{line_no} @@")
        out.push("- \{al}")
      }
      (None, Some(el)) => {
        out.push("@@ line \{line_no} @@")
        out.push("+ \{el}")
      }
      (None, None) => ()
    }
    shown = shown + 1
  }
  if omitted > 0 {
    out.push("... (+\{omitted} more differing lines)")
  }
  out.join("\n")
}
