// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Map each field of a record struct (together with its 0-based index) into a
/// generated `@quote.Code` fragment, preserving source field order.
pub fn map_fields(
  fields : ArrayView[@gen.Field],
  f : (@gen.Field, Int32) -> @quote.Code raise,
) -> Array[@quote.Code] raise {
  let out : Array[@quote.Code] = []
  for idx, field in fields {
    out.push(f(field, idx))
  }
  out
}

///|
/// Left-fold a struct's fields from an initial `@quote.Code` accumulator using
/// `step(acc, field, index)`, useful for deriving `Eq`, `Hash`, `Compare` or
/// validation chains.
pub fn fold_fields(
  fields : ArrayView[@gen.Field],
  init : @quote.Code,
  step : (@quote.Code, @gen.Field, Int32) -> @quote.Code raise,
) -> @quote.Code raise {
  let mut acc = init
  for idx, field in fields {
    acc = step(acc, field, idx)
  }
  acc
}

///|
/// Synthesize a typed record construction expression
/// `TypeName::{ field1: expr1, field2: expr2 }` (or `{ field1: expr1 }` when
/// `type_name` is empty) from `(field_name, value_code)` pairs.
pub fn record_literal(
  type_name : String,
  entries : Array[(String, @quote.Code)],
) -> @quote.Code raise {
  let field_codes : Array[@quote.Code] = []
  for pair in entries {
    let (label, value) = pair
    field_codes.push(
      @quote.fields("$label: $value")
      .set("label", @quote.ident(label))
      .set("value", value)
      .render(),
    )
  }
  if type_name == "" {
    @quote.expr("{ $fields* }").splice("fields", field_codes).render()
  } else {
    @quote.expr("$T::{ $fields* }")
    .set("T", @quote.ident(type_name))
    .splice("fields", field_codes)
    .render()
  }
}

///|
/// Generate positional destructuring binder names `["v0", "v1", ...]` for a
/// tuple struct or tuple variant of length `arity`.
pub fn tuple_binds(arity : Int32, prefix~ : String = "v") -> Array[String] {
  Array::makei(arity, i => "\{prefix}\{i}")
}
