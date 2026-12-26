///|
/// A parameter as a wrapper's signature declares it: `a : Int`, `a~ : Int`, `a? : Int`. A parameter
/// with a default comes out optional, since the default itself stays with the function being
/// wrapped. `None` when it has no name or no type, so there is nothing to pass along.
///
/// ```mbt check
/// test {
///   guard @gen.read(
///       "m.mbt", "fn f(a : Int, b~ : String, c~ : Bool = true) -> Unit {}",
///     )
///     is [Func(params~, ..)] else {
///     abort("a function")
///   }
///   inspect(
///     params.map(p => p.declared().unwrap_or("")).join(", "),
///     content="a : Int, b~ : String, c? : Bool",
///   )
///   inspect(
///     params.map(p => p.passed().unwrap_or("")).join(", "),
///     content="a, b~, c?",
///   )
/// }
/// ```
pub fn Param::declared(self : Param) -> String? {
  guard self.name is Some(name) && self.ty is Some(ty) else { return None }
  Some(
    match self.pass {
      Positional => "\{name} : \{ty}"
      Labelled => "\{name}~ : \{ty}"
      Optional | Defaulted => "\{name}? : \{ty}"
    },
  )
}

///|
/// A parameter as a wrapper passes it on: `a`, `a~`, `a?`. `None` when it has no name.
pub fn Param::passed(self : Param) -> String? {
  guard self.name is Some(name) else { return None }
  Some(
    match self.pass {
      Positional => name
      Labelled => "\{name}~"
      Optional | Defaulted => "\{name}?"
    },
  )
}

///|
/// What a function says after its return type, as source: empty, `raise`, `raise E` or `raise? E`,
/// so a wrapper can say the same. A type with arguments cannot be an error type, so the name is all
/// there is to print. Empty for anything that is not a function.
///
/// ```mbt check
/// test {
///   guard @gen.read("m.mbt", "fn f() -> Unit raise @a.Bad {}") is [decl] else {
///     abort("a function")
///   }
///   inspect(decl.raises(), content="raise @a.Bad")
/// }
/// ```
pub fn Decl::raises(self : Decl) -> String {
  let named = (ty : @syntax.Type) => {
    match ty {
      Name(constr_id~, ..) => long_name(constr_id.id)
      _ => "Error"
    }
  }
  match self.raw() {
    TopFuncDef(fun_decl~, ..) =>
      match fun_decl.error_type {
        NoErrorType | Noraise(..) => ""
        DefaultErrorType(..) => "raise"
        ErrorType(ty~) => "raise \{named(ty)}"
        MaybeError(ty~) => "raise? \{named(ty)}"
      }
    _ => ""
  }
}

///|
/// The full generic parameters and trait bounds of a declaration, e.g.
/// `[{ name: "T", bounds: ["Show", "Hash"] }]` for `fn[T : Show + Hash] ...`.
pub fn Decl::type_params(self : Decl) -> Array[TypeParam] {
  let from_tvb = (list : @list.List[@syntax.TypeVarBinder]) => {
    list
    .iter()
    .map(b => {
      name: b.name,
      bounds: b.constraints.iter().map(c => long_name(c.trait_)).collect(),
    })
    .collect()
  }
  match self.raw() {
    TopFuncDef(fun_decl~, ..) => from_tvb(fun_decl.quantifiers)
    TopTypeDef(decl) =>
      decl.params
      .iter()
      .filter_map(p => p.name.map(name => { name, bounds: [], }))
      .collect()
    TopImpl(quantifiers~, method_quantifiers~, ..) => {
      let out = from_tvb(quantifiers)
      for item in from_tvb(method_quantifiers) {
        out.push(item)
      }
      out
    }
    TopImplRelation(quantifiers~, ..) | TopView(quantifiers~, ..) =>
      from_tvb(quantifiers)
    _ => []
  }
}

///|
/// Exact source span of this declaration (`line`, `column`, `start`, `end`).
pub fn Decl::span(self : Decl) -> DeclSpan {
  let loc = self.raw().loc()
  {
    line: loc.start.lnum,
    column: loc.start.column(),
    start: loc.start.cnum,
    end: loc.end.cnum,
  }
}

///|
/// Cleaned `///` doc comment attached to this declaration, joined with `\n`,
/// or empty string when undocumented.
pub fn Decl::doc(self : Decl) -> String {
  match self.raw() {
    TopTypeDef(decl) => doc_text(decl.doc)
    TopFuncDef(fun_decl~, ..) => doc_text(fun_decl.doc)
    TopTrait(decl) => doc_text(decl.doc)
    TopLetDef(doc~, ..)
    | TopImpl(doc~, ..)
    | TopImplRelation(doc~, ..)
    | TopTest(doc~, ..)
    | TopView(doc~, ..)
    | TopUsing(doc~, ..)
    | TopExtend(doc~, ..)
    | TopImport(doc~, ..) => doc_text(doc)
    TopExpr(..) => ""
  }
}

///|
/// Source spans for each field of a record struct declaration, in source order.
pub fn Decl::field_spans(self : Decl) -> Array[(String, DeclSpan)] {
  match self.raw() {
    TopTypeDef(decl) =>
      match decl.components {
        Record(fields~, ..) =>
          fields
          .iter()
          .map(f => {
            let loc = f.loc
            (
              f.name.label,
              {
                line: loc.start.lnum,
                column: loc.start.column(),
                start: loc.start.cnum,
                end: loc.end.cnum,
              },
            )
          })
          .collect()
        _ => []
      }
    _ => []
  }
}

