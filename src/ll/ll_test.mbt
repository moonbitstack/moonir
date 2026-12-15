// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "emit_llvm_ir and validate_llvm_ir cover externs, globals, bitwise, and calls" {
  let mod = @ir.Module::new("ll_full")
  mod.add_extern({ name: "ext_fn", params: [I32], ret_type: I32, })
  mod.add_global({
    name: "g_buf",
    section: ".rodata",
    bytes: b"abcd",
    mutable: false,
  })
  let f = @ir.Function::new("f", [I32, I32], I32)
  let x = f.emit(0, BitXor(f.param(0), f.param(1), I32))
  let c = f.emit(0, Call(callee="ext_fn", args=[x], ty=I32))
  let _ = f.emit(0, Ret(Some(c)))
  mod.add_function(f)
  let ll = @ll.emit_llvm_ir(mod)
  @test.assert_eq(@ll.validate_llvm_ir(ll), true)
  @test.assert_eq(ll.contains("declare i32 @ext_fn(i32)"), true)
  @test.assert_eq(ll.contains("xor i32"), true)
  @test.assert_eq(ll.contains("call i32 @ext_fn"), true)
}
