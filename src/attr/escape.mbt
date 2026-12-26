// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The digits at `chars[from:to]` read in `radix`, `None` when any is not a digit
/// there or the range runs off the end.
fn digits(
  chars : Array[Char],
  from : Int32,
  to : Int32,
  radix : Int32,
) -> Int32? {
  if to > chars.length() || from >= to {
    return None
  }
  let mut out = 0
  for i in from..<to {
    let c = chars[i].to_int()
    let digit = if c >= '0'.to_int() && c <= '9'.to_int() {
      c - '0'.to_int()
    } else if c >= 'a'.to_int() && c <= 'f'.to_int() {
      c - 'a'.to_int() + 10
    } else if c >= 'A'.to_int() && c <= 'F'.to_int() {
      c - 'A'.to_int() + 10
    } else {
      return None
    }
    if digit >= radix {
      return None
    }
    out = out * radix + digit
  }
  Some(out)
}

///|
/// A string as its author means it. The attribute parser hands back the source
/// text between the quotes, escapes and all, so `pattern="^\\d+$"` would otherwise
/// reach a generator with two backslashes. An escape that means nothing stays as
/// it was written.
fn decoded(text : String) -> String {
  guard text.contains("\\") else { return text }
  let chars = text.to_array()
  let out = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c != '\\' || i + 1 == chars.length() {
      out.write_char(c)
      i = i + 1
      continue
    }
    let next = chars[i + 1]
    let (code, used) = match next {
      '\\' | '"' | '\'' => (Some(next.to_int()), 2)
      'n' => (Some(10), 2)
      'r' => (Some(13), 2)
      't' => (Some(9), 2)
      'b' => (Some(8), 2)
      'x' => (digits(chars, i + 2, i + 4, 16), 4)
      'o' => (digits(chars, i + 2, i + 5, 8), 5)
      'u' if i + 2 < chars.length() && chars[i + 2] == '{' => {
        let mut end = i + 3
        while end < chars.length() && chars[end] != '}' {
          end = end + 1
        }
        (digits(chars, i + 3, end, 16), end - i + 1)
      }
      'u' => (digits(chars, i + 2, i + 6, 16), 6)
      _ => (None, 1)
    }
    match code {
      Some(n) if n <= 0x10ffff && !(n >= 0xd800 && n <= 0xdfff) => {
        out.write_char(n.unsafe_to_char())
        i = i + used
      }
      _ => {
        out.write_char(c)
        i = i + 1
      }
    }
  }
  out.to_string()
}

///|
fn is_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn digit_value(c : Char, radix : Int32) -> Int32? {
  let code = c.to_int()
  let v = if code >= '0'.to_int() && code <= '9'.to_int() {
    code - '0'.to_int()
  } else if code >= 'a'.to_int() && code <= 'f'.to_int() {
    code - 'a'.to_int() + 10
  } else if code >= 'A'.to_int() && code <= 'F'.to_int() {
    code - 'A'.to_int() + 10
  } else {
    return None
  }
  if v < radix {
    Some(v)
  } else {
    None
  }
}

///|
/// Parse a signed 64-bit integer supporting decimal, negative, `0x` hex, `0b`
/// binary, `0o` octal and `_` separators. Returns `Err(offset)` pointing at the
/// exact offending character index within `raw`.
fn parse_signed_i64(raw : String) -> Result[Int64, Int32] {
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
    return Err(start)
  }
  let mut i = start
  let mut neg = false
  if chars[i] == '-' {
    neg = true
    i = i + 1
  } else if chars[i] == '+' {
    i = i + 1
  }
  if i >= stop {
    return Err(start)
  }
  let mut radix = 10
  if i + 1 < stop && chars[i] == '0' {
    match chars[i + 1] {
      'x' | 'X' => {
        radix = 16
        i = i + 2
      }
      'b' | 'B' => {
        radix = 2
        i = i + 2
      }
      'o' | 'O' => {
        radix = 8
        i = i + 2
      }
      _ => ()
    }
  }
  if i >= stop {
    return Err(i)
  }
  let radix64 = radix.to_uint64()
  let limit : UInt64 = if neg {
    0x8000000000000000UL
  } else {
    0x7FFFFFFFFFFFFFFFUL
  }
  let mut acc : UInt64 = 0UL
  let mut seen_digit = false
  while i < stop {
    let c = chars[i]
    if c == '_' {
      if !seen_digit {
        return Err(i)
      }
      i = i + 1
      continue
    }
    match digit_value(c, radix) {
      Some(d) => {
        let d64 = d.to_uint64()
        if acc > (limit - d64) / radix64 {
          return Err(i)
        }
        acc = acc * radix64 + d64
        seen_digit = true
        i = i + 1
      }
      None => return Err(i)
    }
  }
  if !seen_digit {
    return Err(start)
  }
  if neg {
    if acc == 0x8000000000000000UL {
      Ok(-9223372036854775808L)
    } else {
      Ok(-acc.reinterpret_as_int64())
    }
  } else {
    Ok(acc.reinterpret_as_int64())
  }
}

///|
/// Validate and clean a floating-point literal with optional `_` separators,
/// returning either the cleaned numeric text or the exact bad character offset.
fn clean_double(raw : String) -> Result[String, Int32] {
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
    return Err(start)
  }
  let buf = StringBuilder()
  let mut i = start
  if chars[i] == '+' || chars[i] == '-' {
    buf.write_char(chars[i])
    i = i + 1
  }
  let mut int_digits = 0
  while i < stop {
    let c = chars[i]
    if c is ('0'..<='9') {
      buf.write_char(c)
      int_digits = int_digits + 1
      i = i + 1
    } else if c == '_' && int_digits > 0 {
      i = i + 1
    } else {
      break
    }
  }
  let mut frac_digits = 0
  if i < stop && chars[i] == '.' {
    buf.write_char('.')
    i = i + 1
    while i < stop {
      let c = chars[i]
      if c is ('0'..<='9') {
        buf.write_char(c)
        frac_digits = frac_digits + 1
        i = i + 1
      } else if c == '_' && frac_digits > 0 {
        i = i + 1
      } else {
        break
      }
    }
  }
  if int_digits == 0 && frac_digits == 0 {
    return Err(i)
  }
  if i < stop && (chars[i] == 'e' || chars[i] == 'E') {
    buf.write_char(chars[i])
    i = i + 1
    if i < stop && (chars[i] == '+' || chars[i] == '-') {
      buf.write_char(chars[i])
      i = i + 1
    }
    let mut exp_digits = 0
    while i < stop {
      let c = chars[i]
      if c is ('0'..<='9') {
        buf.write_char(c)
        exp_digits = exp_digits + 1
        i = i + 1
      } else if c == '_' && exp_digits > 0 {
        i = i + 1
      } else {
        break
      }
    }
    if exp_digits == 0 {
      return Err(i)
    }
  }
  if i < stop {
    return Err(i)
  }
  Ok(buf.to_string())
}
