///|
/// Expressions and types do not parse on their own, so they are parsed inside a
/// function: an expression as its body, a type as its parameter's.
let wrapper = "moonast__wrap"

///|
/// What a template of match cases is parsed against. Nothing in a rendered code
/// ever names it.
let subject = "moonast__subject"

///|
fn parse(source : String) -> @list.List[@syntax.Impl] raise Refused {
  let (impls, reports) = @parser.parse_string(source)
  if reports.length() > 0 {
    let r = reports[0]
    raise Template(
      msg=r.msg,
      line=r.loc.start.lnum,
      column=r.loc.start.column(),
    )
  }
  impls
}

///|
fn parse_expr(source : String) -> @syntax.Impl raise Refused {
  let impls = parse("fn \{wrapper}() -> Unit {\n" + source + "\n}")
  guard impls is More(impl_, tail=Empty) && impl_ is TopFuncDef(..) else {
    raise Template(msg="expected one expression", line=1, column=1)
  }
  impl_
}

///|
fn parse_type(source : String) -> @syntax.Impl raise Refused {
  let impls = parse("fn \{wrapper}(x : " + source + ") -> Unit {\n  ()\n}")
  guard impls is More(impl_, tail=Empty) && impl_ is TopFuncDef(..) else {
    raise Template(msg="expected one type", line=1, column=1)
  }
  impl_
}

///|
/// Match cases and record fields are parsed the same way, inside the construct
/// that has room for them.
fn parse_cases(source : String) -> @syntax.Impl raise Refused {
  let impls = parse(
    "fn \{wrapper}() -> Unit {\n  match \{subject} {\n" + source + "\n  }\n}",
  )
  guard impls is More(impl_, tail=Empty) &&
    impl_ is TopFuncDef(decl_body=DeclBody(expr=Match(..)), ..) else {
    raise Template(msg="expected match cases", line=1, column=1)
  }
  impl_
}

///|
fn parse_fields(source : String) -> @syntax.Impl raise Refused {
  let impls = parse("fn \{wrapper}() -> Unit {\n  {\n" + source + "\n  }\n}")
  guard impls is More(impl_, tail=Empty) &&
    impl_ is TopFuncDef(decl_body=DeclBody(expr=Record(..)), ..) else {
    raise Template(msg="expected record fields", line=1, column=1)
  }
  impl_
}

///|
fn parse_pat(source : String) -> @syntax.Impl raise Refused {
  let impls = parse(
    "fn \{wrapper}() -> Unit {\n  match \{subject} {\n    " +
    source +
    " => ()\n  }\n}",
  )
  guard impls is More(impl_, tail=Empty) &&
    impl_
    is TopFuncDef(
      decl_body=DeclBody(
        expr=Match(cases=More({ guard_: None, .. }, tail=Empty), ..),
      ),
      ..
    ) else {
    raise Template(msg="expected one pattern", line=1, column=1)
  }
  impl_
}

///|
fn pat_of(impl_ : @syntax.Impl) -> @syntax.Pattern {
  guard impl_
    is TopFuncDef(
      decl_body=DeclBody(expr=Match(cases=More(one, tail=Empty), ..)),
      ..
    ) else {
    abort("a pattern code is always a single-arm wrapped match")
  }
  one.pattern
}

///|
/// The cases of a rendered cases template.
fn cases_of(impl_ : @syntax.Impl) -> @list.List[@syntax.Case] {
  guard impl_ is TopFuncDef(decl_body=DeclBody(expr=Match(cases~, ..)), ..) else {
    abort("a cases code is always a wrapped match")
  }
  cases
}

///|
/// The fields of a rendered fields template.
fn fields_of(impl_ : @syntax.Impl) -> @list.List[@syntax.FieldDef] {
  guard impl_ is TopFuncDef(decl_body=DeclBody(expr=Record(fields~, ..)), ..) else {
    abort("a fields code is always a wrapped record")
  }
  fields
}

///|
fn expr_of(impl_ : @syntax.Impl) -> @syntax.Expr {
  guard impl_ is TopFuncDef(decl_body=DeclBody(expr~), ..) else {
    abort("an expression code is always a wrapped function body")
  }
  expr
}

