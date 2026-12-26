// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "SuberrorView, TypeAliasView, ConstView, type_params, doc and span extraction" {
  let source =
    #|/// Network failure error.
    #|pub(all) suberror NetError {
    #|  Timeout(ms~ : Int)
    #|  Closed
    #|}
    #|
    #|/// Alias for a string map.
    #|pub type StrMap[V] = Map[String, V]
    #|
    #|/// Default retry limit.
    #|pub const MAX_RETRIES : Int = 3
    #|
    #|/// Format a keyed value.
    #|pub fn[T : Show + Hash, U : Eq] format_pair(a : T, b : U) -> String {
    #|  ignore(b)
    #|  a.to_string()
    #|}
    #|
    #|/// User record.
    #|pub struct User {
    #|  /// Primary identifier.
    #|  id : Int
    #|  /// Display name.
    #|  name : String
    #|}
  let decls = @gen.read("sample.mbt", source)
  let errs = @gen.read_suberrors(decls)
  assert_eq(errs.length(), 1)
  assert_eq(errs[0].name, "NetError")
  assert_eq(errs[0].public, true)
  assert_eq(errs[0].all, true)
  assert_eq(errs[0].doc, "Network failure error.")
  assert_eq(errs[0].cases.length(), 2)
  assert_eq(errs[0].cases[0].name, "Timeout")
  assert_eq(errs[0].span.line, 2)

  let aliases = @gen.read_type_aliases(decls)
  assert_eq(aliases.length(), 1)
  assert_eq(aliases[0].name, "StrMap")
  assert_eq(aliases[0].params, ["V"])
  assert_eq(aliases[0].target, "Map[String, V]")
  assert_eq(aliases[0].doc, "Alias for a string map.")

  let consts = @gen.read_consts(decls)
  assert_eq(consts.length(), 1)
  assert_eq(consts[0].name, "MAX_RETRIES")
  assert_eq(consts[0].ty, Some("Int"))
  assert_eq(consts[0].is_constant, true)
  assert_eq(consts[0].doc, "Default retry limit.")

  let fn_decl = decls[3]
  assert_eq(fn_decl.type_params(), [
    { name: "T", bounds: ["Show", "Hash"], },
    { name: "U", bounds: ["Eq"], },
  ])
  assert_eq(fn_decl.doc(), "Format a keyed value.")
  assert_true(fn_decl.span().end > fn_decl.span().start)

  let struct_decl = decls[4]
  assert_eq(struct_decl.doc(), "User record.")
  let fdocs = struct_decl.field_docs()
  assert_eq(fdocs.get("id"), Some("Primary identifier."))
  assert_eq(fdocs.get("name"), Some("Display name."))
  let fspans = struct_decl.field_spans()
  assert_eq(fspans.length(), 2)
  assert_eq(fspans[0].0, "id")
  assert_true(fspans[1].1.line > fspans[0].1.line)
}

///|
test "verify_generated_syntax, verify_generated_source, OriginMap and diff_stale" {
  let valid = @quote.items("pub fn ok() -> Int { 1 }").render()
  @gen.verify_generated_syntax(valid)
  let bad_expr = @quote.expr("1 + 2").render()
  let caught_code = try {
    @gen.verify_generated_syntax(bad_expr)
    false
  } catch {
    @gen.Syntax(..) => true
  }
  assert_true(caught_code)

  let caught_src = try {
    @gen.verify_generated_source("pub fn broken( -> Int {", file="bad.g.mbt")
    false
  } catch {
    @gen.Syntax(file="bad.g.mbt", line=1, ..) => true
    _ => false
  }
  assert_true(caught_src)

  let omap = @gen.OriginMap::new()
  let decls = @gen.read(
    "models.mbt", "\n#demo.gen\npub struct Item { id : Int }",
  )
  omap.record_decl(gen_start=3, gen_end=8, decls[0], attr="demo.gen")
  assert_eq(omap.length(), 1)
  assert_eq(omap.format_loc(5), Some("models.mbt:2:1 (#demo.gen)"))
  assert_eq(omap.format_loc(1), None)

  assert_eq(@gen.diff_stale("a\nb\n", "a\r\nb\r\n"), "")
  let summary = @gen.diff_stale(
    "line1\nline2\n",
    "line1\nchanged\n",
    output="out.g.mbt",
  )
  assert_true(summary.contains("--- actual (out.g.mbt)"))
  assert_true(summary.contains("@@ line 2 @@"))
  assert_true(summary.contains("- changed"))
  assert_true(summary.contains("+ line2"))
}

///|
test "AspectGenerator generates 3-layer zero-closure Kleisli onion in exact order" {
  let source =
    #|#aspect.wrap(around="metrics", order="30")
    #|#aspect.wrap(around="auth", order="10")
    #|#aspect.wrap(around="trace", order="20")
    #|pub fn handle(x : Int, label~ : String, opt~ : Bool = false) -> Int raise {
    #|  ignore((label, opt))
    #|  x + 1
    #|}
    #|
    #|#aspect.wrap(around="outer", order="1")
    #|#aspect.wrap(around="inner", order="2")
    #|pub async fn fetch(id : Int) -> Int {
    #|  id
    #|}
  let rendered = @gen.render(@gen.AspectGenerator::new(), [("svc.mbt", source)])
  @gen.verify_generated_source(rendered, file="svc.g.mbt")
  // Verify exact outer -> middle -> inner enter order and inner -> middle -> outer exit order
  let auth_in = rendered.find("auth_enter(\"handle\")").unwrap_or(-1)
  let trace_in = rendered.find("trace_enter(\"handle\")").unwrap_or(-1)
  let metrics_in = rendered.find("metrics_enter(\"handle\")").unwrap_or(-1)
  let target_call = rendered.find("handle(x, label~, opt?)").unwrap_or(-1)
  let metrics_out = rendered.find("metrics_exit(").unwrap_or(-1)
  let trace_out = rendered.find("trace_exit(").unwrap_or(-1)
  let auth_out = rendered.find("auth_exit(").unwrap_or(-1)
  assert_true(auth_in >= 0 && auth_in < trace_in)
  assert_true(trace_in < metrics_in)
  assert_true(metrics_in < target_call)
  assert_true(target_call < metrics_out)
  assert_true(metrics_out < trace_out)
  assert_true(trace_out < auth_out)
  // Verify error propagation unwinds inner -> middle -> outer
  let metrics_err = rendered.find("metrics_error(").unwrap_or(-1)
  let trace_err = rendered.find("trace_error(").unwrap_or(-1)
  let auth_err = rendered.find("auth_error(").unwrap_or(-1)
  assert_true(metrics_err >= 0 && metrics_err < trace_err)
  assert_true(trace_err < auth_err)
  // Verify zero closures emitted
  assert_true(!rendered.contains("fn("))
  assert_true(!rendered.contains("() =>"))
  // Verify async non-raising wrapper omits try/catch and keeps async
  assert_true(rendered.contains("pub async fn wrapped_fetch(id : Int) -> Int"))
  assert_true(rendered.contains("outer_enter(\"fetch\")"))
  assert_true(rendered.contains("inner_enter(\"fetch\")"))
}

///|
test "CompositeGenerator combines multiple generators in one render pass" {
  let composite = @gen.CompositeGenerator::new("combined", [
    @gen.AspectGenerator::new(),
  ])
  let src =
    #|#aspect.wrap(around="log", order="1")
    #|pub fn ping(x : Int) -> Int { x }
  let out = @gen.render(composite, [("a.mbt", src)])
  assert_true(out.has_prefix("// Generated by combined from a.mbt."))
  assert_true(out.contains("wrapped_ping"))
}
