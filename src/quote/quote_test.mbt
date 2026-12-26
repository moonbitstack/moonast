///|
fn refusal(render : () -> @quote.Code raise @quote.Refused) -> @quote.Refused? {
  try render() catch {
    e => Some(e)
  } noraise {
    _ => None
  }
}

///|
test "names, types and expressions fill their own positions" {
  let source =
    #|fn $name() -> $T {
    #|  $value
    #|}
  let code = @quote.items(source)
    .set("name", @quote.ident("answer"))
    .set("T", @quote.ident("Int"))
    .set("value", @quote.int(42))
    .render()
  inspect(
    code,
    content=(
      #|///|
      #|fn answer() -> Int {
      #|  42
      #|}
      #|
    ),
  )
}

///|
test "a hole inside a string literal is text, escaped when it is a string" {
  let source =
    #|fn greet() -> String {
    #|  "$who says $what"
    #|}
  let code = @quote.items(source)
    .set("who", @quote.ident("moonast"))
    .set("what", @quote.string("say \"hi\"\n"))
    .render()
  inspect(
    code,
    content=(
      #|///|
      #|fn greet() -> String {
      #|  "moonast says say \"hi\"\n"
      #|}
      #|
    ),
  )
}

///|
test "a string fills an expression hole as a literal" {
  let code = @quote.expr("label($text)")
    .set("text", @quote.string("tab\there"))
    .render()
  inspect(
    code,
    content=(
      #|label("tab\there")
    ),
  )
}

///|
test "a list hole expands among statements" {
  let source =
    #|fn write(self : $T, s : Sink) -> Unit {
    #|  s.begin("$T")
    #|  $fields*
    #|  s.end()
    #|}
  let fields = ["x", "y"].map(name => {
    @quote.expr("s.field(\"$key\", self.$name)")
    .set("key", @quote.string(name))
    .set("name", @quote.ident(name))
    .render()
  })
  let code = @quote.items(source)
    .set("T", @quote.ident("Point"))
    .splice("fields", fields)
    .render()
  inspect(
    code,
    content=(
      #|///|
      #|fn write(self : Point, s : Sink) -> Unit {
      #|  s.begin("Point")
      #|  s.field("x", self.x)
      #|  s.field("y", self.y)
      #|  s.end()
      #|}
      #|
    ),
  )
}

///|
test "a list hole expands among array elements and positional arguments" {
  let names = [@quote.string("a"), @quote.string("b")]
  let code = @quote.expr("register($first, [$rest*], $more*)")
    .set("first", @quote.int(0))
    .splice("rest", names)
    .splice("more", [@quote.bool(true), @quote.ident("other")])
    .render()
  inspect(
    code,
    content=(
      #|register(0, ["a", "b"], true, other)
    ),
  )
}

///|
test "an empty list leaves the statements around it" {
  let source =
    #|fn f() -> Unit {
    #|  start()
    #|  $body*
    #|  stop()
    #|}
  inspect(
    @quote.items(source).splice("body", []).render(),
    content=(
      #|///|
      #|fn f() -> Unit {
      #|  start()
      #|  stop()
      #|}
      #|
    ),
  )
}

///|
test "a list hole that is a block's only statement expands into the block" {
  let source =
    #|fn register(app : App) -> Unit {
    #|  $lines*
    #|}
  let lines = ["a", "b"].map(name => {
    @quote.expr("app.add($name)").set("name", @quote.ident(name)).render()
  })
  inspect(
    @quote.items(source).splice("lines", lines).render(),
    content=(
      #|///|
      #|fn register(app : App) -> Unit {
      #|  app.add(a)
      #|  app.add(b)
      #|}
      #|
    ),
  )
  inspect(
    @quote.items(source).splice("lines", [lines[0]]).render(),
    content=(
      #|///|
      #|fn register(app : App) -> Unit {
      #|  app.add(a)
      #|}
      #|
    ),
  )
  inspect(
    @quote.items(source).splice("lines", []).render(),
    content=(
      #|///|
      #|fn register(app : App) -> Unit {
      #|  ()
      #|}
      #|
    ),
  )
}

