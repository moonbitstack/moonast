// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pure immutable AST rewriter over official `@syntax` nodes (`Impl`, `Expr`,
/// `Pattern`, `Type`). Implement only the hooks you want to transform and call
/// `fold_impl_children` / `fold_expr_children` / `fold_pat_children` /
/// `fold_type_children` to recursively rewrite children. An empty `impl` is the
/// exact identity transform.
pub(open) trait Folder {
  /// Rewrite a top-level declaration (`@syntax.Impl`).
  fn fold_impl(Self, @syntax.Impl) -> @syntax.Impl = _
  /// Rewrite an expression (`@syntax.Expr`).
  fn fold_expr(Self, @syntax.Expr) -> @syntax.Expr = _
  /// Rewrite a pattern (`@syntax.Pattern`).
  fn fold_pat(Self, @syntax.Pattern) -> @syntax.Pattern = _
  /// Rewrite a type annotation (`@syntax.Type`).
  fn fold_type(Self, @syntax.Type) -> @syntax.Type = _
}

///|
impl Folder with fn fold_impl(self, node) {
  fold_impl_children(self, node)
}

///|
impl Folder with fn fold_expr(self, node) {
  fold_expr_children(self, node)
}

///|
impl Folder with fn fold_pat(self, node) {
  fold_pat_children(self, node)
}

///|
impl Folder with fn fold_type(self, node) {
  fold_type_children(self, node)
}

///|
priv struct FoldBridge[F] {
  folder : F
}

///|
impl[F : Folder] @syntax.MapVisitor for FoldBridge[F] with fn visit_Impl(
  self,
  node,
) {
  self.folder.fold_impl(node)
}

///|
impl[F : Folder] @syntax.MapVisitor for FoldBridge[F] with fn visit_Expr(
  self,
  node,
) {
  self.folder.fold_expr(node)
}

///|
impl[F : Folder] @syntax.MapVisitor for FoldBridge[F] with fn visit_Pattern(
  self,
  node,
) {
  self.folder.fold_pat(node)
}

///|
impl[F : Folder] @syntax.MapVisitor for FoldBridge[F] with fn visit_Type(
  self,
  node,
) {
  self.folder.fold_type(node)
}

///|
impl[F : Folder] @syntax.MapVisitor for FoldBridge[F] with fn visit_MultilineStringElem_Interp(
  self,
  elems,
) {
  Interp(
    elems.map(el => {
      match el {
        Expr(expr~, loc~) => Expr(expr=self.folder.fold_expr(expr), loc~)
        Literal(..) | Source(_) => el
      }
    }),
  )
}

///|
/// Rewrite every top-level declaration in `impls` in order.
pub fn[F : Folder] fold_all(
  folder : F,
  impls : @list.List[@syntax.Impl],
) -> @list.List[@syntax.Impl] {
  impls.map(i => folder.fold_impl(i))
}

///|
/// Pure recursive rewrite of all children of a top-level `@syntax.Impl`.
pub fn[F : Folder] fold_impl_children(
  f : F,
  node : @syntax.Impl,
) -> @syntax.Impl {
  let bridge : FoldBridge[F] = { folder: f, }
  @syntax.MapVisitor::visit_Impl(@syntax.MapVisitorBase(bridge), node)
}

///|
/// Pure recursive rewrite of all children of a `@syntax.Expr`.
pub fn[F : Folder] fold_expr_children(
  f : F,
  node : @syntax.Expr,
) -> @syntax.Expr {
  let bridge : FoldBridge[F] = { folder: f, }
  @syntax.MapVisitor::visit_Expr(@syntax.MapVisitorBase(bridge), node)
}

///|
/// Pure recursive rewrite of all children of a `@syntax.Pattern`.
pub fn[F : Folder] fold_pat_children(
  f : F,
  node : @syntax.Pattern,
) -> @syntax.Pattern {
  let bridge : FoldBridge[F] = { folder: f, }
  @syntax.MapVisitor::visit_Pattern(@syntax.MapVisitorBase(bridge), node)
}

///|
/// Pure recursive rewrite of all children of a `@syntax.Type`.
pub fn[F : Folder] fold_type_children(
  f : F,
  node : @syntax.Type,
) -> @syntax.Type {
  let bridge : FoldBridge[F] = { folder: f, }
  @syntax.MapVisitor::visit_Type(@syntax.MapVisitorBase(bridge), node)
}
