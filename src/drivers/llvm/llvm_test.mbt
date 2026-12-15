// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "inkwell-style LlvmContext/Module/Builder and from_moonir bridge" {
  let ctx = @llvm.LlvmContext::create()
  let m = ctx.create_module("demo")
  let f = m.add_function("inc", [I32], I32)
  let b = ctx.create_builder(f)
  let c1 = b.build_const_i32(1)
  let sum = b.build_int_add(f.param(0), c1)
  let _ = b.build_ret(Some(sum))
  @test.assert_eq(m.verify(), true)
  let ll = m.print_to_string()
  @test.assert_eq(ll.contains("define i32 @inc("), true)

  let raw = @ir.Module::new("raw")
  raw.add_function(f)
  let bridged = ctx.from_moonir(raw)
  @test.assert_eq(bridged.verify(), true)
}
