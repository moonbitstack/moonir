// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "llvm lower/lift roundtrip and .ll/.bc emit" {
  let f = @ir.Function::new("add_mul", [I32, I32], I32)
  let s = f.emit(0, Add(f.param(0), f.param(1), I32))
  let c2 = f.emit(0, ConstI32(2))
  let m = f.emit(0, Mul(s, c2, I32))
  let _ = f.emit(0, Ret(Some(m)))
  let mod = @ir.Module::new("demo")
  mod.add_function(f)

  let lm = @llvm.lower_to_llvm(mod)
  @test.assert_eq(lm.funcs.length(), 1)
  let ll = @llvm.emit_llvm_ir(mod)
  @test.assert_eq(ll.contains("define "), true)
  @test.assert_eq(@llvm.validate_llvm_ir(ll), true)

  let bc = @llvm.emit_llvm_bc(mod)
  @test.assert_eq(bc.length() > 4, true)

  let lifted = @llvm.lift_from_llvm(lm)
  @test.assert_eq(lifted.functions.length(), 1)
  let r1 = @ir.eval_module_i32(mod, "add_mul", [3, 4][:])
  let r2 = @ir.eval_module_i32(lifted, "add_mul", [3, 4][:])
  @test.assert_eq(r1, r2)
}

///|
test "llvm backend emits valid IR via CodegenBackend" {
  let f = @ir.Function::new("id", [I32], I32)
  let _ = f.emit(0, Ret(Some(f.param(0))))
  let backend = @llvm.LlvmBackend::new()
  @test.assert_eq(@isa.CodegenBackend::target_name(backend), "llvm")
  let text = @isa.CodegenBackend::emit_assembly(backend, f)
  @test.assert_eq(text.contains("id"), true)
}
