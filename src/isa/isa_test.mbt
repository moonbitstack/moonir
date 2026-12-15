// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "4-arch compile_module, RegAllocChecker, and TieredJit promotion" {
  let mod = @ir.Module::new("isa_test")
  let f = @ir.Function::new("add2", [I32, I32], I32)
  let sum = f.emit(0, Add(f.param(0), f.param(1), I32))
  let _ = f.emit(0, Ret(Some(sum)))
  mod.add_function(f)

  for
    b in [
      (@isa.X64Backend::new() : &@isa.CodegenBackend),
      @isa.AArch64Backend::new(),
      @isa.RiscV64Backend::new(),
      @isa.LoongArch64Backend::new(),
    ] {
    let cm = @isa.compile_module(b, mod)
    @test.assert_eq(cm.symbols.length(), 1)
    @test.assert_eq(cm.code.length() > 0, true)
  }

  let ra = @isa.allocate_registers(f, num_regs=8)
  @test.assert_eq(@isa.verify_regalloc(f, ra, num_regs=8), true)
  // Force overlapping conflict on same physical register 0
  let bad_ra = @isa.allocate_registers(f, num_regs=8)
  bad_ra.assigned[f.param(1)] = 0
  @test.assert_eq(@isa.verify_regalloc(f, bad_ra, num_regs=8), false)

  let jit = @isa.TieredJit::new(mod, @isa.X64Backend::new(), tier_threshold=3)
  @test.assert_eq(jit.is_tiered_up("add2"), false)
  @test.assert_eq(jit.call_i32("add2", [1, 2][:]), 3)
  @test.assert_eq(jit.call_i32("add2", [3, 4][:]), 7)
  @test.assert_eq(jit.is_tiered_up("add2"), false)
  @test.assert_eq(jit.call_i32("add2", [5, 6][:]), 11)
  @test.assert_eq(jit.is_tiered_up("add2"), true)

  // Verify out-of-range reg is rejected
  let oob_ra = @isa.allocate_registers(f, num_regs=8)
  oob_ra.assigned[f.param(0)] = 99
  @test.assert_eq(@isa.verify_regalloc(f, oob_ra, num_regs=8), false)
}
