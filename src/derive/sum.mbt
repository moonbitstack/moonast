// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Return the `(payload_name, binder_name)` bindings introduced when
/// destructuring `case_` with `variant_pattern`. For `Empty`, returns `[]`; for
/// `Tuple(arity)`, returns `[("0", "v0"), ...]`; for `Record(fields)`, returns
/// `[(field.name, "v0"), ...]`.
pub fn variant_bindings(
  case_ : @gen.Case,
  bind_prefix~ : String = "v",
) -> Array[(String, String)] {
  match case_.payload {
    Empty | Cases(_) => []
    Tuple(arity~) => Array::makei(arity, i => ("\{i}", "\{bind_prefix}\{i}"))
    Record(fields~) => fields.mapi((i, f) => (f.name, "\{bind_prefix}\{i}"))
  }
}

///|
/// Synthesize a structured match pattern for an enum variant `case_`:
/// `Empty` -> `Name`, `Tuple(2)` -> `Name(v0, v1)`,
/// `Record([a, b])` -> `Name(a=v0, b=v1)`.
pub fn variant_pattern(
  case_ : @gen.Case,
  bind_prefix~ : String = "v",
) -> @quote.Code raise {
  let source = match case_.payload {
    Empty | Cases(_) => case_.name
    Tuple(arity~) => {
      let binds = tuple_binds(arity, prefix=bind_prefix).join(", ")
      "\{case_.name}(\{binds})"
    }
    Record(fields~) => {
      let binds = fields
        .mapi((i, f) => "\{f.name}=\{bind_prefix}\{i}")
        .join(", ")
      "\{case_.name}(\{binds})"
    }
  }
  @quote.pat(source).render()
}

///|
/// Build a complete `match <subject> { ... }` expression over every variant in
/// `cases`, invoking `arm(case_, index)` to produce each arm's body expression
/// (with bindings matching `variant_pattern` / `variant_bindings`).
pub fn match_variants(
  subject : String,
  cases : ArrayView[@gen.Case],
  arm : (@gen.Case, Int32) -> @quote.Code raise,
  bind_prefix~ : String = "v",
) -> @quote.Code raise {
  let case_codes : Array[@quote.Code] = []
  for idx, c in cases {
    let pat = variant_pattern(c, bind_prefix~)
    let body = arm(c, idx)
    case_codes.push(
      @quote.cases("$pat => $body").set("pat", pat).set("body", body).render(),
    )
  }
  @quote.expr("match $subj {\n  $cases* => ()\n}")
  .set("subj", @quote.ident(subject))
  .splice("cases", case_codes)
  .render()
}