///|
fn type_of(impl_ : @syntax.Impl) -> @syntax.Type {
  guard impl_
    is TopFuncDef(
      fun_decl={ decl_params: Some(More(Positional(ty=Some(t), ..), ..)), .. },
      ..
    ) else {
    abort("a type code is always a wrapped parameter type")
  }
  t
}

///|
/// The printed body of a wrapper function, without the wrapper.
fn unwrap_body(printed : String) -> String {
  let lines = printed.split("\n").map(l => l.to_owned()).to_array()
  let open = lines.search_by(l => l.has_prefix("fn " + wrapper)).unwrap_or(0)
  let mut close = lines.length()
  for i = lines.length() - 1; i > open; i = i - 1 {
    if lines[i] == "}" {
      close = i
      break
    }
  }
  lines[open + 1:close]
  .map(l => if l.has_prefix("  ") { l[2:].to_owned() } else { l })
  .join("\n")
}

///|
/// The printed parameter type of a wrapper function.
fn unwrap_type(printed : String) -> String {
  let start = printed.find("(x : ").unwrap_or(0) + 5
  let end = printed.rev_find(") -> Unit").unwrap_or(printed.length())
  printed[start:end].to_owned()
}

///|
/// The printed pattern of a single-arm wrapped match, without ` => ()`.
fn unwrap_pat(case_text : String) -> String {
  let trimmed = case_text.trim().to_owned()
  match trimmed.rev_find(" => ()") {
    Some(idx) => trimmed[:idx].trim().to_owned()
    None => trimmed
  }
}

///|
/// The cases of a printed `match`, one per line, without the `match` that gives
/// them their layout.
fn uncase(text : String) -> String {
  let lines = text.split("\n").map(l => l.to_owned()).to_array()
  guard lines.length() > 2 else { return "" }
  dedent(lines[1:lines.length() - 1])
}

///|
/// The fields of a printed record, without its braces: on one line when the
/// printer kept them there, one per line when it did not.
fn unfield(text : String) -> String {
  if text.has_prefix("{ ") && text.has_suffix(" }") && text.length() > 3 {
    return without_last_comma(text[2:text.length() - 2].to_owned())
  }
  let lines = text.split("\n").map(l => l.to_owned()).to_array()
  guard lines.length() > 2 else { return "" }
  without_last_comma(dedent(lines[1:lines.length() - 1]))
}

///|
/// The printer writes a comma after every field, `{ x: 1, }`; the list a reader
/// gets back reads better without the one at the end.
fn without_last_comma(text : String) -> String {
  if text.has_suffix(",") {
    text[:text.length() - 1].to_owned()
  } else {
    text
  }
}

///|
/// Lines that stood one level inside braces, as they read one level out.
fn dedent(lines : ArrayView[String]) -> String {
  let out = []
  for line in lines {
    out.push(if line.has_prefix("  ") { line[2:].to_owned() } else { line })
  }
  out.join("\n")
}

///|
/// The printer writes a `declare fn` as a `fn` with no body, which does not
/// compile, and older formatters could drop `mut` or the type annotation on
/// `let mut x : T = v`; this heals both in the printer layer.
fn print_items(impls : @list.List[@syntax.Impl]) -> String {
  let raw = if !impls.iter().any(declared) {
    @fmt.format(@fmt.impls_to_string(impls))
  } else {
    let out = StringBuilder()
    for one in impls {
      let text = @fmt.format(@fmt.impls_to_string(@list.singleton(one)))
      out.write_string(if declared(one) { with_declare(text) } else { text })
    }
    out.to_string()
  }
  heal_let_mut(raw, collect_let_muts(impls))
}

///|
fn declared(one : @syntax.Impl) -> Bool {
  one is TopFuncDef(decl_body=DeclNone, ..)
}

///|
/// `text` with `declare` before the line its function starts on, below any `///` above it.
fn with_declare(text : String) -> String {
  let lines = text.split("\n").map(l => l.to_owned()).to_array()
  for i, line in lines {
    if !line.has_prefix("//") && !line.has_prefix("#") && line != "" {
      lines[i] = "declare " + line
      break
    }
  }
  lines.join("\n")
}

