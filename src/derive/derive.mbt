// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Normalized type declaration input for `#derive` code generators, carrying
/// the type name, generic parameters, visibility, body shape, doc comment,
/// source span and annotations.
pub(all) struct DeriveInput {
  name : String
  params : Array[String]
  public : Bool
  shape : @gen.Shape
  doc : String
  span : @gen.DeclSpan
  attrs : @list.List[@attribute.Attribute]
  file : String
  decl : @gen.Decl
}

///|
/// Extract a `DeriveInput` from any type declaration (`Struct`, `Enum`, tuple
/// struct or empty struct). Returns `None` for non-type declarations.
pub fn DeriveInput::from_decl(decl : @gen.Decl) -> DeriveInput? {
  guard decl.shape() is Some(shape) else { return None }
  Some({
    name: decl.name(),
    params: decl.params(),
    public: decl.is_public(),
    shape,
    doc: decl.doc(),
    span: decl.span(),
    attrs: decl.attrs(),
    file: decl.file(),
    decl,
  })
}

///|
/// Render the type applied to its generic parameters, e.g. `Pair[A, B]` or
/// `Point` when non-generic.
pub fn DeriveInput::self_type(self : DeriveInput) -> String {
  if self.params.is_empty() {
    self.name
  } else {
    self.name + "[" + self.params.join(", ") + "]"
  }
}

///|
/// Record fields when this input is a record struct; empty otherwise.
pub fn DeriveInput::fields(self : DeriveInput) -> Array[@gen.Field] {
  match self.shape {
    Record(fields~) => fields
    _ => []
  }
}

///|
/// Enum variants when this input is an enum; empty otherwise.
pub fn DeriveInput::cases(self : DeriveInput) -> Array[@gen.Case] {
  match self.shape {
    Cases(cases~) => cases
    _ => []
  }
}

///|
/// Open code-generation contract for deriving trait implementations or helper
/// methods from a `DeriveInput`.
pub(open) trait Deriver {
  /// Full attribute name that triggers this deriver, e.g. `"ast.attr"`.
  fn attr_name(Self) -> String
  /// Emit generated declarations for one annotated type.
  fn expand(Self, DeriveInput) -> @quote.Code raise
}

///|
/// Run `deriver` over every type declaration in `decls` annotated with
/// `deriver.attr_name()` and join the emitted declarations in source order.
pub fn run_deriver(
  deriver : &Deriver,
  decls : Array[@gen.Decl],
) -> @quote.Code raise {
  let target = deriver.attr_name()
  let out : Array[@quote.Code] = []
  for decl in decls {
    guard @attr.find(decl.attrs(), target) is Some(_) else { continue }
    guard DeriveInput::from_decl(decl) is Some(input) else {
      let sp = decl.span()
      fail(
        "\{decl.file()}:\{sp.line}:\{sp.column}: `#\{target}` requires a struct or enum",
      )
    }
    out.push(deriver.expand(input))
  }
  @quote.join(out)
}

///|
/// Format a generic quantifier bound list `[A : Show + Hash, B : Show + Hash]`,
/// or `""` when `params` is empty.
pub fn with_type_bounds(
  params : ArrayView[String],
  bounds : ArrayView[String],
) -> String {
  if params.is_empty() {
    return ""
  }
  let bound_str = bounds.to_owned().join(" + ")
  let items = params
    .to_owned()
    .map(p => if bound_str == "" { p } else { "\{p} : \{bound_str}" })
  "[" + items.join(", ") + "]"
}

///|
/// Synthesize a complete `impl` header with automatically inferred trait bounds
/// for every generic type parameter, e.g.
/// `pub impl[A : Show, B : Show] Show for Pair[A, B]` (or ending with
/// ` with fn <method_name>` when `method_name` is non-empty).
pub fn impl_header_with_bounds(
  input : DeriveInput,
  trait_name : String,
  extra_bounds~ : Array[String] = [],
  method_name~ : String = "",
) -> String {
  let vis = if input.public { "pub " } else { "" }
  let all_bounds = [trait_name]
  for b in extra_bounds {
    if b != "" && !all_bounds.contains(b) {
      all_bounds.push(b)
    }
  }
  let quant = with_type_bounds(input.params[:], all_bounds[:])
  let tail = if method_name == "" { "" } else { " with fn \{method_name}" }
  "\{vis}impl\{quant} \{trait_name} for \{input.self_type()}\{tail}"
}

///|
/// Self-hosting `#ast.attr("ns.name")` deriver that emits a complete
/// `@attr.FromAttr` implementation for an annotated configuration struct.
pub struct AttrDeriveGenerator {}

///|
/// Create an `AttrDeriveGenerator`.
pub fn AttrDeriveGenerator::new() -> AttrDeriveGenerator {
  AttrDeriveGenerator::{ }
}

