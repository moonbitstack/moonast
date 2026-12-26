// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct RootIdentity {}

///|
impl @moonast.Folder for RootIdentity

///|
test "root zero-IO facade exposes attr, quote, gen, visit and derive without cli or async" {
  let source =
    #|#reg.item(offset="0x20")
    #|pub struct Reg {
    #|  bits : Int
    #|}
  let decls = @moonast.read("reg.mbt", source)
  assert_eq(decls.length(), 1)
  guard @moonast.find(decls[0].attrs(), "reg.item") is Some(a) else {
    fail("expected attribute")
  }
  let args = @moonast.Spec::new("reg.item").required("offset", Str).bind(a)
  assert_eq(args.int64("offset"), Some(32L))
  let code = @moonast.items("pub fn $name() -> Int64 { $off }")
    .set("name", @moonast.ident("reg_offset"))
    .set("off", @moonast.int64(32L))
    .render()
  @moonast.verify_generated_syntax(code)
  assert_true(code.to_string().contains("32L"))
  let (parsed, _) = @parser.parse_string(source)
  let folded = @moonast.fold_all(RootIdentity::{ }, parsed)
  assert_eq(folded.length(), 1)
  guard @moonast.DeriveInput::from_decl(decls[0]) is Some(di) else {
    fail("expected DeriveInput")
  }
  assert_eq(
    @moonast.impl_header_with_bounds(di, "Show"),
    "pub impl Show for Reg",
  )
}
