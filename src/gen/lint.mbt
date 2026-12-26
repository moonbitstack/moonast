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
  /// Short, stable rule identifier included in each `LintFinding`.
  fn name(Self) -> String
  /// Inspect `decls` and return any static analysis findings.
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
