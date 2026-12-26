// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Read-only recursive visitor over official `@syntax` AST nodes (`Impl`,
/// `Expr`, `Pattern`, `Type`). Implement only the hooks you care about and call
/// `walk_impl` / `walk_expr` / `walk_pat` / `walk_type` to continue descending
/// into children.
pub(open) trait Visitor {
  /// Visit a top-level declaration (`@syntax.Impl`).
  fn visit_impl(Self, @syntax.Impl) -> Unit = _
  /// Visit an expression (`@syntax.Expr`).
  fn visit_expr(Self, @syntax.Expr) -> Unit = _
  /// Visit a pattern (`@syntax.Pattern`).
  fn visit_pat(Self, @syntax.Pattern) -> Unit = _
  /// Visit a type annotation (`@syntax.Type`).
  fn visit_type(Self, @syntax.Type) -> Unit = _
}

///|
impl Visitor with fn visit_impl(self, node) {
  walk_impl(self, node)
}

///|
impl Visitor with fn visit_expr(self, node) {
  walk_expr(self, node)
}

///|
impl Visitor with fn visit_pat(self, node) {
  walk_pat(self, node)
}

///|
impl Visitor with fn visit_type(self, node) {
  walk_type(self, node)
}

///|
priv struct VisitBridge[V] {
  visitor : V
}

///|
impl[V : Visitor] @syntax.IterVisitor for VisitBridge[V] with fn visit_Impl(
  self,
  node,
) {
  self.visitor.visit_impl(node)
}

///|
impl[V : Visitor] @syntax.IterVisitor for VisitBridge[V] with fn visit_Expr(
  self,
  node,
) {
  self.visitor.visit_expr(node)
}

///|
impl[V : Visitor] @syntax.IterVisitor for VisitBridge[V] with fn visit_Pattern(
  self,
  node,
) {
  self.visitor.visit_pat(node)
}

///|
impl[V : Visitor] @syntax.IterVisitor for VisitBridge[V] with fn visit_Type(
  self,
  node,
) {
  self.visitor.visit_type(node)
}

///|
impl[V : Visitor] @syntax.IterVisitor for VisitBridge[V] with fn visit_Parameter_Labelled(
  self,
  binder~,
  ty~,
) {
  ignore(binder)
  if ty is Some(t) {
    self.visitor.visit_type(t)
  }
}

///|
impl[V : Visitor] @syntax.IterVisitor for VisitBridge[V] with fn visit_MultilineStringElem_Interp(
  self,
  elems,
) {
  for e in elems {
    if e is Expr(expr~, ..) {
      self.visitor.visit_expr(expr)
    }
  }
}

///|
/// Visit every top-level declaration in `impls` in order.
pub fn[V : Visitor] visit_all(
  visitor : V,
  impls : @list.List[@syntax.Impl],
) -> Unit {
  for item in impls {
    visitor.visit_impl(item)
  }
}

///|
/// Default recursive descent over all child nodes of a top-level `@syntax.Impl`.
pub fn[V : Visitor] walk_impl(v : V, node : @syntax.Impl) -> Unit {
  let bridge : VisitBridge[V] = { visitor: v, }
  @syntax.IterVisitor::visit_Impl(@syntax.IterVisitor::base(bridge), node)
}

///|
/// Default recursive descent over all child nodes of a `@syntax.Expr`.
pub fn[V : Visitor] walk_expr(v : V, node : @syntax.Expr) -> Unit {
  let bridge : VisitBridge[V] = { visitor: v, }
  @syntax.IterVisitor::visit_Expr(@syntax.IterVisitor::base(bridge), node)
}

///|
/// Default recursive descent over all child nodes of a `@syntax.Pattern`.
pub fn[V : Visitor] walk_pat(v : V, node : @syntax.Pattern) -> Unit {
  let bridge : VisitBridge[V] = { visitor: v, }
  @syntax.IterVisitor::visit_Pattern(@syntax.IterVisitor::base(bridge), node)
}

///|
/// Default recursive descent over all child nodes of a `@syntax.Type`.
pub fn[V : Visitor] walk_type(v : V, node : @syntax.Type) -> Unit {
  let bridge : VisitBridge[V] = { visitor: v, }
  @syntax.IterVisitor::visit_Type(@syntax.IterVisitor::base(bridge), node)
}
