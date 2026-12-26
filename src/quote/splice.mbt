///|
/// Replaces placeholders with what their holes were given, at the node where each
/// one stands. A visitor cannot raise, so a fill that does not fit its position is
/// recorded and reported once the walk is over.
priv struct Splicer {
  ones : Map[String, (String, Body)]
  manys : Map[String, (String, Array[Body])]
  misfits : Array[Refused]
}

///|
fn Splicer::misfit(self : Splicer, hole : String, expected : String) -> Unit {
  self.misfits.push(Misfit(hole~, expected~))
}

///|
fn long_ident(name : String) -> @syntax.LongIdent {
  match name.find(".") {
    Some(i) if name.has_prefix("@") =>
      Dot(pkg=name[1:i].to_owned(), id=name[i + 1:].to_owned())
    _ => Ident(name~)
  }
}

///|
/// A name that is only ever a name: a binder, a label, a field, a qualified path.
fn Splicer::rename(self : Splicer, name : String) -> String? {
  guard self.ones.get(name) is Some((hole, body)) else { return None }
  match body {
    Name(n) if !n.has_prefix("@") => Some(n)
    _ => {
      self.misfit(hole, "a plain name")
      None
    }
  }
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_Expr_Ident(self, id~, loc~) {
  // A list hole that is a block's only statement: the parser gives the block as
  // that one expression, so no sequence is there to expand it into.
  if id.name is Ident(name~) && self.manys.contains(name) {
    let all = self
      .expand(@list.singleton(@syntax.Expr::Ident(id~, loc~)))
      .to_array()
    return chain(all[:], Unit(loc~, faked=false))
  }
  if id.name is Ident(name~) && self.ones.get(name) is Some((hole, body)) {
    match body {
      Expr(w) => return expr_of(w)
      Name(n) => return Ident(id={ name: long_ident(n), loc: id.loc, }, loc~)
      Text(t) => return Constant(c=String(escape(t)), loc~)
      _ => self.misfit(hole, "an expression")
    }
  }
  @syntax.MapVisitor::visit_Expr_Ident(@syntax.MapVisitorBase(self), id~, loc~)
}

///|
/// A hole where a constructor stands, in an expression or in a pattern: the name
/// of the constructor the fill gives. A constructor is written upper case, and so
/// is the hole, which is what lets a pattern with arguments take one.
impl @syntax.MapVisitor for Splicer with fn visit_Constructor(self, constr) {
  match self.ones.get(constr.name.name) {
    Some((_, Name(n))) if !n.has_prefix("@") =>
      { ..constr, name: { ..constr.name, name: n, }, }
    Some((hole, _)) => {
      self.misfit(hole, "a constructor name")
      constr
    }
    None =>
      @syntax.MapVisitor::visit_Constructor(
        @syntax.MapVisitorBase(self),
        constr,
      )
  }
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_Expr_Constr(
  self,
  constr~,
  loc~,
) {
  if self.ones.get(constr.name.name) is Some((hole, body)) {
    match body {
      Expr(w) => return expr_of(w)
      Name(n) if !n.has_prefix("@") =>
        return Constr(
          constr={ ..constr, name: { ..constr.name, name: n, }, },
          loc~,
        )
      _ => self.misfit(hole, "a constructor or an expression")
    }
  }
  @syntax.MapVisitor::visit_Expr_Constr(
    @syntax.MapVisitorBase(self),
    constr~,
    loc~,
  )
}

///|
/// Expand `$T*` type-argument list holes inside generic type applications or
/// tuple types, e.g. `Pair[$T*]` or `($T*)`.
fn Splicer::expand_types(
  self : Splicer,
  tys : @list.List[@syntax.Type],
) -> @list.List[@syntax.Type] {
  let out = []
  for t in tys {
    match t {
      Name(constr_id={ id: Ident(name~), loc: cid_loc, }, tys=Empty, loc~) if self.manys.get(
          name,
        )
        is Some((hole, bodies)) =>
        for body in bodies {
          match body {
            Type(w) => out.push(type_of(w))
            Name(n) =>
              out.push(
                @syntax.Type::Name(
                  constr_id={ id: long_ident(n), loc: cid_loc, },
                  tys=@list.List([]),
                  loc~,
                ),
              )
            _ => self.misfit(hole, "types")
          }
        }
      _ => out.push(t)
    }
  }
  @list.List(out)
}

///|
/// Expand `$T*` holes inside generic type declaration parameter lists, e.g.
/// `struct Box[$T*]`.
fn Splicer::expand_type_decl_binders(
  self : Splicer,
  params : @list.List[@syntax.TypeDeclBinder],
) -> @list.List[@syntax.TypeDeclBinder] {
  let out = []
  for p in params {
    match p.name {
      Some(name) if self.manys.get(name) is Some((hole, bodies)) =>
        for body in bodies {
          match body {
            Name(n) if !n.has_prefix("@") =>
              out.push(@syntax.TypeDeclBinder::{ name: Some(n), loc: p.loc, })
            Type(w) =>
              match type_of(w) {
                Name(constr_id={ id: Ident(name=n), .. }, tys=Empty, ..) =>
                  out.push(@syntax.TypeDeclBinder::{
                    name: Some(n),
                    loc: p.loc,
                  })
                _ => self.misfit(hole, "generic type parameter names")
              }
            _ => self.misfit(hole, "generic type parameter names")
          }
        }
      _ => out.push(p)
    }
  }
  @list.List(out)
}

///|
/// Expand `$T*` holes inside function/impl quantifier lists, e.g.
/// `fn[$T*] id(...)` or `impl[$T* : Show] Show for Box[$T*]`.
fn Splicer::expand_type_var_binders(
  self : Splicer,
  params : @list.List[@syntax.TypeVarBinder],
) -> @list.List[@syntax.TypeVarBinder] {
  let out = []
  for p in params {
    match self.manys.get(p.name) {
      Some((hole, bodies)) =>
        for body in bodies {
          match body {
            Name(n) if !n.has_prefix("@") =>
              out.push(@syntax.TypeVarBinder::{ ..p, name: n, })
            Type(w) =>
              match type_of(w) {
                Name(constr_id={ id: Ident(name=n), .. }, tys=Empty, ..) =>
                  out.push(@syntax.TypeVarBinder::{ ..p, name: n, })
                _ => self.misfit(hole, "generic type parameter names")
              }
            _ => self.misfit(hole, "generic type parameter names")
          }
        }
      None => out.push(p)
    }
  }
  @list.List(out)
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_Type_Name(
  self,
  constr_id~,
  tys~,
  loc~,
) {
  let tys = self.expand_types(tys)
  if constr_id.id is Ident(name~) && tys.is_empty() && self.manys.contains(name) {
    let expanded = self
      .expand_types(@list.singleton(@syntax.Type::Name(constr_id~, tys~, loc~)))
      .to_array()
    return match expanded.length() {
      0 =>
        Name(
          constr_id={ id: Ident(name="Unit"), loc: constr_id.loc, },
          tys=@list.List([]),
          loc~,
        )
      1 => expanded[0]
      _ => Tuple(tys=@list.List(expanded), loc~)
    }
  }
  if constr_id.id is Ident(name~) && self.ones.get(name) is Some((hole, body)) {
    match body {
      Type(w) => return type_of(w)
      Name(n) => {
        let tys = tys.map(t => @syntax.MapVisitor::visit_Type(self, t))
        return Name(constr_id={ ..constr_id, id: long_ident(n), }, tys~, loc~)
      }
      _ => self.misfit(hole, "a type")
    }
  }
  @syntax.MapVisitor::visit_Type_Name(
    @syntax.MapVisitorBase(self),
    constr_id~,
    tys~,
    loc~,
  )
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_Type_Tuple(self, tys~, loc~) {
  @syntax.MapVisitor::visit_Type_Tuple(
    @syntax.MapVisitorBase(self),
    tys=self.expand_types(tys),
    loc~,
  )
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_TypeDecl(self, decl) {
  let params = self.expand_type_decl_binders(decl.params)
  @syntax.MapVisitor::visit_TypeDecl(@syntax.MapVisitorBase(self), {
    ..decl,
    params,
  })
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_TypeDeclBinder(self, binder) {
  match binder.name {
    Some(name) =>
      match self.rename(name) {
        Some(n) => { ..binder, name: Some(n), }
        None => binder
      }
    None => binder
  }
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_TypeVarBinder(self, binder) {
  let binder = match self.rename(binder.name) {
    Some(name) => { ..binder, name, }
    None => binder
  }
  @syntax.MapVisitor::visit_TypeVarBinder(@syntax.MapVisitorBase(self), binder)
}

///|
/// A fill for a pattern hole that is an array of literals, `[0x6e, 0x61]`: the
/// array literal an expression position takes is the array pattern a pattern
/// position takes, element for element. A byte array is how a key is matched
/// without a string, and it is the only array a pattern hole takes; a pattern
/// with a binder or a spread in it is not a constant, so it is not this.
fn constant_array(expr : @syntax.Expr) -> @syntax.Pattern? {
  guard expr is Array(exprs~, is_iter=false, ..) else { return None }
  let pats = []
  for one in exprs {
    guard one is Constant(c~, ..) else { return None }
    pats.push(@syntax.ArrayPattern::Pattern(Constant(c~, loc=one.loc())))
  }
  Some(@syntax.Pattern::Array(pats=Closed(@list.List(pats)), loc=expr.loc()))
}

///|
/// A hole where a pattern stands takes a name or a string: `$case => ...` with a
/// name stands for a constructor, a binding or another pattern, with a string it
/// matches that text, and with an array of literals it matches the elements. A
/// match the generator writes arm by arm needs all three.
impl @syntax.MapVisitor for Splicer with fn visit_Pattern_Var(self, binder) {
  if self.ones.get(binder.name) is Some((hole, body)) {
    match body {
      Name(n) => return Var({ ..binder, name: n, })
      Text(t) => return Constant(c=String(escape(t)), loc=binder.loc)
      Pat(w) => return pat_of(w)
      Expr(w) =>
        match expr_of(w) {
          Constant(c~, ..) => return Constant(c~, loc=binder.loc)
          array =>
            match constant_array(array) {
              Some(pattern) => return pattern
              None =>
                self.misfit(
                  hole, "a name, a string, a literal, a pattern, or an array of literals in a pattern",
                )
            }
        }
      _ =>
        self.misfit(
          hole, "a name, a string, a literal, a pattern, or an array of literals in a pattern",
        )
    }
  }
  Var(@syntax.MapVisitor::visit_Binder(self, binder))
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_Binder(self, binder) {
  match self.rename(binder.name) {
    Some(name) => { ..binder, name, }
    None => binder
  }
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_Label(self, label) {
  match self.rename(label.name) {
    Some(name) => { ..label, name, }
    None => label
  }
}

///|
impl @syntax.MapVisitor for Splicer with fn visit_LongIdent_Ident(self, name~) {
  match self.ones.get(name) {
    Some((_, Name(n))) => long_ident(n)
    Some((hole, _)) => {
      self.misfit(hole, "a name")
      Ident(name~)
    }
    None => Ident(name~)
  }
}

///|
/// `@pkg.$name`: the hole is the name inside a package.
impl @syntax.MapVisitor for Splicer with fn visit_LongIdent_Dot(self, pkg~, id~) {
  match self.ones.get(id) {
    Some((_, Name(n))) if !n.has_prefix("@") => Dot(pkg~, id=n)
    Some((hole, _)) => {
      self.misfit(hole, "a plain name after a package")
      Dot(pkg~, id~)
    }
    None => Dot(pkg~, id~)
  }
}

///|
/// A hole inside a string literal is text: a name goes in as written, a string as
/// its escaped content.
impl @syntax.MapVisitor for Splicer with fn visit_Constant(self, c) {
  guard c is String(text) else { return c }
  let mut out = text
  for name, fill in self.ones {
    guard out.contains(name) else { continue }
    let (hole, body) = fill
    match body {
      Name(n) => out = out.replace_all(old=name, new=n)
      Text(t) => out = out.replace_all(old=name, new=escape(t))
      _ => self.misfit(hole, "a name or a string inside a string literal")
    }
  }
  String(out)
}