///|
/// Cleaned `///` doc comments for each field of a record struct declaration,
/// keyed by field name.
pub fn Decl::field_docs(self : Decl) -> Map[String, String] {
  let out : Map[String, String] = Map([])
  match self.raw() {
    TopTypeDef(decl) =>
      match decl.components {
        Record(fields~, ..) =>
          for f in fields {
            let text = doc_text(f.doc)
            if text != "" {
              out[f.name.label] = text
            }
          }
        _ => ()
      }
    _ => ()
  }
  out
}

///|
fn visible(vis : @syntax.Visibility) -> Bool {
  vis is Pub(..)
}

///|
fn is_option(ty : @syntax.Type) -> Bool {
  match ty {
    Option(..) => true
    Name(constr_id={ id: Ident(name="Option"), .. }, tys~, ..) =>
      tys.length() == 1
    _ => false
  }
}

///|
fn text(source : String, t : @syntax.Type) -> String {
  let loc = t.loc()
  let start = loc.start.cnum
  let end = loc.end.cnum
  guard 0 <= start && start <= end && end <= source.length() else { return "" }
  source[start:end].to_owned()
}

///|
fn doc_text(doc : @syntax.DocString) -> String {
  let lines : Array[String] = []
  for raw in doc.content {
    let trimmed = raw.trim_start(chars=" ").to_owned()
    lines.push(trimmed)
  }
  lines.join("\n").trim().to_owned()
}

///|
fn long_name(id : @syntax.LongIdent) -> String {
  match id {
    Ident(name~) => name
    Dot(pkg~, id~) => "@" + pkg + "." + id
  }
}

///|
fn attrs_of(impl_ : @syntax.Impl) -> @list.List[@attribute.Attribute] {
  match impl_ {
    TopLetDef(attrs~, ..)
    | TopTest(attrs~, ..)
    | TopImpl(attrs~, ..)
    | TopView(attrs~, ..)
    | TopImplRelation(attrs~, ..)
    | TopExtend(attrs~, ..)
    | TopUsing(attrs~, ..) => attrs
    TopTrait(decl) => decl.attrs
    TopExpr(..) | TopImport(..) | TopTypeDef(_) | TopFuncDef(..) =>
      @list.List([])
  }
}

///|
fn case(source : String, constr : @syntax.ConstrDecl) -> Case {
  let payload = match constr.args {
    None => Empty
    Some(args) if args.is_empty() => Empty
    Some(args) => {
      let named = args.iter().any(p => p.label is Some(_))
      guard named else {
        return {
          name: constr.name.name,
          payload: Tuple(arity=args.length()),
          attrs: constr.attrs,
        }
      }
      Record(
        fields=args
          .iter()
          .filter_map(p => p.label.map(label => (label.name, p.ty)))
          .map(pair => {
            let (name, ty) = pair
            {
              name,
              ty: text(source, ty),
              mutable: false,
              optional: is_option(ty),
              attrs: @list.List([]),
            }
          })
          .collect(),
      )
    }
  }
  { name: constr.name.name, payload, attrs: constr.attrs, }
}

///|
fn param(source : String, p : @syntax.Parameter) -> Param {
  let ty = (t : @syntax.Type?) => t.map(t => text(source, t))
  match p {
    DiscardPositional(ty=t, ..) => { name: None, ty: ty(t), pass: Positional, }
    Positional(binder~, ty=t) =>
      { name: Some(binder.name), ty: ty(t), pass: Positional, }
    Labelled(binder~, ty=t) =>
      { name: Some(binder.name), ty: ty(t), pass: Labelled, }
    Optional(binder~, ty=t, ..) =>
      { name: Some(binder.name), ty: ty(t), pass: Defaulted, }
    QuestionOptional(binder~, ty=t) =>
      { name: Some(binder.name), ty: ty(t), pass: Optional, }
  }
}

///|
fn view(source : String, file : String, impl_ : @syntax.Impl) -> Decl {
  match impl_ {
    TopTypeDef(decl) =>
      match decl.components {
        Record(fields~, ..) => {
          let fields = fields
            .iter()
            .map(f => {
              name: f.name.label,
              ty: text(source, f.ty),
              mutable: f.mut_,
              optional: is_option(f.ty),
              attrs: f.attrs,
            })
            .collect()
          Struct(
            name=decl.tycon,
            fields~,
            attrs=decl.attrs,
            public=visible(decl.type_vis),
            file~,
            raw=impl_,
          )
        }
        Variant(constrs) =>
          Enum(
            name=decl.tycon,
            constructors=constrs.iter().map(c => c.name.name).collect(),
            cases=constrs.iter().map(c => case(source, c)).collect(),
            attrs=decl.attrs,
            public=visible(decl.type_vis),
            file~,
            raw=impl_,
          )
        _ => Other(file~, attrs=decl.attrs, raw=impl_)
      }
    TopFuncDef(fun_decl~, ..) =>
      Func(
        owner=fun_decl.type_name.map(t => long_name(t.name)),
        name=fun_decl.name.name,
        params=match fun_decl.decl_params {
          Some(params) => params.iter().map(p => param(source, p)).collect()
          None => []
        },
        returns=fun_decl.return_type.map(t => text(source, t)),
        is_async=fun_decl.is_async is Some(_),
        attrs=fun_decl.attrs,
        public=visible(fun_decl.vis),
        file~,
        raw=impl_,
      )
    _ => Other(file~, attrs=attrs_of(impl_), raw=impl_)
  }
}
