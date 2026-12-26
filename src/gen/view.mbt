///|
/// One method signature inside a `trait` declaration.
pub(all) struct TraitMethod {
  name : String
  params : Array[Param]
  returns : String?
  has_default : Bool
}

///|
/// Non-breaking structured reflection view of a `trait` declaration read off
/// `Decl::Other` without modifying `Decl`'s enum constructors.
pub(all) struct TraitView {
  name : String
  supers : Array[String]
  methods : Array[TraitMethod]
  public : Bool
  open : Bool
  attrs : @list.List[@attribute.Attribute]
  file : String
}

///|
/// Non-breaking structured reflection view of an `impl` declaration read off
/// `Decl::Other` without modifying `Decl`'s enum constructors.
pub(all) struct ImplView {
  trait_name : String?
  self_ty : String
  method_name : String?
  params : Array[Param]
  returns : String?
  public : Bool
  attrs : @list.List[@attribute.Attribute]
  file : String
}

///|
/// First-class structured reflection view of a `suberror` declaration read off
/// `Decl::Other`, carrying its payload cases, visibility, doc comment and span.
pub(all) struct SuberrorView {
  name : String
  cases : Array[Case]
  public : Bool
  open : Bool
  all : Bool
  doc : String
  span : DeclSpan
  attrs : @list.List[@attribute.Attribute]
  file : String
}

///|
/// First-class structured reflection view of a `typealias` / `type T = Target`
/// declaration read off `Decl::Other`.
pub(all) struct TypeAliasView {
  name : String
  params : Array[String]
  target : String
  public : Bool
  doc : String
  span : DeclSpan
  attrs : @list.List[@attribute.Attribute]
  file : String
}

///|
/// First-class structured reflection view of a top-level `const` or `let`
/// binding declaration read off `Decl::Other`.
pub(all) struct ConstView {
  name : String
  ty : String?
  is_constant : Bool
  public : Bool
  doc : String
  span : DeclSpan
  attrs : @list.List[@attribute.Attribute]
  file : String
}

///|
fn render_type(ty : @syntax.Type) -> String {
  match ty {
    Any(..) => "_"
    Name(constr_id~, tys~, ..) => {
      let base = long_name(constr_id.id)
      if tys.is_empty() {
        base
      } else {
        base + "[" + tys.iter().map(render_type).collect().join(", ") + "]"
      }
    }
    Option(ty~, ..) => render_type(ty) + "?"
    Tuple(tys~, ..) =>
      "(" + tys.iter().map(render_type).collect().join(", ") + ")"
    Object(constr_id) => "&" + long_name(constr_id.id)
    Arrow(args~, res~, is_async~, ..) => {
      let prefix = if is_async is Some(_) { "async " } else { "" }
      prefix +
      "(" +
      args.iter().map(render_type).collect().join(", ") +
      ") -> " +
      render_type(res)
    }
  }
}