///|
fn field_spec_step(
  field : @gen.Field,
  file : String,
) -> (String, String, String) raise {
  let attrs = field.attrs
  let key = match @attr.find(attrs, "ast.rename") {
    Some(a) =>
      @attr.Spec::new("ast.rename")
      .positional("name", Str)
      .bind(a, file~)
      .str("name")
      .unwrap_or(field.name)
    None => field.name
  }
  let is_pos = @attr.find(attrs, "ast.positional") is Some(_)
  let custom_kind = match @attr.find(attrs, "ast.kind") {
    Some(a) =>
      @attr.Spec::new("ast.kind")
      .positional("kind", Ident)
      .bind(a, file~)
      .str("kind")
    None => None
  }
  let key_lit = @quote.string(key).to_string()
  let ty = field.ty.trim().to_owned()
  match ty {
    "Bool" =>
      (
        ".optional(\{key_lit}, Bool)",
        "args.bool(\{key_lit}).unwrap_or(false)",
        key,
      )
    "Bool?" | "Option[Bool]" =>
      (".optional(\{key_lit}, Bool)", "args.bool(\{key_lit})", key)
    "Int" | "Int32" => {
      let step = if is_pos {
        ".positional(\{key_lit}, Str)"
      } else {
        ".required(\{key_lit}, Str)"
      }
      (step, "args.int(\{key_lit}).unwrap_or(0)", key)
    }
    "Int?" | "Int32?" | "Option[Int]" | "Option[Int32]" =>
      (".optional(\{key_lit}, Str)", "args.int(\{key_lit})", key)
    "Int64" => {
      let step = if is_pos {
        ".positional(\{key_lit}, Str)"
      } else {
        ".required(\{key_lit}, Str)"
      }
      (step, "args.int64(\{key_lit}).unwrap_or(0L)", key)
    }
    "Int64?" | "Option[Int64]" =>
      (".optional(\{key_lit}, Str)", "args.int64(\{key_lit})", key)
    "Double" => {
      let step = if is_pos {
        ".positional(\{key_lit}, Str)"
      } else {
        ".required(\{key_lit}, Str)"
      }
      (step, "args.double(\{key_lit}).unwrap_or(0.0)", key)
    }
    "Double?" | "Option[Double]" =>
      (".optional(\{key_lit}, Str)", "args.double(\{key_lit})", key)
    "Array[String]" => {
      let kind = custom_kind.unwrap_or("Str")
      let step = if is_pos {
        ".many(\{key_lit}, \{kind}, positional=true)"
      } else {
        ".many(\{key_lit}, \{kind})"
      }
      (step, "args.strs(\{key_lit})", key)
    }
    "String?" | "Option[String]" => {
      let kind = custom_kind.unwrap_or("Str")
      let step = if is_pos {
        ".positional(\{key_lit}, \{kind}, optional=true)"
      } else {
        ".optional(\{key_lit}, \{kind})"
      }
      (step, "args.str(\{key_lit})", key)
    }
    _ => {
      let kind = custom_kind.unwrap_or("Str")
      let step = if is_pos {
        ".positional(\{key_lit}, \{kind})"
      } else {
        ".required(\{key_lit}, \{kind})"
      }
      (step, "args.str(\{key_lit}).unwrap_or(\"\")", key)
    }
  }
}

///|
pub impl Deriver for AttrDeriveGenerator with fn attr_name(_) {
  "ast.attr"
}

///|
pub impl Deriver for AttrDeriveGenerator with fn expand(_, input) {
  guard @attr.find(input.attrs, "ast.attr") is Some(annotation) else {
    fail("missing `#ast.attr` annotation on `\{input.name}`")
  }
  let bound = @attr.Spec::new("ast.attr")
    .positional("name", Str)
    .bind(annotation, file=input.file)
  let attr_target = bound.str("name").unwrap_or("")
  let fields = input.fields()
  let spec_chain = StringBuilder()
  spec_chain.write_string("@attr.Spec::new(\{@quote.string(attr_target)})")
  let entries : Array[(String, @quote.Code)] = []
  for field in fields {
    let (step, expr_src, _) = field_spec_step(field, input.file)
    spec_chain.write_string(step)
    entries.push((field.name, @quote.expr(expr_src).render()))
  }
  let head = impl_header_with_bounds(
    input,
    "@attr.FromAttr",
    method_name="from_attr",
  )
  let ctor = record_literal(input.name, entries)
  let source = "\{head}(attr, file) {\n  let args = \{spec_chain}.bind(attr, file~)\n  $ctor\n}"
  @quote.items(source).set("ctor", ctor).render()
}

///|
pub impl @gen.Generator for AttrDeriveGenerator with fn name(_) {
  "ast-attr"
}

///|
pub impl @gen.Generator for AttrDeriveGenerator with fn generate(self, decls) {
  run_deriver(self, decls)
}
