---
name: moonast
description: "Write a MoonBit code generator for annotations: read the declarations of a file, bind #lib.name(k=v) arguments to typed parameters, and build the generated code from templates. Use for a derive macro, an annotation processor, or any code generated from annotated MoonBit source."
---

# moonast

`moon add moonbitstack/moonast`, then import what the generator uses. A generator
needs three of them: the declarations, the annotations on them, and the code to write.

```text
import {
  "moonbitstack/moonast/attr",
  "moonbitstack/moonast/gen",
  "moonbitstack/moonast/quote",
}
```

## Write a generator

A generator is a type with two methods: the name that goes in the header of every
file it writes, and the code those files hold. `generate` sees every declaration of
every input at once, so one call can answer per declaration or gather them into
one table.

```mbt
struct Getters {}

impl @gen.Generator for Getters with fn name(_) {
  "getters"
}

impl @gen.Generator for Getters with fn generate(_, decls) {
  let out = []
  for decl in decls {
    guard decl is Struct(name~, fields~, attrs~, ..) else { continue }
    guard @attr.find(attrs, "demo.getters") is Some(_) else { continue }
    for field in fields {
      let source =
        #|fn $T::$field(self : $T) -> $Ty {
        #|  self.$field
        #|}
      out.push(
        @quote.items(source)
        .set("T", @quote.ident(name))
        .set("field", @quote.ident(field.name))
        .set("Ty", @quote.ty(field.ty).render())
        .render(),
      )
    }
  }
  @quote.join(out)
}
```

A template is real MoonBit with `$holes`; `render` gives a `Code`, and the printer
lays it out. Do not align the template by hand — the layout is the printer's.

## Read the annotation's arguments

Bind the annotation against a spec, then read the parameters by name. A missing,
unknown, mistyped or repeated argument is refused with the annotation's line and
column instead of producing code.

```mbt
let source =
  #|#demo.getters(skip=token)
  #|pub struct User {
  #|  id : Int
  #|  token : String
  #|}
guard @gen.read("models.mbt", source) is [decl] else { abort("one declaration") }
guard @attr.find(decl.attrs(), "demo.getters") is Some(annotation) else {
  abort("the struct is annotated")
}
let skip = @attr
  .Spec::new("demo.getters")
  .many("skip", Ident)
  .bind(annotation)
  .strs("skip")
assert_eq(skip.join(", "), "token")
```

## Read what a type is

`Decl::shape` is the body of a type: `Empty`, `Tuple`, `Record` or `Cases`. A
variant's payload is the first three, so one `match` covers structs and enums.

```mbt
let source =
  #|pub struct Rgb(Int, Int, Int)
  #|
  #|pub enum Shape {
  #|  Empty
  #|  Circle(Double)
  #|}
let shapes = @gen.read("shapes.mbt", source).map(decl => {
  match decl.shape() {
    Some(Tuple(arity~)) => "\{decl.name()} takes \{arity}"
    Some(Cases(cases~)) => "\{decl.name()} has \{cases.length()} cases"
    _ => "nothing to write"
  }
})
assert_eq(shapes.join("; "), "Rgb takes 3; Shape has 2 cases")
```

## Build a match or a record

A list that varies with the type — the cases of a match, the fields of a record or
of a constructor — is a list hole. Each item is a template of its own, and the
template around them has the hole where the list goes.

```mbt
let arms = ["Empty", "Circle"].map(name => {
  @quote.cases("$pattern => $text")
  .set("pattern", @quote.ident(name))
  .set("text", @quote.string(name))
  .render()
})
let matched = @quote
  .expr("match shape {\n  $arms* => ()\n}")
  .splice("arms", arms)
  .render()
assert_eq(
  matched.to_string(),
  "match shape {\n  Empty => \"Empty\"\n  Circle => \"Circle\"\n}",
)

let rows = ["x", "y"].map(name => {
  @quote.fields("$label: $value")
  .set("label", @quote.ident(name))
  .set("value", @quote.string(name))
  .render()
})
let built = @quote
  .expr("Point::{ $rows* }")
  .splice("rows", rows)
  .render()
assert_eq(built.to_string(), "Point::{ x: \"x\", y: \"y\" }")
```

## Match bytes, and refuse a hole you cannot fill

`byte_array` writes bytes as an array of hex, which is a pattern where a pattern goes — a key
matched byte by byte needs no string:

```mbt
let arms = ["na", "id"].map(name => {
  @quote.cases("$bytes => $text")
  .set("bytes", @quote.byte_array(name))
  .set("text", @quote.string(name))
  .render()
})
let matched = @quote
  .expr("match key {\n  $arms* => ()}")
  .splice("arms", arms)
  .render()
assert_eq(
  matched.to_string(),
  "match key {\n  [0x6e, 0x61] => \"na\"\n  [0x69, 0x64] => \"id\"\n}",
)
```

An annotation's payload and a comment are kept as written, so a hole written in one cannot be
filled; `render` refuses with `hole $path stands where a fill cannot go` instead of writing the
placeholder into the generated file. Build such a payload by writing the text yourself — a
template cannot put a `Code` inside `#lib.name(...)`.