///|
fn param_ast(p : @syntax.Parameter) -> Param {
  let ty = (t : @syntax.Type?) => t.map(render_type)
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
fn case_ast(constr : @syntax.ConstrDecl) -> Case {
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
              ty: render_type(ty),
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
/// Project a `Decl` into a `TraitView` when its underlying AST is a `TopTrait`.
pub fn Decl::as_trait(self : Decl) -> TraitView? {
  match self.raw() {
    TopTrait(decl) => {
      let open = match decl.vis {
        Pub(attr=Some("open"), ..) => true
        _ => false
      }
      let supers = decl.supers.iter().map(s => long_name(s.trait_)).collect()
      let methods = decl.methods
        .iter()
        .map(m => {
          name: m.name.name,
          params: m.params.iter().map(param_ast).collect(),
          returns: m.return_type.map(render_type),
          has_default: m.has_default is Some(_),
        })
        .collect()
      Some({
        name: decl.name.name,
        supers,
        methods,
        public: visible(decl.vis),
        open,
        attrs: decl.attrs,
        file: self.file(),
      })
    }
    _ => None
  }
}

///|
/// Project a `Decl` into an `ImplView` when its underlying AST is a `TopImpl`
/// or `TopImplRelation`.
pub fn Decl::as_impl(self : Decl) -> ImplView? {
  match self.raw() {
    TopImpl(self_ty~, trait_~, method_name~, params~, ret_ty~, vis~, attrs~, ..) =>
      Some({
        trait_name: Some(long_name(trait_.name)),
        self_ty: self_ty.map(render_type).unwrap_or(""),
        method_name: Some(method_name.name),
        params: params.iter().map(param_ast).collect(),
        returns: ret_ty.map(render_type),
        public: visible(vis),
        attrs,
        file: self.file(),
      })
    TopImplRelation(self_ty~, trait_~, vis~, attrs~, ..) =>
      Some({
        trait_name: Some(long_name(trait_.name)),
        self_ty: render_type(self_ty),
        method_name: None,
        params: [],
        returns: None,
        public: visible(vis),
        attrs,
        file: self.file(),
      })
    _ => None
  }
}

///|
/// Project a `Decl` into a `SuberrorView` when its underlying AST is a
/// `suberror` type definition.
pub fn Decl::as_suberror(self : Decl) -> SuberrorView? {
  match self.raw() {
    TopTypeDef(decl) =>
      match decl.components {
        Error(exc) => {
          let cases = match exc {
            NoPayload => []
            EnumPayload(constrs) => constrs.iter().map(case_ast).collect()
          }
          let open = decl.type_vis is Pub(attr=Some("open"), ..)
          let all = decl.type_vis is Pub(attr=Some("all"), ..)
          Some({
            name: decl.tycon,
            cases,
            public: visible(decl.type_vis),
            open,
            all,
            doc: doc_text(decl.doc),
            span: self.span(),
            attrs: decl.attrs,
            file: self.file(),
          })
        }
        _ => None
      }
    _ => None
  }
}

///|
/// Project a `Decl` into a `TypeAliasView` when its underlying AST is a type
/// alias definition.
pub fn Decl::as_type_alias(self : Decl) -> TypeAliasView? {
  match self.raw() {
    TopTypeDef(decl) =>
      match decl.components {
        Alias(target) =>
          Some({
            name: decl.tycon,
            params: decl.params.iter().filter_map(p => p.name).collect(),
            target: render_type(target),
            public: visible(decl.type_vis),
            doc: doc_text(decl.doc),
            span: self.span(),
            attrs: decl.attrs,
            file: self.file(),
          })
        _ => None
      }
    _ => None
  }
}

///|
/// Project a `Decl` into a `ConstView` when its underlying AST is a top-level
/// `const` or `let` binding.
pub fn Decl::as_const(self : Decl) -> ConstView? {
  match self.raw() {
    TopLetDef(binder~, ty~, vis~, is_constant~, attrs~, doc~, ..) =>
      Some({
        name: binder.name,
        ty: ty.map(render_type),
        is_constant,
        public: visible(vis),
        doc: doc_text(doc),
        span: self.span(),
        attrs,
        file: self.file(),
      })
    _ => None
  }
}

///|
/// Extract every `TraitView` from `decls`, in source order.
pub fn read_traits(decls : ArrayView[Decl]) -> Array[TraitView] {
  let out : Array[TraitView] = []
  for d in decls {
    if d.as_trait() is Some(tv) {
      out.push(tv)
    }
  }
  out
}

///|
/// Extract every `ImplView` from `decls`, in source order.
pub fn read_impls(decls : ArrayView[Decl]) -> Array[ImplView] {
  let out : Array[ImplView] = []
  for d in decls {
    if d.as_impl() is Some(iv) {
      out.push(iv)
    }
  }
  out
}

///|
/// Extract every `SuberrorView` from `decls`, in source order.
pub fn read_suberrors(decls : ArrayView[Decl]) -> Array[SuberrorView] {
  let out : Array[SuberrorView] = []
  for d in decls {
    if d.as_suberror() is Some(sv) {
      out.push(sv)
    }
  }
  out
}

///|
/// Extract every `TypeAliasView` from `decls`, in source order.
pub fn read_type_aliases(decls : ArrayView[Decl]) -> Array[TypeAliasView] {
  let out : Array[TypeAliasView] = []
  for d in decls {
    if d.as_type_alias() is Some(tav) {
      out.push(tav)
    }
  }
  out
}

///|
/// Extract every `ConstView` from `decls`, in source order.
pub fn read_consts(decls : ArrayView[Decl]) -> Array[ConstView] {
  let out : Array[ConstView] = []
  for d in decls {
    if d.as_const() is Some(cv) {
      out.push(cv)
    }
  }
  out
}
