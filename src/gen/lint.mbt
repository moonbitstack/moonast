///|
/// One static analysis finding emitted by a `LintRule`.
#derive(Eq, Debug)
pub(all) struct LintFinding {
  rule : String
  file : String
  name : String
  message : String
}

///|
pub extend LintFinding with Eq::{equal, not_equal}

///|
pub extend LintFinding with Debug::{to_repr}

///|
pub impl Show for LintFinding with fn output(self, logger) {
  logger.write_string(
    "[\{self.rule}] \{self.file}: \{self.name}: \{self.message}",
  )
}

///|
pub extend LintFinding with Show::{to_string, output}

///|
/// Open static AST lint contract: implement `check` to inspect parsed
/// declarations and report findings without mutating user source.
pub(open) trait LintRule {
  fn name(Self) -> String
  fn check(Self, ArrayView[Decl]) -> Array[LintFinding]
}

///|
/// Run every lint rule in `rules` over `decls` and collect findings in order.
pub fn run_lints(
  rules : ArrayView[&LintRule],
  decls : ArrayView[Decl],
) -> Array[LintFinding] {
  let out : Array[LintFinding] = []
  for rule in rules {
    for finding in rule.check(decls) {
      out.push(finding)
    }
  }
  out
}

///|
/// Generate a compile-time aspect wrapper function (`#aspect.wrap`) around a
/// `Decl::Func`, invoking optional `before` and `after` hook statements while
/// preserving parameter passing, `async`, visibility, return type and `raise`.
pub fn wrap_aspect(
  decl : Decl,
  wrapper_name : String,
  before? : @quote.Code,
  after? : @quote.Code,
) -> @quote.Code raise {
  guard decl is Func(owner~, name~, params~, returns~, is_async~, public~, ..) else {
    fail("wrap_aspect requires a function declaration")
  }
  let target = match owner {
    Some(o) => "\{o}::\{name}"
    None => name
  }
  let declared_params : Array[String] = []
  let passed_args : Array[String] = []
  for p in params {
    guard p.declared() is Some(d) && p.passed() is Some(a) else {
      fail("wrap_aspect requires named, typed parameters on \{target}")
    }
    declared_params.push(d)
    passed_args.push(a)
  }
  let vis = if public { "pub " } else { "" }
  let async_kw = if is_async { "async " } else { "" }
  let ret_ty = returns.unwrap_or("Unit")
  let raises = decl.raises()
  let raise_suffix = if raises == "" { "" } else { " " + raises }
  let stmts : Array[@quote.Code] = []
  if before is Some(b) {
    stmts.push(b)
  }
  let args_text = passed_args.join(", ")
  let params_text = declared_params.join(", ")
  let call_line = "let __aspect_res = \{target}(\{args_text})"
  stmts.push(@quote.expr(call_line).render())
  if after is Some(a) {
    stmts.push(a)
  }
  stmts.push(@quote.expr("__aspect_res").render())
  let sig = "\{vis}\{async_kw}fn $wrap(\{params_text}) -> \{ret_ty}\{raise_suffix} {\n  $body*\n}"
  @quote.items(sig)
  .set("wrap", @quote.ident(wrapper_name))
  .splice("body", stmts)
  .render()
}