///|
test "a hole after a package names something inside it" {
  let code = @quote.items("fn handle(app : @web.$T) -> Unit { @web.$run(app) }")
    .set("T", @quote.ident("App"))
    .set("run", @quote.ident("serve"))
    .render()
  inspect(
    code,
    content=(
      #|///|
      #|fn handle(app : @web.App) -> Unit {
      #|  @web.serve(app)
      #|}
      #|
    ),
  )
  let wrong = try {
    ignore(
      @quote.items("fn f(x : @web.$T) -> Unit { () }")
      .set("T", @quote.ident("@other.App"))
      .render(),
    )
    false
  } catch {
    _ => true
  }
  assert_eq(wrong, true)
}

///|
test "joining nothing is empty" {
  inspect(@quote.join([]), content="")
}

///|
test "a qualified name fills a type" {
  let code = @quote.items("fn handle(app : $App) -> Unit { () }")
    .set("App", @quote.ident("@moonapi.App"))
    .render()
  inspect(
    code,
    content=(
      #|///|
      #|fn handle(app : @moonapi.App) -> Unit {
      #|  ()
      #|}
      #|
    ),
  )
}

///|
test "a rendered type fills a type hole" {
  let element = @quote.ty("Map[String, $V]")
    .set("V", @quote.ident("Int"))
    .render()
  inspect(
    element,
    content=(
      #|Map[String, Int]
    ),
  )
  let code = @quote.items("fn f(x : Array[$E]) -> Unit { () }")
    .set("E", element)
    .render()
  inspect(
    code,
    content=(
      #|///|
      #|fn f(x : Array[Map[String, Int]]) -> Unit {
      #|  ()
      #|}
      #|
    ),
  )
}

///|
test "declarations join in order" {
  let a = @quote.items("fn a() -> Unit { () }").render()
  let b = @quote.items("fn b() -> Unit { () }").render()
  inspect(
    @quote.join([a, b]),
    content=(
      #|///|
      #|fn a() -> Unit {
      #|  ()
      #|}
      #|
      #|///|
      #|fn b() -> Unit {
      #|  ()
      #|}
      #|
    ),
  )
}

///|
test "two dollars are one" {
  inspect(
    @quote.expr("\"$$5\"").render(),
    content=(
      #|"$5"
    ),
  )
}

///|
test "a hole given nothing is refused" {
  guard refusal(() => @quote.items("fn $name() -> Unit { () }").render())
    is Some(e) else {
    fail("an empty hole renders")
  }
  inspect(e, content="hole $name was given nothing")
}

///|
test "a fill for a hole the template lacks is refused" {
  guard refusal(() => @quote.expr("1").set("missing", @quote.int(1)).render())
    is Some(e) else {
    fail("an unused fill renders")
  }
  inspect(e, content="the template has no hole $missing")
}

///|
test "a type in an expression position is refused" {
  let t = @quote.ty("Int").render()
  guard refusal(() => @quote.expr("f($x)").set("x", t).render()) is Some(e) else {
    fail("a type fills an expression")
  }
  inspect(e, content="hole $x takes an expression")
}

///|
test "a template that is not MoonBit is refused with its position" {
  guard refusal(() => @quote.items("fn ( -> Unit").render())
    is Some(Template(..)) else {
    fail("a broken template renders")
  }
}

///|
test "a name that is not an identifier is refused" {
  guard refusal(() => @quote.ident("1st")) is Some(e) else {
    fail("1st is an identifier")
  }
  inspect(e, content="1st is not an identifier")
  guard refusal(() => @quote.ident("@pkg.ok")) is None else {
    fail("a qualified name is refused")
  }
}

///|
test "a declared function keeps its `declare`" {
  let code = @quote.items(
    "declare fn f(a : Int) -> Int raise\n\nfn g() -> Int { 1 }\n\ndeclare async fn T::h(self : T) -> Unit",
  ).render()
  let text = code.to_string()
  assert_true(text.contains("declare fn f(a : Int) -> Int raise"))
  assert_true(text.contains("declare async fn T::h(self : T) -> Unit"))
  assert_true(text.contains("\nfn g() -> Int {"))
  assert_eq(text.split("declare").count(), 3)
}

