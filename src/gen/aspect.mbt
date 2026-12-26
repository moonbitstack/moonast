// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Generate a compile-time aspect wrapper function (`#aspect.wrap`) around a
/// `Decl::Func`, invoking optional `before` and `after` hook statements while
/// preserving parameter passing, `async`, visibility, return type and `raise`.
pub fn wrap_aspect(
  decl : Decl,
  wrapper_name : String,
  before? : @quote.Code,
  after? : @quote.Code,
) -> @quote.Code raise {
  guard decl is Func(owner~, name~, params~, returns~, is_async~, public~, ..) else {
    fail("wrap_aspect requires a function declaration")
  }
  let target = match owner {
    Some(o) => "\{o}::\{name}"
    None => name
  }
  let declared_params : Array[String] = []
  let passed_args : Array[String] = []
  for p in params {
    guard p.declared() is Some(d) && p.passed() is Some(a) else {
      fail("wrap_aspect requires named, typed parameters on \{target}")
    }
    declared_params.push(d)
    passed_args.push(a)
  }
  let vis = if public { "pub " } else { "" }
  let async_kw = if is_async { "async " } else { "" }
  let ret_ty = returns.unwrap_or("Unit")
  let raises = decl.raises()
  let raise_suffix = if raises == "" { "" } else { " " + raises }
  let stmts : Array[@quote.Code] = []
  if before is Some(b) {
    stmts.push(b)
  }
  let args_text = passed_args.join(", ")
  let params_text = declared_params.join(", ")
  let call_line = "let __aspect_res = \{target}(\{args_text})"
  stmts.push(@quote.expr(call_line).render())
  if after is Some(a) {
    stmts.push(a)
  }
  stmts.push(@quote.expr("__aspect_res").render())
  let sig = "\{vis}\{async_kw}fn $wrap(\{params_text}) -> \{ret_ty}\{raise_suffix} {\n  $body*\n}"
  @quote.items(sig)
  .set("wrap", @quote.ident(wrapper_name))
  .splice("body", stmts)
  .render()
}

///|
/// One `#aspect.wrap(around="...", order="...")` layer attached to a function
/// declaration. Smaller `order` wraps on the outside (enters first and exits
/// last), forming a deterministic zero-closure Kleisli onion chain.
#derive(Eq, Debug)
pub(all) struct AroundSpec {
  around : String
  order : Int32
  name : String?
}

///|
pub extend AroundSpec with Eq::{equal, not_equal}

///|
pub extend AroundSpec with Debug::{to_repr}

///|
fn around_kind(annotation : @attribute.Attribute) -> @attr.Kind {
  match annotation.parsed {
    Some(Apply(_, props)) =>
      for prop in props {
        match prop {
          Labeled("around", Ident(_)) | Expr(Ident(_)) => return Path
          Labeled("around", String(_)) | Expr(String(_)) => return Str
          _ => ()
        }
      }
    _ => ()
  }
  Str
}

///|
/// Sort aspect layers stably by ascending `order` (outermost first; ties
/// preserve source declaration order).
fn sort_aspects(specs : ArrayView[AroundSpec]) -> Array[AroundSpec] {
  let out = specs.to_owned()
  for i in 1..<out.length() {
    let key = out[i]
    let mut j = i
    while j > 0 && out[j - 1].order > key.order {
      out[j] = out[j - 1]
      j = j - 1
    }
    out[j] = key
  }
  out
}

///|
/// Parse all `#aspect.wrap(...)` annotations on `decl`, validate each against
/// the attribute schema and return them stably sorted outermost-first by `order`.
pub fn parse_aspects(decl : Decl) -> Array[AroundSpec] raise {
  let attrs = decl.attrs()
  let file = decl.file()
  let bad = @attr.malformed(attrs, "aspect")
  if bad.get(0) is Some(a) {
    let line = a.loc.start.lnum
    let col = a.loc.start.column()
    fail("\{file}:\{line}:\{col}: malformed `#aspect.` annotation `\{a.raw}`")
  }
  let raw_specs : Array[AroundSpec] = []
  for annotation in @attr.all(attrs, "aspect.wrap") {
    let spec = @attr.Spec::new("aspect.wrap")
      .positional("around", around_kind(annotation))
      .optional("order", Str)
      .optional("name", Str)
    let args = spec.bind(annotation, file~)
    let around = args.str("around").unwrap_or("")
    let order = args.int("order").unwrap_or(0)
    let name = args.str("name")
    raw_specs.push({ around, order, name, })
  }
  sort_aspects(raw_specs[:])
}

///|
/// Build a single recursive static zero-closure onion expression for a raising
/// function: each layer enters before the inner expression, exits with the
/// result on normal return, and notifies `<around>_error` before re-raising.
fn build_raising_onion(
  ordered : ArrayView[AroundSpec],
  idx : Int32,
  fn_name : String,
  call_expr : String,
) -> String {
  if idx >= ordered.length() {
    return call_expr
  }
  let layer = ordered[idx]
  let ctx = "__aspect_ctx_\{idx}"
  let res = "__aspect_res_\{idx}"
  let err = "__aspect_err_\{idx}"
  let quoted_name = @quote.string(fn_name).to_string()
  let inner = build_raising_onion(ordered, idx + 1, fn_name, call_expr)
  "let \{ctx} = \{layer.around}_enter(\{quoted_name})\n" +
  "let \{res} = try {\n" +
  "\{inner}\n" +
  "} catch {\n" +
  "  \{err} => {\n" +
  "    \{layer.around}_error(\{ctx}, \{err})\n" +
  "    raise \{err}\n" +
  "  }\n" +
  "}\n" +
  "\{layer.around}_exit(\{ctx}, \{res})\n" +
  "\{res}"
}