## Ship it as a binary

The `main` of a generator binary is one call: `@cli.run(Getters::{ }, @env.args()[1:])`
in an `async fn main`, with `moonbitlang/async` imported. A project that uses it
writes one rule in its `moon.mod` and one line in the `moon.pkg` of the package
whose declarations it reads:

```text
rule(name: "getters", command: "moonx <module>@<version> -C \"$mod_dir\" \"$input\" -o \"$output\"")
dev_build(rule: "getters", input: "models.mbt", output: "getters.g.mbt")
formatter(ignore: [ "getters.g.mbt" ])
```

Add `--check` to the command and the rule only reports a stale output instead of
writing it; line endings are compared after being unified, so a checkout that
turned them into CRLF does not fail.

## Rules that catch people out

- A hole's case is grammar, not style: `$T` where a type or a constructor goes,
  `$name` where a value or a binder goes. That is why a constructor with arguments
  takes `$Case(v0)` and not `$case(v0)`: a pattern written lower case is a binder.
- A case is never written without a body, so the hole a case list goes in is
  written as one case, `$arms* => ()`, and the `()` goes with it.
- A hole that stands alone between braces reads as a record, `{ $x* }`, because a
  lone name in a record is a punned field. A statement list needs a statement
  beside it, or a function body, which is a block already.
- Hand `bind` the file so its refusal names it:
  `.bind(annotation, file=decl.file())`. The message is `file:line:column: what`.
- `bind` stops at the first bad argument. For a tool that reports a whole file at once, pass
  `all=true`: the refusal is then a `Several` whose `errors` are every problem in order, one line
  each when printed.
- The annotation grammar has strings, `true`/`false`, names, nested calls and arrays.
  No numbers; a generic type is written as a string, `response="Array[User]"`, and a
  keyword cannot be a label. A list is a repeated key, `tags="a", tags="b"`, an array,
  `tags=["a", "b"]`, whose elements are read in the parameter's kind, or bare arguments,
  `#demo.derive(A, B)`, which needs `positional=true`.
- A payload written `@pkg.name` reads as `pkg.name`: what the parser gives back keeps the
  qualifier alone, so pass a name whose `@` matters as a string.
- An annotation whose payload the parser cannot read has no name, so `find` passes
  over it. Ask `@attr.malformed(attrs, "demo")` first and report what it finds.
- `Decl` keeps a type as the source text that wrote it, which is what a template
  splices. Use `Field::optional` for "is this type `Option`" rather than looking at
  that text: `T?` and `Option[T]` are the same type.
- A generator may only add code. Everything it writes calls interfaces that already
  exist, so a project can use the annotation and the hand-written form side by side.

## Root facade, typed value parsers, `visit`, `derive`, and `#aspect.wrap`

Import `moonbitstack/moonast` directly for a zero-I/O, zero-`async` four-target facade
covering `attr`, `quote`, `gen`, `visit`, and `derive` (leaving `moonast/cli` isolated to
generator executables):

```mbt
let reg_src =
  #|#reg.field(offset="0x10")
  #|pub struct Ctrl {
  #|  enable : Bool
  #|}
let reg_decls = @moonast.read("reg.mbt", reg_src)
guard @moonast.find(reg_decls[0].attrs(), "reg.field") is Some(reg_attr) else {
  abort("annotated")
}
let reg_args = @moonast.Spec::new("reg.field")
  .required("offset", Str)
  .bind(reg_attr, file="reg.mbt")
assert_eq(reg_args.int64("offset"), Some(16L))
let offset_fn = @moonast.items("pub fn ctrl_offset() -> Int64 { $off }")
  .set("off", @moonast.int64(16L))
  .render()
@moonast.verify_generated_syntax(offset_fn)
assert_true(offset_fn.to_string().contains("16L"))
```

- Parse numbers, lists, and type ASTs stored in attribute strings with `Args::int`,
  `Args::int64` (`0x`, `0b`, `0o`, `_`, negative), `Args::double`, `Args::list`, and
  `Args::type_expr` — refusals report the exact offending column inside the string.
- Traverse or immutably rewrite official `@syntax` ASTs with `@visit.Visitor` and
  `@visit.Folder`.
- Build `#derive` generators with `@derive.DeriveInput`, `@derive.Deriver`,
  `@derive.impl_header_with_bounds`, `@derive.map_fields`, `@derive.fold_fields`,
  `@derive.match_variants`, `@derive.AttrDeriveGenerator` (`#ast.attr`), and
  `@derive.KnobDeriveGenerator` (`#knob.config`).
- Stack compile-time zero-closure aspect wrappers with `#aspect.wrap(around="...", order="...")`
  via `@gen.AspectGenerator` or `@gen.wrap_onion`, validate output syntax before writing via
  `@gen.verify_generated_syntax`, map generated lines back via `@gen.OriginMap`, and run
  incremental or multi-file `--out-dir` generation with `@cli.run_with` and `@cli.DigestCache`.