///|
test "a declared function keeps the comment above it" {
  let text = @quote.items("/// Adds.\ndeclare fn add(a : Int) -> Int")
    .render()
    .to_string()
  assert_true(text.contains("/// Adds.\ndeclare fn add(a : Int) -> Int"))
}

///|
test "a hole where a pattern stands takes a string or a name" {
  let strings = @quote.expr(
      (
        #|match name {
        #|  $first => 1
        #|  _ => 0
        #|}
      ),
    )
    .set("first", @quote.string("x"))
    .render()
  assert_eq(strings.to_string(), "match name {\n  \"x\" => 1\n  _ => 0\n}")
  let names = @quote.expr(
      (
        #|match shape {
        #|  $case => 1
        #|  _ => 0
        #|}
      ),
    )
    .set("case", @quote.ident("Empty"))
    .render()
  assert_eq(names.to_string(), "match shape {\n  Empty => 1\n  _ => 0\n}")
}

///|
test "a byte string says the same thing in any source encoding" {
  assert_eq(@quote.bytes("x").to_string(), "b\"x\"")
  assert_eq(
    @quote.bytes("坐标").to_string(),
    "b\"\\xe5\\x9d\\x90\\xe6\\xa0\\x87\"",
  )
  let code = @quote.expr("key.equal_to_bytes($want)")
    .set("want", @quote.bytes("max-retries"))
    .render()
  assert_eq(code.to_string(), "key.equal_to_bytes(b\"max-retries\")")
}

///|
test "a mutable local keeps its `mut` and its colon" {
  let text = @quote.items("fn f() -> Unit {\n  let mut x : Int = 1\n  x = 2\n}")
    .render()
    .to_string()
  assert_eq(text, "///|\nfn f() -> Unit {\n  let mut x : Int = 1\n  x = 2\n}\n")
}

///|
test "a list hole expands where a match's cases go" {
  let cases = ["Empty", "Circle"].map(name => {
    @quote.cases("$pattern => $value")
    .set("pattern", @quote.ident(name))
    .set("value", @quote.string(name))
    .render()
  })
  let code = @quote.expr(
      (
        #|match shape {
        #|  $cases* => ()
        #|}
      ),
    )
    .splice("cases", cases)
    .render()
  assert_eq(
    code.to_string(),
    "match shape {\n  Empty => \"Empty\"\n  Circle => \"Circle\"\n}",
  )
}

///|
test "a list hole expands where a record's fields go" {
  let fields = ["x", "y"].map(name => {
    @quote.fields("$label: $value")
    .set("label", @quote.ident(name))
    .set("value", @quote.string(name))
    .render()
  })
  let code = @quote.expr("$T::{ $fields* }")
    .set("T", @quote.ident("Point"))
    .splice("fields", fields)
    .render()
  assert_eq(code.to_string(), "Point::{ x: \"x\", y: \"y\" }")
}

///|
test "a list hole expands where a constructor's labelled arguments go" {
  let fields = ["name", "size"].mapi((i, name) => {
    @quote.fields("$label: $value")
    .set("label", @quote.ident(name))
    .set("value", @quote.ident("v\{i}"))
    .render()
  })
  let code = @quote.expr("$case($fields*)")
    .set("case", @quote.ident("Tagged"))
    .splice("fields", fields)
    .render()
  assert_eq(code.to_string(), "Tagged(name=v0, size=v1)")
}

///|
test "a hole where a constructor with arguments stands takes a name" {
  let code = @quote.expr("match shape {\n  $Case(v0) => 1\n  _ => 0\n}")
    .set("Case", @quote.ident("Circle"))
    .render()
  assert_eq(code.to_string(), "match shape {\n  Circle(v0) => 1\n  _ => 0\n}")
}

///|
test "a list hole among statements keeps the bindings it splices" {
  let lines = [
    @quote.expr("let mut x = 1").render(),
    @quote.expr("let y = x + 1").render(),
    @quote.expr("y").render(),
  ]
  let code = @quote.items("fn f() -> Int {\n  $lines*\n}")
    .splice("lines", lines)
    .render()
  assert_eq(
    code.to_string(),
    "///|\nfn f() -> Int {\n  let mut x = 1\n  let y = x + 1\n  y\n}\n",
  )
}