///|
/// Build a flat zero-closure onion block for a non-raising function: enters
/// outer-to-inner, invokes the target once, and exits inner-to-outer.
fn build_plain_onion(
  ordered : ArrayView[AroundSpec],
  fn_name : String,
  call_expr : String,
) -> String {
  let lines : Array[String] = []
  let quoted_name = @quote.string(fn_name).to_string()
  for idx, layer in ordered {
    lines.push(
      "let __aspect_ctx_\{idx} = \{layer.around}_enter(\{quoted_name})",
    )
  }
  lines.push("let __aspect_res = \{call_expr}")
  for step = ordered.length() - 1; step >= 0; step = step - 1 {
    let layer = ordered[step]
    lines.push("\{layer.around}_exit(__aspect_ctx_\{step}, __aspect_res)")
  }
  lines.push("__aspect_res")
  lines.join("\n")
}

///|
/// Emit a zero-closure-allocation static Kleisli onion wrapper around a
/// `Decl::Func` for stacked `specs` (sorted ascending by `order`, outermost
/// first). Supports sync, `async`, and raising/polymorphic-error functions.
pub fn wrap_onion(
  decl : Decl,
  specs : ArrayView[AroundSpec],
  wrapper_name~ : String = "",
) -> @quote.Code raise {
  guard decl is Func(owner~, name~, params~, returns~, is_async~, public~, ..) else {
    fail("wrap_onion requires a function declaration")
  }
  guard !specs.is_empty() else {
    fail("wrap_onion requires at least one AroundSpec")
  }
  let ordered = sort_aspects(specs)
  let target = match owner {
    Some(o) => "\{o}::\{name}"
    None => name
  }
  let chosen = if wrapper_name != "" {
    wrapper_name
  } else {
    let mut custom : String? = None
    for s in ordered {
      if s.name is Some(n) {
        custom = Some(n)
      }
    }
    custom.unwrap_or("wrapped_" + name)
  }
  let full_wrap = match owner {
    Some(o) if !chosen.contains("::") => "\{o}::\{chosen}"
    _ => chosen
  }
  let declared_params : Array[String] = []
  let passed_args : Array[String] = []
  for p in params {
    guard p.declared() is Some(d) && p.passed() is Some(a) else {
      fail("wrap_onion requires named, typed parameters on \{target}")
    }
    declared_params.push(d)
    passed_args.push(a)
  }
  let vis = if public { "pub " } else { "" }
  let async_kw = if is_async { "async " } else { "" }
  let tparams = decl.type_params()
  let quantifiers = if tparams.is_empty() {
    ""
  } else {
    "[" +
    tparams
    .map(tp => {
      if tp.bounds.is_empty() {
        tp.name
      } else {
        tp.name + " : " + tp.bounds.join(" + ")
      }
    })
    .join(", ") +
    "]"
  }
  let ret_ty = returns.unwrap_or("Unit")
  let raises = decl.raises()
  let raise_suffix = if raises == "" { "" } else { " " + raises }
  let call_expr = "\{target}(\{passed_args.join(", ")})"
  let body = if raises == "" {
    build_plain_onion(ordered[:], name, call_expr)
  } else {
    build_raising_onion(ordered[:], 0, name, call_expr)
  }
  let source = "\{vis}\{async_kw}fn\{quantifiers} \{full_wrap}(\{declared_params.join(", ")}) -> \{ret_ty}\{raise_suffix} {\n\{body}\n}"
  @quote.items(source).render()
}

///|
/// Built-in `Generator` for `#aspect.wrap(around="...", order="...")` that
/// emits deterministic zero-closure static onion wrappers for every annotated
/// function in the input files.
pub struct AspectGenerator {
  prefix : String
}

///|
/// Create an `AspectGenerator` using `prefix` (default `"wrapped_"`) for
/// generated wrapper function names unless overridden via `name="..."`.
pub fn AspectGenerator::new(prefix~ : String = "wrapped_") -> AspectGenerator {
  { prefix, }
}

///|
pub impl Generator for AspectGenerator with fn name(_) {
  "aspect"
}

///|
pub impl Generator for AspectGenerator with fn generate(self, decls) {
  let out : Array[@quote.Code] = []
  for decl in decls {
    guard decl is Func(name~, ..) else { continue }
    let specs = parse_aspects(decl)
    if specs.is_empty() {
      continue
    }
    let mut custom_name = ""
    for s in specs {
      if s.name is Some(n) {
        custom_name = n
      }
    }
    let wname = if custom_name != "" { custom_name } else { self.prefix + name }
    out.push(wrap_onion(decl, specs[:], wrapper_name=wname))
  }
  @quote.join(out)
}
