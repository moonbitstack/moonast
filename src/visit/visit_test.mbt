// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct IdentityFolder {}

///|
impl @visit.Folder for IdentityFolder

///|
struct IntCounter {
  mut count : Int32
  types : Array[String]
}

///|
impl @visit.Visitor for IntCounter with fn visit_expr(self, expr) {
  if expr is Constant(c=Int(_), ..) {
    self.count = self.count + 1
  }
  @visit.walk_expr(self, expr)
}

///|
impl @visit.Visitor for IntCounter with fn visit_type(self, ty) {
  if ty is Name(constr_id={ id: Ident(name~), .. }, ..) {
    self.types.push(name)
  }
  @visit.walk_type(self, ty)
}

///|
struct BumpInts {}

///|
impl @visit.Folder for BumpInts with fn fold_expr(self, expr) {
  let rewritten = @visit.fold_expr_children(self, expr)
  match rewritten {
    Constant(c=Int("1"), loc~) => Constant(c=Int("100"), loc~)
    _ => rewritten
  }
}

///|
test "Visitor recursively descends across impls, labelled params, patterns and types" {
  let source =
    #|pub struct Box[T] {
    #|  value : T
    #|}
    #|
    #|pub fn calc(a : Int, scale~ : Double = 1.0) -> Int {
    #|  let mut acc : Int = 1
    #|  for i in 0..<3 {
    #|    acc = acc + i + 2
    #|  }
    #|  match a {
    #|    0 => acc
    #|    n if n > 1 => acc + n
    #|    _ => 3
    #|  }
    #|}
  let (impls, reports) = @parser.parse_string(source)
  assert_eq(reports.length(), 0)
  let counter : IntCounter = { count: 0, types: [], }
  @visit.visit_all(counter, impls)
  assert_true(counter.count >= 5)
  assert_true(counter.types.contains("Double"))
  assert_true(counter.types.contains("Int"))
}

///|
test "identity Folder round-trips complex MoonBit file verbatim" {
  let complex =
    #|pub struct Point {
    #|  x : Int
    #|  mut y : String?
    #|}
    #|
    #|pub enum Tree[T] {
    #|  Leaf(T)
    #|  Node(left~ : Tree[T], right~ : Tree[T])
    #|}
    #|
    #|pub suberror AppErr {
    #|  Bad(String)
    #|}
    #|
    #|pub trait Named {
    #|  name(Self) -> String
    #|}
    #|
    #|pub fn[T : Show] process(items : Array[T], limit~ : Int = 10) -> Int raise AppErr {
    #|  let mut total : Int = 0
    #|  for item in items {
    #|    let label = "item:\{item}"
    #|    ignore(label)
    #|    total = total + 1
    #|  }
    #|  let res = match total {
    #|    0 => raise Bad("empty")
    #|    n if n > limit => limit
    #|    n => n
    #|  }
    #|  let doubled = [1, 2, 3].map(x => x * 2)
    #|  ignore(doubled)
    #|  res
    #|}
  let (parsed, reports) = @parser.parse_string(complex)
  assert_eq(reports.length(), 0)
  let folded = @visit.fold_all(IdentityFolder::{ }, parsed)
  let before = @fmt.format(@fmt.impls_to_string(parsed))
  let after = @fmt.format(@fmt.impls_to_string(folded))
  assert_eq(after, before)
}

///|
test "custom Folder transforms AST expressions immutably" {
  let (parsed, _) = @parser.parse_string("pub fn f() -> Int {\n  1 + 2\n}")
  let folded = @visit.fold_all(BumpInts::{ }, parsed)
  let out = @fmt.format(@fmt.impls_to_string(folded))
  assert_true(out.contains("100 + 2"))
  // Original AST remains untouched
  assert_true(@fmt.format(@fmt.impls_to_string(parsed)).contains("1 + 2"))
}
