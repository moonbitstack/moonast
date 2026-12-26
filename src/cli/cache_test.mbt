// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "GenConfig merges across Preset < Config < Flat via moonknob" {
  let preset = @cli.gen_config()
  assert_eq(preset.check, false)
  assert_eq(preset.verify_syntax, true)
  assert_eq(preset.use_cache, true)
  let rec = @cli.gen_config(check=true, use_cache=false)
  let settled = @cli.resolve_config(
    config=rec,
    use_cache=true,
    suffix=".gen.mbt",
  )
  assert_eq(settled.check, true)
  assert_eq(settled.use_cache, true)
  assert_eq(settled.suffix, ".gen.mbt")
}

///|
test "DigestCache normalizes CRLF and skips writes on identical content" {
  assert_eq(@cli.content_digest("a\nb\n"), @cli.content_digest("a\r\nb\r\n"))
  let cache = @cli.DigestCache::new()
  assert_eq(cache.should_write("a.g.mbt", None, "fn f() -> Unit {}\n"), true)
  assert_eq(
    cache.should_write(
      "a.g.mbt",
      Some("fn f() -> Unit {}\r\n"),
      "fn f() -> Unit {}\n",
    ),
    false,
  )
  assert_eq(
    cache.should_write(
      "a.g.mbt",
      Some("fn f() -> Unit {}\n"),
      "fn g() -> Unit {}\n",
    ),
    true,
  )
}

///|
async test "incremental digest cache skips disk write and preserves mtime on unchanged rerun" {
  let dir = @fs.tmpdir(prefix="moonast-cli-cache")
  defer @fs.rmdir(dir, recursive=true)
  let input = dir + "/models.mbt"
  let output = dir + "/names.g.mbt"
  @fs.write_file(input, "struct Alpha {\n  x : Int\n}\n")
  let cache = @cli.DigestCache::new()
  @cli.run_with(Names::{ }, [input, "-o", output], cache~)
  let mtime1 = @fs.mtime(output)
  assert_eq(cache.len(), 1)
  @cli.run_with(Names::{ }, [input, "-o", output], cache~)
  let mtime2 = @fs.mtime(output)
  assert_eq(mtime1, mtime2)
}

///|
async test "multi-file directory output mode emits one .g.mbt per input and supports --check" {
  let dir = @fs.tmpdir(prefix="moonast-cli-multi")
  defer @fs.rmdir(dir, recursive=true)
  let a = dir + "/alpha.mbt"
  let b = dir + "/beta.mbt"
  let out_dir = dir + "/gen"
  @fs.write_file(a, "struct A {\n  x : Int\n}\n")
  @fs.write_file(b, "struct B {\n  y : Int\n}\n")
  @cli.run(Names::{ }, [a, b, "--out-dir", out_dir])
  assert_true(
    @fs.read_file(out_dir + "/alpha.g.mbt").text().contains("[\"A\"]"),
  )
  assert_true(@fs.read_file(out_dir + "/beta.g.mbt").text().contains("[\"B\"]"))
  @cli.run(Names::{ }, [a, b, "--out-dir", out_dir, "--check"])
  @fs.write_file(out_dir + "/beta.g.mbt", "// drifted\n")
  let stale = try
    @cli.run(Names::{ }, [a, b, "--out-dir", out_dir, "--check"])
  catch {
    e => Some(e)
  } noraise {
    _ => None
  }
  guard stale is Some(@cli.Stale(..)) else {
    fail("expected Stale in multi-file --check")
  }
}
