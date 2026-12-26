// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "heal_let_mut restores dropped mut and type annotation on printed output" {
  let degraded =
    #|///|
    #|fn f() -> Int32 {
    #|  let count = 0
    #|  let mut flag = false
    #|  count = count + 1
    #|  count
    #|}
  let bindings : Array[(String, String?)] = [
    ("count", Some("Int32")),
    ("flag", Some("Bool")),
  ]
  let healed = heal_let_mut(degraded, bindings)
  assert_true(healed.contains("  let mut count : Int32 = 0"))
  assert_true(healed.contains("  let mut flag : Bool = false"))
}

///|
test "heal_let_mut restores mut when colon annotation already survived" {
  let degraded = "fn g() -> Unit {\n  let total : Int64 = 0L\n  total = 1L\n}"
  let healed = heal_let_mut(degraded, [("total", Some("Int64"))])
  assert_true(healed.contains("  let mut total : Int64 = 0L"))
}