///|
test "an empty list leaves a record with no fields" {
  inspect(
    @quote.expr("Point::{ $fields* }").splice("fields", []).render(),
    content="Point::{  }",
  )
  inspect(
    @quote.expr("match shape {\n  $cases* => ()\n}")
    .splice("cases", [])
    .render(),
    content="match shape {\n  \n}",
  )
}

///|
test "a list hole where fields go refuses an expression" {
  let statement = @quote.expr("start()").render()
  guard refusal(() => {
      @quote.expr("Point::{ $fields* }").splice("fields", [statement]).render()
    })
    is Some(e) else {
    fail("an expression fills a field list")
  }
  assert_eq(e.to_string(), "hole $fields takes a list of record fields")
  guard refusal(() => {
      @quote.expr("match shape {\n  $cases* => ()\n}")
      .splice("cases", [statement])
      .render()
    })
    is Some(e) else {
    fail("an expression fills a case list")
  }
  assert_eq(e.to_string(), "hole $cases takes a list of match cases")
}

///|
test "a case hole written without the unit after the arrow is refused" {
  guard refusal(() => {
      @quote.expr("match shape {\n  $cases* => 1\n}")
      .splice("cases", [@quote.cases("_ => 0").render()])
      .render()
    })
    is Some(e) else {
    fail("a case hole with a body renders")
  }
  assert_true(e.to_string().contains("$cases* => ()"))
}

///|
test "a byte array is an expression and a pattern" {
  inspect(@quote.byte_array("na"), content="[0x6e, 0x61]")
  inspect(
    @quote.byte_array("坐标"),
    content="[0xe5, 0x9d, 0x90, 0xe6, 0xa0, 0x87]",
  )
  inspect(@quote.byte_array(""), content="[]")
  let cases = ["na", "id"].map(name => {
    @quote.cases("$bytes => $text")
    .set("bytes", @quote.byte_array(name))
    .set("text", @quote.string(name))
    .render()
  })
  let matched = @quote.expr("match key {\n  $cases* => ()\n}")
    .splice("cases", cases)
    .render()
  assert_eq(
    matched.to_string(),
    "match key {\n  [0x6e, 0x61] => \"na\"\n  [0x69, 0x64] => \"id\"\n}",
  )
}

///|
test "a pattern hole takes an array of literals and nothing else" {
  guard refusal(() => {
      @quote.expr("match key {\n  $pattern => 1\n}")
      .set("pattern", @quote.expr("[x, 1]").render())
      .render()
    })
    is Some(e) else {
    fail("a pattern with a binder in it fills a pattern hole")
  }
  assert_true(e.to_string().contains("$pattern takes a name"))
}

///|
test "a hole that stands in an annotation's payload is refused, not left in" {
  let annotated = @quote.items(
      "#demo.get(\"$path\", summary=$summary)\nfn f() -> Unit { () }",
    )
    .set("path", @quote.string("/users"))
    .set("summary", @quote.string("one"))
  guard refusal(() => annotated.render()) is Some(e) else {
    fail("a hole in an annotation's payload renders")
  }
  assert_eq(
    e.to_string(),
    "hole $path stands where a fill cannot go: an annotation's payload and a comment are kept as written",
  )
  guard e is Leftover(hole="path") else { fail("the refusal names the hole") }
}

///|
test "a hole that stands in a comment is refused" {
  guard refusal(() => {
      @quote.items("/// $what\nfn f() -> Unit { () }")
      .set("what", @quote.string("a function"))
      .render()
    })
    is Some(e) else {
    fail("a hole in a comment renders")
  }
  assert_eq(e.to_string().contains("$what stands where a fill cannot go"), true)
}