///|
priv struct LetMutCollector {
  bindings : Array[(String, String?)]
}

///|
fn render_type_ast(ty : @syntax.Type) -> String {
  match ty {
    Any(..) => "_"
    Name(constr_id~, tys~, ..) => {
      let base = match constr_id.id {
        Ident(name~) => name
        Dot(pkg~, id~) => "@" + pkg + "." + id
      }
      if tys.is_empty() {
        base
      } else {
        base + "[" + tys.iter().map(render_type_ast).collect().join(", ") + "]"
      }
    }
    Option(ty~, ..) => render_type_ast(ty) + "?"
    Tuple(tys~, ..) =>
      "(" + tys.iter().map(render_type_ast).collect().join(", ") + ")"
    Object(constr_id) =>
      "&" +
      (match constr_id.id {
        Ident(name~) => name
        Dot(pkg~, id~) => "@" + pkg + "." + id
      })
    Arrow(args~, res~, is_async~, ..) => {
      let prefix = if is_async is Some(_) { "async " } else { "" }
      prefix +
      "(" +
      args.iter().map(render_type_ast).collect().join(", ") +
      ") -> " +
      render_type_ast(res)
    }
  }
}

///|
impl @syntax.IterVisitor for LetMutCollector with fn visit_Expr_LetMut(
  self,
  binder~,
  ty~,
  expr~,
  body~,
  loc~,
) {
  self.bindings.push((binder.name, ty.map(render_type_ast)))
  @syntax.IterVisitor::visit_Expr_LetMut(
    @syntax.IterVisitor::base(self),
    binder~,
    ty~,
    expr~,
    body~,
    loc~,
  )
}

///|
fn collect_let_muts(
  impls : @list.List[@syntax.Impl],
) -> Array[(String, String?)] {
  let collector : LetMutCollector = { bindings: [], }
  for item in impls {
    @syntax.IterVisitor::visit_Impl(collector, item)
  }
  collector.bindings
}

///|
fn starts_binding(trimmed : String, prefix : String) -> Bool {
  guard trimmed.has_prefix(prefix) else { return false }
  match trimmed.get_char(prefix.length()) {
    Some(' ') | Some(':') | Some('=') => true
    _ => false
  }
}

///|
/// Heal printer output so every `LetMut(binder, ty)` recorded in the AST keeps
/// both `mut` and any explicit `: Type` annotation.
fn heal_let_mut(text : String, bindings : Array[(String, String?)]) -> String {
  guard !bindings.is_empty() else { return text }
  let lines = text.split("\n").map(l => l.to_owned()).to_array()
  let mut cursor = 0
  for binding in bindings {
    let (name, ty_opt) = binding
    let mut_prefix = "let mut " + name
    let plain_prefix = "let " + name
    for idx in cursor..<lines.length() {
      let line = lines[idx]
      let trimmed = line.trim_start().to_owned()
      let indent = line[:line.length() - trimmed.length()].to_owned()
      if starts_binding(trimmed, mut_prefix) {
        if ty_opt is Some(ty_str) && trimmed.find("=") is Some(eq) {
          let lhs = trimmed[:eq].to_owned()
          if !lhs.contains(":") {
            lines[idx] = indent +
              mut_prefix +
              " : " +
              ty_str +
              " " +
              trimmed[eq:].to_owned()
          }
        }
        cursor = idx + 1
        break
      }
      if starts_binding(trimmed, plain_prefix) {
        match trimmed.find("=") {
          Some(eq) => {
            let lhs = trimmed[:eq].to_owned()
            if lhs.contains(":") {
              lines[idx] = indent + "let mut " + trimmed[4:].to_owned()
            } else {
              match ty_opt {
                Some(ty_str) =>
                  lines[idx] = indent +
                    mut_prefix +
                    " : " +
                    ty_str +
                    " " +
                    trimmed[eq:].to_owned()
                None =>
                  lines[idx] = indent + "let mut " + trimmed[4:].to_owned()
              }
            }
          }
          None => lines[idx] = indent + "let mut " + trimmed[4:].to_owned()
        }
        cursor = idx + 1
        break
      }
    }
  }
  lines.join("\n")
}
