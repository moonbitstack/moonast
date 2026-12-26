// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "DeriveInput, impl_header_with_bounds, product and sum combinators" {
  let source =
    #|pub struct Pair[A, B] {
    #|  first : A
    #|  second : B
    #|}
    #|
    #|pub enum Shape {
    #|  Empty
    #|  Circle(Double)
    #|  Rect(w~ : Double, h~ : Double)
    #|}
  let decls = @gen.read("types.mbt", source)
  guard @derive.DeriveInput::from_decl(decls[0]) is Some(pair_in) else {
    fail("expected DeriveInput for Pair")
  }
  assert_eq(pair_in.self_type(), "Pair[A, B]")
  assert_eq(
    @derive.impl_header_with_bounds(
      pair_in,
      "@serde.Serialize",
      extra_bounds=["Eq"],
      method_name="serialize",
    ),
    "pub impl[A : @serde.Serialize + Eq, B : @serde.Serialize + Eq] @serde.Serialize for Pair[A, B] with fn serialize",
  )
  let mapped = @derive.map_fields(pair_in.fields()[:], (f, idx) => {
    @quote.expr("emit(\{idx}, self.$f)").set("f", @quote.ident(f.name)).render()
  })
  assert_eq(mapped.map(c => c.to_string()), [
    "emit(0, self.first)", "emit(1, self.second)",
  ])
  let folded = @derive.fold_fields(pair_in.fields()[:], @quote.bool(true), (
    acc,
    f,
    _,
  ) => {
    @quote.expr("$acc && self.$f == other.$f")
    .set("acc", acc)
    .set("f", @quote.ident(f.name))
    .render()
  })
  assert_eq(
    folded.to_string(),
    "(true && self.first == other.first) && self.second == other.second",
  )

  guard @derive.DeriveInput::from_decl(decls[1]) is Some(shape_in) else {
    fail("expected DeriveInput for Shape")
  }
  let matched = @derive.match_variants("self", shape_in.cases()[:], (c, idx) => {
    let binds = @derive.variant_bindings(c)
    @quote.string("\{c.name}:\{idx}:\{binds.length()}")
  })
  let text = matched.to_string()
  assert_true(text.contains("Empty => \"Empty:0:0\""))
  assert_true(text.contains("Circle(v0) => \"Circle:1:1\""))
  assert_true(text.contains("Rect(w=v0, h=v1) => \"Rect:2:2\""))
}

///|
test "AttrDeriveGenerator self-hosts #ast.attr into valid FromAttr impl" {
  let source =
    #|#ast.attr("app.route")
    #|pub struct RouteAttr {
    #|  #ast.positional
    #|  path : String
    #|  deprecated : Bool
    #|  limit : Int?
    #|  tags : Array[String]
    #|}
  let rendered = @gen.render(@derive.AttrDeriveGenerator::new(), [
    ("attrs.mbt", source),
  ])
  @gen.verify_generated_source(rendered, file="attrs.g.mbt")
  assert_true(
    rendered.contains("pub impl @attr.FromAttr for RouteAttr with fn from_attr"),
  )
  assert_true(rendered.contains("@attr.Spec::new(\"app.route\")"))
  assert_true(rendered.contains(".positional(\"path\", Str)"))
  assert_true(rendered.contains("args.int(\"limit\")"))
  assert_true(rendered.contains("args.strs(\"tags\")"))
}

///|
test "KnobDeriveGenerator emits KnobSchema, Mergeable and flat resolve for #knob.config" {
  let source =
    #|#knob.config(site="server.config")
    #|pub struct ServerConfig {
    #|  /// Bind hostname.
    #|  #knob.default("127.0.0.1")
    #|  #knob.required
    #|  host : String
    #|  /// Listening TCP port.
    #|  #knob.default("8080")
    #|  port : Int
    #|  /// Shared API secret.
    #|  #knob.sensitive
    #|  token : String
    #|  #knob.deprecated("tls_mode")
    #|  legacy_tls : Bool
    #|}
  let rendered = @gen.render(@derive.KnobDeriveGenerator::new(), [
    ("config.mbt", source),
  ])
  @gen.verify_generated_source(rendered, file="config.g.mbt")
  assert_true(
    rendered.contains(
      "pub fn ServerConfig::knob_schema() -> @moonknob.KnobSchema",
    ),
  )
  assert_true(rendered.contains("sensitive=true"))
  assert_true(rendered.contains("deprecated=\"tls_mode\""))
  assert_true(
    rendered.contains(
      "pub impl @moonknob.Mergeable for ServerConfig with fn merge_into",
    ),
  )
  assert_true(rendered.contains("pub fn ServerConfig::resolve("))
  assert_true(rendered.contains("merge.settle(clash, cur, merged, site)"))
  // Sanity-check real @moonknob runtime types match emitted schema surface
  let schema = @moonknob.KnobSchema::new([
    @moonknob.KnobMeta::new(
      "host",
      type_name="String",
      default_repr="127.0.0.1",
      doc="Bind hostname.",
      required=true,
    ),
  ])
  assert_eq(schema.length(), 1)
}