///|
test "pat template formats and splices structured match patterns" {
  let pat = @quote.pat("Some(($a, $b))")
    .set("a", @quote.ident("head"))
    .set("b", @quote.ident("tail"))
    .render()
  assert_eq(pat.to_string(), "Some((head, tail))")
  let arm = @quote.cases("$pattern => $out")
    .set("pattern", pat)
    .set("out", @quote.ident("head"))
    .render()
  assert_eq(arm.to_string(), "Some((head, tail)) => head")
  let expr = @quote.expr("match item {\n  $cases* => ()\n}")
    .splice("cases", [arm, @quote.cases("None => 0").render()])
    .render()
  assert_eq(
    expr.to_string(),
    "match item {\n  Some((head, tail)) => head\n  None => 0\n}",
  )
}

///|
test "int64, uint, uint64, double and char literal constructors render valid literals" {
  assert_eq(@quote.int64(-99L).to_string(), "-99L")
  assert_eq(@quote.uint(42U).to_string(), "42U")
  assert_eq(@quote.uint64(1024UL).to_string(), "1024UL")
  assert_eq(@quote.double(3.5).to_string(), "3.5")
  assert_eq(@quote.double(2.0).to_string(), "2.0")
  assert_eq(@quote.char('z').to_string(), "'z'")
  assert_eq(@quote.char('\n').to_string(), "'\\n'")
  let code = @quote.expr("($a, $b, $c, $d, $e)")
    .set("a", @quote.int64(7L))
    .set("b", @quote.uint(8U))
    .set("c", @quote.uint64(9UL))
    .set("d", @quote.double(1.25))
    .set("e", @quote.char('\''))
    .render()
  assert_eq(code.to_string(), "(7L, 8U, 9UL, 1.25, '\\'')")
}

///|
test "generic parameter list [$T*] splices across struct, fn, impl and type arguments" {
  let params = [@quote.ident("A"), @quote.ident("B")]
  let decl = @quote.items("pub struct Pair[$T*] {\n  items : ($T*)\n}")
    .splice("T", params)
    .render()
  assert_true(decl.to_string().contains("pub struct Pair[A, B]"))
  assert_true(decl.to_string().contains("items : (A, B)"))
  let fn_code = @quote.items(
      "pub fn[$T* : Show] show_pair(p : Pair[$T*]) -> Unit {\n  ignore(p)\n}",
    )
    .splice("T", params)
    .render()
  let fn_text = fn_code.to_string()
  assert_true(fn_text.contains("pub fn[A :"))
  assert_true(fn_text.contains("B :"))
  assert_true(fn_text.contains("show_pair(p : Pair[A, B])"))
  let impl_code = @quote.items(
      "pub impl[$T* : Show] Show for Pair[$T*] with fn output(self, logger) {\n  ignore((self, logger))\n}",
    )
    .splice("T", params)
    .render()
  let impl_text = impl_code.to_string()
  assert_true(impl_text.contains("pub impl[A :"))
  assert_true(impl_text.contains("B :"))
  assert_true(impl_text.contains("Show for Pair[A, B]"))
}

///|
test "match guard splices support single condition and variadic $guards* conjunctions" {
  let single = @quote.cases("Some(v) if $cond => v")
    .set("cond", @quote.expr("v > 0").render())
    .render()
  assert_eq(single.to_string(), "Some(v) if v > 0 => v")
  let conj = @quote.cases("Some(v) if $guards* => v")
    .splice("guards", [
      @quote.expr("v > 0").render(),
      @quote.expr("v < 100").render(),
    ])
    .render()
  assert_eq(conj.to_string(), "Some(v) if v > 0 && v < 100 => v")
  let empty = @quote.cases("Some(v) if $guards* => v")
    .splice("guards", [])
    .render()
  assert_eq(empty.to_string(), "Some(v) => v")
}

///|
test "let mut with explicit type annotation round-trips cleanly with mut and type intact" {
  let code = @quote.items(
    "fn counter() -> Int32 {\n  let mut count : Int32 = 0\n  count = count + 1\n  count\n}",
  ).render()
  let text = code.to_string()
  assert_true(text.contains("let mut count : Int32 = 0"))
  let stripped = text.split("\n").filter(l => l != "///|").collect().join("\n")
  let reparsed = @quote.items(stripped).render().to_string()
  assert_eq(reparsed, text)
}
