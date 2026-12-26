// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn Args::value_origin(self : Args, key : String) -> (Int32, Int32) {
  self.offsets.get(key).unwrap_or((self.line, self.column))
}

///|
/// Parse a string argument as a signed 32-bit integer, supporting decimal,
/// negative numbers, `0x` hexadecimal, `0b` binary, `0o` octal and `_` digit
/// separators. On malformed input, raises `Refused::Mistyped` with the exact
/// column offset pointing at the offending character.
pub fn Args::int(self : Args, key : StringView) -> Int32? raise Refused {
  let k = key.to_owned()
  guard self.str(key) is Some(raw) else { return None }
  let (line, base_col) = self.value_origin(k)
  match parse_signed_i64(raw) {
    Ok(v) if v >= -2147483648L && v <= 2147483647L => Some(v.to_int())
    Ok(_) =>
      raise Mistyped(
        key=k,
        expected="a 32-bit integer literal",
        line~,
        column=base_col,
        file=self.file,
      )
    Err(offset) =>
      raise Mistyped(
        key=k,
        expected="an integer literal",
        line~,
        column=base_col + offset,
        file=self.file,
      )
  }
}

///|
/// Parse a string argument as a signed 64-bit integer, supporting decimal,
/// negative numbers, `0x` hexadecimal, `0b` binary, `0o` octal and `_` digit
/// separators. On malformed input, raises `Refused::Mistyped` with the exact
/// column offset pointing at the offending character.
pub fn Args::int64(self : Args, key : StringView) -> Int64? raise Refused {
  let k = key.to_owned()
  guard self.str(key) is Some(raw) else { return None }
  let (line, base_col) = self.value_origin(k)
  match parse_signed_i64(raw) {
    Ok(v) => Some(v)
    Err(offset) =>
      raise Mistyped(
        key=k,
        expected="a 64-bit integer literal",
        line~,
        column=base_col + offset,
        file=self.file,
      )
  }
}

///|
/// Parse a string argument as a 64-bit IEEE floating-point number, supporting
/// optional sign, decimal fraction, exponent and `_` separators. Reports exact
/// offending character column on invalid syntax.
pub fn Args::double(self : Args, key : StringView) -> Double? raise Refused {
  let k = key.to_owned()
  guard self.str(key) is Some(raw) else { return None }
  let (line, base_col) = self.value_origin(k)
  match clean_double(raw) {
    Err(offset) =>
      raise Mistyped(
        key=k,
        expected="a floating-point literal",
        line~,
        column=base_col + offset,
        file=self.file,
      )
    Ok(cleaned) =>
      Some(@string.parse_double(cleaned)) catch {
        _ =>
          raise Mistyped(
            key=k,
            expected="a floating-point literal",
            line~,
            column=base_col,
            file=self.file,
          )
      }
  }
}

///|
/// Parse an argument as a list of trimmed items. When multiple values were bound
/// via `Spec::many`, returns them directly; when a single string was bound,
/// splits comma-separated elements (optionally enclosed in `[...]`) while
/// respecting nested brackets and parentheses. Reports exact column offsets on
/// unmatched delimiters or empty entries.
pub fn Args::list(
  self : Args,
  key : StringView,
) -> Array[String]? raise Refused {
  let k = key.to_owned()
  let vals = self.get(key)
  guard !vals.is_empty() else { return None }
  if vals.length() > 1 {
    return Some(self.strs(key))
  }
  guard self.str(key) is Some(raw) else {
    let (line, base_col) = self.value_origin(k)
    raise Mistyped(
      key=k,
      expected="a list of items",
      line~,
      column=base_col,
      file=self.file,
    )
  }
  let (line, base_col) = self.value_origin(k)
  let chars = raw.to_array()
  let len = chars.length()
  let mut start = 0
  while start < len && is_ws(chars[start]) {
    start = start + 1
  }
  let mut stop = len
  while stop > start && is_ws(chars[stop - 1]) {
    stop = stop - 1
  }
  if start >= stop {
    return Some([])
  }
  if chars[start] == '[' {
    if stop - 1 <= start || chars[stop - 1] != ']' {
      raise Mistyped(
        key=k,
        expected="a closed bracketed list",
        line~,
        column=base_col + start,
        file=self.file,
      )
    }
    start = start + 1
    stop = stop - 1
    while start < stop && is_ws(chars[start]) {
      start = start + 1
    }
    while stop > start && is_ws(chars[stop - 1]) {
      stop = stop - 1
    }
    if start >= stop {
      return Some([])
    }
  }
  let out : Array[String] = []
  let mut depth = 0
  let mut open_pos = start
  let mut seg_start = start
  let mut i = start
  while i < stop {
    let c = chars[i]
    if c == '[' || c == '(' {
      if depth == 0 {
        open_pos = i
      }
      depth = depth + 1
    } else if c == ']' || c == ')' {
      if depth == 0 {
        raise Mistyped(
          key=k,
          expected="balanced delimiters in list",
          line~,
          column=base_col + i,
          file=self.file,
        )
      }
      depth = depth - 1
    } else if c == ',' && depth == 0 {
      let item = String::from_array(chars[seg_start:i]).trim().to_owned()
      if item == "" {
        raise Mistyped(
          key=k,
          expected="a non-empty list element",
          line~,
          column=base_col + i,
          file=self.file,
        )
      }
      out.push(item)
      seg_start = i + 1
    }
    i = i + 1
  }
  if depth != 0 {
    raise Mistyped(
      key=k,
      expected="balanced delimiters in list",
      line~,
      column=base_col + open_pos,
      file=self.file,
    )
  }
  let last = String::from_array(chars[seg_start:stop]).trim().to_owned()
  if last == "" {
    raise Mistyped(
      key=k,
      expected="a non-empty list element",
      line~,
      column=base_col + seg_start,
      file=self.file,
    )
  }
  out.push(last)
  Some(out)
}

///|
/// Parse a string argument into an official `@syntax.Type` AST node via
/// `moonbitlang/parser`, reporting any syntax error at the exact column offset
/// inside the attribute string literal.
pub fn Args::type_expr(
  self : Args,
  key : StringView,
) -> @syntax.Type? raise Refused {
  let k = key.to_owned()
  guard self.str(key) is Some(raw) else { return None }
  let (line, base_col) = self.value_origin(k)
  if raw.trim().is_empty() {
    raise Mistyped(
      key=k,
      expected="a valid MoonBit type expression",
      line~,
      column=base_col,
      file=self.file,
    )
  }
  let prefix = "fn moonast__type(x : "
  let wrapped = prefix + raw + ") -> Unit {\n  ()\n}"
  let (impls, reports) = @parser.parse_string(wrapped)
  if reports.get(0) is Some(r) {
    let raw_offset = r.loc.start.column() - (prefix.length() + 1)
    let offset = if raw_offset < 0 { 0 } else { raw_offset }
    raise Mistyped(
      key=k,
      expected="a valid MoonBit type expression",
      line~,
      column=base_col + offset,
      file=self.file,
    )
  }
  match impls {
    More(
      TopFuncDef(
        fun_decl={ decl_params: Some(More(Positional(ty=Some(t), ..), ..)), .. },
        ..
      ),
      tail=Empty,
    ) => Some(t)
    _ =>
      raise Mistyped(
        key=k,
        expected="a valid MoonBit type expression",
        line~,
        column=base_col,
        file=self.file,
      )
  }
}
