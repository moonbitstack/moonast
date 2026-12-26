// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn first_attr(source : String) -> @attribute.Attribute {
  let (impls, _) = @parser.parse_string(source)
  match impls {
    More(TopFuncDef(fun_decl~, ..), ..) =>
      match fun_decl.attrs.head() {
        Some(a) => a
        None => abort("expected an attribute on function")
      }
    More(TopTypeDef(decl), ..) =>
      match decl.attrs.head() {
        Some(a) => a
        None => abort("expected an attribute on type")
      }
    _ => abort("expected a top-level declaration")
  }
}

///|
test "Args::int and Args::int64 parse decimal, negative, hex, bin, octal and underscores" {
  let src =
    #|#reg.reg(dec="-42", hex="0x10_FF", bin="0b1010_0101", oct="0o755", big="0x7FFF_FFFF_FFFF_FFFF")
    #|pub struct Ctrl { x : Int }
  let spec = @attr.Spec::new("reg.reg")
    .optional("dec", Str)
    .optional("hex", Str)
    .optional("bin", Str)
    .optional("oct", Str)
    .optional("big", Str)
    .optional("missing", Str)
  let args = spec.bind(first_attr(src), file="regs.mbt")
  assert_eq(args.int("dec"), Some(-42))
  assert_eq(args.int("hex"), Some(0x10FF))
  assert_eq(args.int("bin"), Some(0b10100101))
  assert_eq(args.int("oct"), Some(0o755))
  assert_eq(args.int("missing"), None)
  assert_eq(args.int64("big"), Some(0x7FFFFFFFFFFFFFFFL))
  assert_eq(args.int64("dec"), Some(-42L))
}

///|
test "Args::int64 reports exact column offset of offending hex digit" {
  // 1234567890123456789012345
  // #reg.reg(offset="0x10_G0")
  //                       ^ col 23
  let src = "#reg.reg(offset=\"0x10_G0\")\npub struct Ctrl { x : Int }"
  let spec = @attr.Spec::new("reg.reg").required("offset", Str)
  let args = spec.bind(first_attr(src), file="regs.mbt")
  let err = try {
    ignore(args.int64("offset"))
    None
  } catch {
    e => Some(e)
  }
  guard err
    is Some(Mistyped(key="offset", line=1, column=23, file="regs.mbt", ..)) else {
    fail("expected Mistyped at column 23")
  }
  // Leading whitespace inside string still computes exact column
  let src2 = "#reg.reg(offset=\"  0x10_G0\")\npub struct Ctrl { x : Int }"
  let args2 = spec.bind(first_attr(src2), file="regs.mbt")
  let err2 = try {
    ignore(args2.int("offset"))
    None
  } catch {
    e => Some(e)
  }
  guard err2
    is Some(Mistyped(key="offset", line=1, column=25, file="regs.mbt", ..)) else {
    fail("expected Mistyped at column 25")
  }
}

///|
test "Args::double parses floats with signs, underscores and exponents and locates bad char" {
  let src =
    #|#math.const(pi="3.141_59", tiny="-1.25e-4", bad="12.3x4")
    #|fn f() -> Unit { () }
  let spec = @attr.Spec::new("math.const")
    .optional("pi", Str)
    .optional("tiny", Str)
    .optional("bad", Str)
  let args = spec.bind(first_attr(src), file="math.mbt")
  assert_eq(args.double("pi"), Some(3.14159))
  assert_eq(args.double("tiny"), Some(-0.000125))
  // #math.const(pi="3.141_59", tiny="-1.25e-4", bad="12.3x4")
  // "12.3x4" starts at col 50, 'x' is offset 4 -> col 54
  let err = try {
    ignore(args.double("bad"))
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(Mistyped(key="bad", line=1, column=54, file="math.mbt", ..)) else {
    fail("expected Mistyped at column 54")
  }
}

///|
test "Args::list splits comma-separated and bracketed lists preserving nested brackets" {
  let src =
    #|#api.meta(tags="alpha, beta, gamma", types="[Map[String, Int], Array[Bool]]", empty="")
    #|fn f() -> Unit { () }
  let spec = @attr.Spec::new("api.meta")
    .optional("tags", Str)
    .optional("types", Str)
    .optional("empty", Str)
  let args = spec.bind(first_attr(src), file="api.mbt")
  assert_eq(args.list("tags"), Some(["alpha", "beta", "gamma"]))
  assert_eq(args.list("types"), Some(["Map[String, Int]", "Array[Bool]"]))
  assert_eq(args.list("empty"), Some([]))
  // Unclosed bracket error column check:
  // 1234567890123456789012345
  // #api.meta(tags="a, [b")
  //                    ^ col 20
  let bad_src = "#api.meta(tags=\"a, [b\")\nfn f() -> Unit { () }"
  let bad_args = spec.bind(first_attr(bad_src), file="api.mbt")
  let err = try {
    ignore(bad_args.list("tags"))
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(Mistyped(key="tags", line=1, column=20, file="api.mbt", ..)) else {
    fail("expected Mistyped at column 20")
  }
}

///|
test "Args::type_expr parses official syntax.Type and points at bad type token column" {
  let src =
    #|#api.out(ty="Array[Map[String, Int?]]")
    #|fn f() -> Unit { () }
  let spec = @attr.Spec::new("api.out").required("ty", Str)
  let args = spec.bind(first_attr(src), file="api.mbt")
  let parsed = args.type_expr("ty")
  guard parsed is Some(Name(constr_id={ id: Ident(name="Array"), .. }, ..)) else {
    fail("expected Array type AST")
  }
  // 12345678901234567890123456
  // #api.out(ty="Array[->]")
  //                    ^ col 20
  let bad_src = "#api.out(ty=\"Array[->]\")\nfn f() -> Unit { () }"
  let bad_args = spec.bind(first_attr(bad_src), file="api.mbt")
  let err = try {
    ignore(bad_args.type_expr("ty"))
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(Mistyped(key="ty", line=1, column=col, file="api.mbt", ..)) else {
    fail("expected Mistyped on bad type")
  }
  assert_true(col >= 20)
}
