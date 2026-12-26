///|
/// Why a generator run stopped.
#derive(Debug)
pub(all) suberror Refused {
  /// The command line is not `[-C <dir>] <inputs...> -o <output> [--check]`.
  Usage(msg~ : String)
  /// `--check` found the output out of date with its inputs.
  Stale(output~ : String)
  /// The generator refused what it read, in its own words.
  Generator(msg~ : String)
}

///|
pub extend Refused with Debug::{to_repr}

///|
pub impl Show for Refused with fn output(self, logger) {
  let text = match self {
    Usage(msg~) => "\{msg}; usage: [-C <dir>] <inputs...> -o <output> [--check]"
    Stale(output~) =>
      "\{output} is out of date with its inputs; run the generator again"
    Generator(msg~) => msg
  }
  logger.write_string(text)
}

///|
pub extend Refused with Show::{to_string, output}

///|
priv struct Plan {
  inputs : Array[String]
  output : String
  check : Bool?
  multi_file : Bool?
  use_cache : Bool?
  verify_syntax : Bool?
}

///|
/// `path` against `dir` unless it is already absolute. A dev_build rule runs the
/// generator from elsewhere (`moon -C`), so it passes the module directory as
/// `-C "$mod_dir"` and the paths moon gives it stay relative to that.
fn resolve(dir : String?, path : String) -> String {
  let absolute = path.has_prefix("/") ||
    path.has_prefix("\\") ||
    (path.length() > 1 && path.get_char(1) is Some(':'))
  match dir {
    Some(d) if !absolute => d + "/" + path
    _ => path
  }
}

///|
fn stem_of(path : String) -> String {
  let base = match path.rev_find("/") {
    Some(i) => path[i + 1:].to_owned()
    None =>
      match path.rev_find("\\") {
        Some(i) => path[i + 1:].to_owned()
        None => path
      }
  }
  match base.rev_find(".") {
    Some(dot) if dot > 0 => base[:dot].to_owned()
    _ => base
  }
}

///|
fn plan(args : ArrayView[String]) -> Plan raise Refused {
  let inputs = []
  let mut output = None
  let mut check : Bool? = None
  let mut multi_file : Bool? = None
  let mut use_cache : Bool? = None
  let mut verify_syntax : Bool? = None
  let mut dir = None
  let mut i = 0
  while i < args.length() {
    match args[i] {
      "-o" => {
        guard args.get(i + 1) is Some(path) else {
          raise Usage(msg="-o needs a path")
        }
        guard output is None else { raise Usage(msg="-o is given twice") }
        output = Some(path)
        i = i + 2
        continue
      }
      "--out-dir" => {
        guard args.get(i + 1) is Some(path) else {
          raise Usage(msg="--out-dir needs a directory")
        }
        guard output is None else { raise Usage(msg="-o is given twice") }
        output = Some(path)
        multi_file = Some(true)
        i = i + 2
        continue
      }
      "-C" => {
        guard args.get(i + 1) is Some(path) else {
          raise Usage(msg="-C needs a directory")
        }
        dir = Some(path)
        i = i + 2
        continue
      }
      "--check" => check = Some(true)
      "--no-cache" => use_cache = Some(false)
      "--no-verify" => verify_syntax = Some(false)
      arg if arg.has_prefix("-") => raise Usage(msg="there is no option \{arg}")
      arg => inputs.push(arg)
    }
    i = i + 1
  }
  guard output is Some(output) else { raise Usage(msg="-o is required") }
  guard inputs.length() > 0 else { raise Usage(msg="no input files") }
  {
    inputs: inputs.map(p => resolve(dir, p)),
    output: resolve(dir, output),
    check,
    multi_file,
    use_cache,
    verify_syntax,
  }
}

///|
/// What a generator said with `fail`, without the place in the generator's own source that `fail`
/// puts in front of it. The sentence already names the place in the user's.
fn sentence(msg : String) -> String {
  let mark = "FAILED: "
  match msg.find(mark) {
    Some(at) => msg[at + mark.length():].to_owned()
    None => msg
  }
}

///|
async fn emit_one(
  generator : &@gen.Generator,
  sources : Array[(String, String)],
  out_path : String,
  cfg : GenConfig,
  cache : DigestCache,
) -> Unit {
  let in_digest = inputs_digest(generator.name(), sources[:])
  let rendered = @gen.render(generator, sources) catch {
    Failure(msg) => raise Generator(msg=sentence(msg))
    e => raise e
  }
  if cfg.verify_syntax {
    @gen.verify_generated_source(rendered, file=out_path) catch {
      e => raise Generator(msg=e.to_string())
    }
  }
  let exists = @fs.exists(out_path)
  let existing = if exists {
    Some(@fs.read_file(out_path).text())
  } else {
    None
  }
  if cfg.check {
    let current = existing.unwrap_or("")
    // A checkout that turned line feeds into CRLF has not changed the code.
    guard normalize_lf(current) == normalize_lf(rendered) else {
      raise Stale(output=out_path)
    }
  } else if cfg.use_cache && !cache.should_write(out_path, existing, rendered) {
    cache.record(out_path, in_digest, content_digest(rendered))
  } else {
    @fs.write_file(out_path, rendered)
    cache.record(out_path, in_digest, content_digest(rendered))
  }
}

///|
/// Run `generator` with explicit `@moonknob.Merge` configuration (`GenConfig` +
/// flat overrides), optional `DigestCache` and multi-file directory output mode.
pub async fn run_with(
  generator : &@gen.Generator,
  args : ArrayView[String],
  config? : GenConfig,
  check? : Bool,
  verify_syntax? : Bool,
  use_cache? : Bool,
  multi_file? : Bool,
  suffix? : String,
  cache? : DigestCache,
) -> Unit {
  let plan = plan(args)
  let base_cfg = resolve_config(
    config?,
    check?,
    verify_syntax?,
    use_cache?,
    multi_file?,
    suffix?,
  )
  let cfg = resolve_config(
    base=base_cfg,
    check?=plan.check,
    verify_syntax?=plan.verify_syntax,
    use_cache?=plan.use_cache,
    multi_file?=plan.multi_file,
  )
  let active_cache = cache.unwrap_or(DigestCache::new())
  let sources = []
  for path in plan.inputs {
    sources.push((path, @fs.read_file(path).text()))
  }
  if cfg.multi_file {
    if !cfg.check && !@fs.exists(plan.output) {
      @fs.mkdir(plan.output, permission=0o755, recursive=true, allow_exist=true)
    }
    for pair in sources {
      let (path, source) = pair
      let out_path = plan.output + "/" + stem_of(path) + cfg.suffix
      emit_one(generator, [(path, source)], out_path, cfg, active_cache)
    }
  } else {
    emit_one(generator, sources, plan.output, cfg, active_cache)
  }
}

///|
/// Run `generator` the way a dev_build rule calls it: read every input, render
/// them, and write the output; with `--check`, only compare and refuse when the
/// output is stale. `args` are the arguments after the program name; `-C <dir>`
/// makes relative paths relative to `dir`.
pub async fn run(generator : &@gen.Generator, args : ArrayView[String]) -> Unit {
  run_with(generator, args)
}
