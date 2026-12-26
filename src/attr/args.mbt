///|
/// One argument, as its kind reads it.
#derive(Eq, Debug)
pub(all) enum Value {
  Str(String)
  Bool(Bool)
  Ident(String)
  Type(String)
}

///|
pub extend Value with Eq::{equal, not_equal}

///|
pub extend Value with Debug::{to_repr}

///|
/// An annotation's arguments after `Spec::bind`: every required one is here and
/// every one has the kind its spec gives.
pub struct Args {
  name : String
  priv values : Map[String, Array[Value]]
  priv offsets : Map[String, (Int32, Int32)]
  line : Int32
  column : Int32
  /// The file the annotation stands in, as `bind` was told it; empty when it was
  /// not told one.
  file : String
}

///|
/// The values given for `key`, in order; empty when it was not given.
pub fn Args::get(self : Args, key : StringView) -> Array[Value] {
  self.values.get(key.to_owned()).unwrap_or([])
}

///|
/// Whether `key` was given.
///
/// ```mbt check
/// test {
///   let source = "#app.get(\"/users\", tag=\"users\")\nfn list_users() -> Unit {}"
///   let impls = @parser.parse_string(source).0
///   guard impls is @list.More(impl_, tail=@list.Empty) else {
///     abort("one declaration")
///   }
///   guard impl_ is @syntax.TopFuncDef(fun_decl={ attrs, .. }, ..) else {
///     abort("a function")
///   }
///   guard @attr.find(attrs, "app.get") is Some(a) else { abort("annotated") }
///   let args = @attr.Spec::new("app.get")
///     .positional("path", Str)
///     .many("tag", Str)
///     .bind(a)
///   inspect(args.has("tag"), content="true")
///   inspect(args.has("page"), content="false")
/// }
/// ```
pub fn Args::has(self : Args, key : StringView) -> Bool {
  self.values.contains(key.to_owned())
}

///|
/// The string given for `key`.
///
/// ```mbt check
/// test {
///   let source = "#app.get(\"/users\", tag=\"users\")\nfn list_users() -> Unit {}"
///   let impls = @parser.parse_string(source).0
///   guard impls is @list.More(impl_, tail=@list.Empty) else {
///     abort("one declaration")
///   }
///   guard impl_ is @syntax.TopFuncDef(fun_decl={ attrs, .. }, ..) else {
///     abort("a function")
///   }
///   guard @attr.find(attrs, "app.get") is Some(a) else { abort("annotated") }
///   let args = @attr.Spec::new("app.get")
///     .positional("path", Str)
///     .many("tag", Str)
///     .bind(a)
///   inspect(args.str("path").unwrap_or(""), content="/users")
/// }
/// ```
pub fn Args::str(self : Args, key : StringView) -> String? {
  match self.get(key) {
    [Str(s), ..] | [Type(s), ..] | [Ident(s), ..] => Some(s)
    _ => None
  }
}

///|
/// Every string given for a repeated `key`.
///
/// ```mbt check
/// test {
///   let source = "#app.get(\"/users\", tag=\"users\")\nfn list_users() -> Unit {}"
///   let impls = @parser.parse_string(source).0
///   guard impls is @list.More(impl_, tail=@list.Empty) else {
///     abort("one declaration")
///   }
///   guard impl_ is @syntax.TopFuncDef(fun_decl={ attrs, .. }, ..) else {
///     abort("a function")
///   }
///   guard @attr.find(attrs, "app.get") is Some(a) else { abort("annotated") }
///   let args = @attr.Spec::new("app.get")
///     .positional("path", Str)
///     .many("tag", Str)
///     .bind(a)
///   inspect(args.strs("tag").join(", "), content="users")
/// }
/// ```
pub fn Args::strs(self : Args, key : StringView) -> Array[String] {
  self
  .get(key)
  .filter_map(v => {
    match v {
      Str(s) | Type(s) | Ident(s) => Some(s)
      Bool(_) => None
    }
  })
}

///|
/// The boolean given for `key`.
pub fn Args::bool(self : Args, key : StringView) -> Bool? {
  match self.get(key) {
    [Bool(b), ..] => Some(b)
    _ => None
  }
}

///|
/// Scan raw attribute text starting at `(start_line, start_col)` and record the
/// `(line, column)` of the first character inside the opening quote of each
/// string argument, keyed by parameter name.
fn scan_string_offsets(
  raw : String,
  start_line : Int32,
  start_col : Int32,
  positionals : Array[(String, Bool)],
) -> Map[String, (Int32, Int32)] {
  let offsets : Map[String, (Int32, Int32)] = Map([])
  let chars = raw.to_array()
  let len = chars.length()
  let mut i = 0
  let mut line = start_line
  let mut col = start_col
  fn advance(ch : Char) -> Unit {
    if ch == '\n' {
      line = line + 1
      col = 1
    } else {
      col = col + 1
    }
    i = i + 1
  }

  fn skip_ws() -> Unit {
    while i < len && is_ws(chars[i]) {
      advance(chars[i])
    }
  }

  fn skip_string() -> Unit {
    if i < len && chars[i] == '"' {
      advance(chars[i])
      while i < len {
        let c = chars[i]
        advance(c)
        if c == '\\' && i < len {
          advance(chars[i])
        } else if c == '"' {
          break
        }
      }
    }
  }

  fn skip_to_delim() -> Unit {
    let mut depth = 0
    while i < len {
      let c = chars[i]
      if c == '"' {
        skip_string()
      } else if c == '(' || c == '[' || c == '{' {
        depth = depth + 1
        advance(c)
      } else if c == ')' || c == ']' || c == '}' {
        if depth == 0 {
          break
        }
        depth = depth - 1
        advance(c)
      } else if c == ',' && depth == 0 {
        break
      } else {
        advance(c)
      }
    }
  }

  while i < len && chars[i] != '(' {
    advance(chars[i])
  }
  guard i < len else { return offsets }
  advance(chars[i])
  let mut pos_idx = 0
  fn next_positional_key() -> String? {
    if pos_idx < positionals.length() {
      let (k, many) = positionals[pos_idx]
      if !many {
        pos_idx = pos_idx + 1
      }
      Some(k)
    } else {
      match positionals.search_by(p => p.1) {
        Some(idx) => Some(positionals[idx].0)
        None => None
      }
    }
  }

  while i < len {
    skip_ws()
    if i >= len || chars[i] == ')' {
      break
    }
    if chars[i] == ',' {
      advance(chars[i])
      continue
    }
    if chars[i] == '"' {
      let content_pos = (line, col + 1)
      if next_positional_key() is Some(key) && !offsets.contains(key) {
        offsets[key] = content_pos
      }
      skip_string()
      continue
    }
    if chars[i] is ('a'..<='z' | 'A'..<='Z' | '_') {
      let ident_buf = StringBuilder()
      while i < len && chars[i] is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_') {
        ident_buf.write_char(chars[i])
        advance(chars[i])
      }
      let key = ident_buf.to_string()
      skip_ws()
      if i < len && chars[i] == '=' {
        advance(chars[i])
        skip_ws()
        if i < len && chars[i] == '"' {
          if !offsets.contains(key) {
            offsets[key] = (line, col + 1)
          }
          skip_string()
        } else {
          skip_to_delim()
        }
      } else {
        ignore(next_positional_key())
        skip_to_delim()
      }
      continue
    }
    ignore(next_positional_key())
    skip_to_delim()
  }
  offsets
}
