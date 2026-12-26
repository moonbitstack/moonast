// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Derive generator for `#knob.config` structs: emits zero-boilerplate
/// `knob_schema() -> @moonknob.KnobSchema`, `@moonknob.Mergeable`, and a flat
/// `resolve(...)` precedence helper (`Preset < Config < Flat`) in `.g.mbt`,
/// allowing `moonknob` itself to stay zero-dependency.
pub struct KnobDeriveGenerator {}

///|
/// Create a `KnobDeriveGenerator`.
pub fn KnobDeriveGenerator::new() -> KnobDeriveGenerator {
  KnobDeriveGenerator::{ }
}

///|
priv struct KnobFieldMeta {
  field : @gen.Field
  key : String
  default_repr : String
  doc : String
  required : Bool
  sensitive : Bool
  deprecated : String?
}

///|
fn parse_knob_field(
  field : @gen.Field,
  field_docs : Map[String, String],
  file : String,
) -> KnobFieldMeta raise {
  let attrs = field.attrs
  let key = match @attr.find(attrs, "knob.name") {
    Some(a) =>
      @attr.Spec::new("knob.name")
      .positional("name", Str)
      .bind(a, file~)
      .str("name")
      .unwrap_or(field.name)
    None => field.name
  }
  let default_repr = match @attr.find(attrs, "knob.default") {
    Some(a) =>
      @attr.Spec::new("knob.default")
      .positional("value", Str)
      .bind(a, file~)
      .str("value")
      .unwrap_or("")
    None => ""
  }
  let required = @attr.find(attrs, "knob.required") is Some(_)
  let sensitive = @attr.find(attrs, "knob.sensitive") is Some(_)
  let deprecated = match @attr.find(attrs, "knob.deprecated") {
    Some(a) =>
      Some(
        @attr.Spec::new("knob.deprecated")
        .positional("replacement", Str, optional=true)
        .bind(a, file~)
        .str("replacement")
        .unwrap_or(""),
      )
    None => None
  }
  let doc = field_docs.get(field.name).unwrap_or("")
  { field, key, default_repr, doc, required, sensitive, deprecated, }
}

///|
fn emit_knob_schema(
  input : DeriveInput,
  metas : Array[KnobFieldMeta],
) -> @quote.Code raise {
  let vis = if input.public { "pub " } else { "" }
  let items : Array[@quote.Code] = []
  for m in metas {
    let args : Array[String] = [
      @quote.string(m.key).to_string(),
      "type_name=" + @quote.string(m.field.ty).to_string(),
    ]
    if m.default_repr != "" {
      args.push("default_repr=" + @quote.string(m.default_repr).to_string())
    }
    if m.doc != "" {
      args.push("doc=" + @quote.string(m.doc).to_string())
    }
    if m.required {
      args.push("required=true")
    }
    if m.sensitive {
      args.push("sensitive=true")
    }
    if m.deprecated is Some(repl) {
      args.push("deprecated=" + @quote.string(repl).to_string())
    }
    items.push(
      @quote.expr("@moonknob.KnobMeta::new(\{args.join(", ")})").render(),
    )
  }
  let source = "\{vis}fn $T::knob_schema() -> @moonknob.KnobSchema {\n  @moonknob.KnobSchema::new([$items*])\n}"
  @quote.items(source)
  .set("T", @quote.ident(input.name))
  .splice("items", items)
  .render()
}

///|
fn emit_knob_mergeable(
  input : DeriveInput,
  metas : Array[KnobFieldMeta],
) -> @quote.Code raise {
  let head = impl_header_with_bounds(
    input,
    "@moonknob.Mergeable",
    extra_bounds=["Eq"],
    method_name="merge_into",
  )
  let entries : Array[(String, @quote.Code)] = []
  for m in metas {
    let fname = m.field.name
    let key_lit = @quote.string(m.key).to_string()
    let pick = @quote.expr(
      "merge.pick(@moonknob.Merge::scoped_name(prefix, \{key_lit}), self.\{fname}, Some(extra.\{fname}))",
    ).render()
    entries.push((fname, pick))
  }
  let ctor = record_literal(input.name, entries)
  let source = "\{head}(self, extra, merge, prefix) {\n  $ctor\n}"
  @quote.items(source).set("ctor", ctor).render()
}

///|
fn emit_knob_resolve(
  input : DeriveInput,
  metas : Array[KnobFieldMeta],
  site : String,
) -> @quote.Code raise {
  let vis = if input.public { "pub " } else { "" }
  let self_ty = input.self_type()
  let quant = with_type_bounds(input.params[:], ["Eq"])
  let params : Array[String] = ["base : \{self_ty}", "config? : \{self_ty}"]
  let entries : Array[(String, @quote.Code)] = []
  for m in metas {
    let fname = m.field.name
    let key_lit = @quote.string(m.key).to_string()
    params.push("\{fname}? : \{m.field.ty}")
    let pick = @quote.expr("merge.pick(\{key_lit}, cur.\{fname}, \{fname})").render()
    entries.push((fname, pick))
  }
  params.push("wins~ : @moonknob.Wins = Extra")
  params.push("clash~ : @moonknob.OnClash[\{self_ty}] = Ignore")
  params.push("site~ : String = \{@quote.string(site)}")
  let ctor = record_literal(input.name, entries)
  let source = "\{vis}fn\{quant} \{input.name}::resolve(\{params.join(", ")}) -> \{self_ty} {\n" +
    "  let cur = match config {\n    Some(c) => c\n    None => base\n  }\n" +
    "  let merge = @moonknob.Merge::new(wins)\n" +
    "  let merged = $ctor\n" +
    "  merge.settle(clash, cur, merged, site)\n" +
    "}"
  @quote.items(source).set("ctor", ctor).render()
}

///|
pub impl Deriver for KnobDeriveGenerator with fn attr_name(_) {
  "knob.config"
}

///|
pub impl Deriver for KnobDeriveGenerator with fn expand(_, input) {
  guard @attr.find(input.attrs, "knob.config") is Some(annotation) else {
    fail("missing `#knob.config` annotation on `\{input.name}`")
  }
  let cfg = @attr.Spec::new("knob.config")
    .optional("site", Str)
    .optional("prefix", Str)
    .bind(annotation, file=input.file)
  let site = cfg.str("site").unwrap_or("\{input.name}.resolve")
  let fields = input.fields()
  let field_docs = input.decl.field_docs()
  let metas : Array[KnobFieldMeta] = []
  for f in fields {
    metas.push(parse_knob_field(f, field_docs, input.file))
  }
  @quote.join([
    emit_knob_schema(input, metas),
    emit_knob_mergeable(input, metas),
    emit_knob_resolve(input, metas, site),
  ])
}

///|
pub impl @gen.Generator for KnobDeriveGenerator with fn name(_) {
  "knob"
}

///|
pub impl @gen.Generator for KnobDeriveGenerator with fn generate(self, decls) {
  run_deriver(self, decls)
}
