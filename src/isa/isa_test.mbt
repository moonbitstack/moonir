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

///|
test "linear-scan register reuse, real 4-ISA mnemonics, and OSR/deopt back to VM" {
  // 10 sequential adds only need 2 live values at a time -> 0 spills with num_regs=3
  let chain = @ir.Function::new("chain10", [I32], I32)
  let c1 = chain.emit(0, ConstI32(1))
  let mut acc = chain.param(0)
  for _ in 0..<10 {
    acc = chain.emit(0, Add(acc, c1, I32))
  }
  let _ = chain.emit(0, Ret(Some(acc)))

  let ra = @isa.allocate_registers(chain, num_regs=3)
  @test.assert_eq(ra.spilled.length(), 0)
  @test.assert_eq(@isa.verify_regalloc(chain, ra, num_regs=3), true)

  // Real 4-ISA assembly emission (no empty stubs)
  let x64_s = @isa.CodegenBackend::emit_assembly(@isa.X64Backend::new(), chain)
  let arm_s = @isa.CodegenBackend::emit_assembly(
    @isa.AArch64Backend::new(),
    chain,
  )
  let rv_s = @isa.CodegenBackend::emit_assembly(
    @isa.RiscV64Backend::new(),
    chain,
  )
  let la_s = @isa.CodegenBackend::emit_assembly(
    @isa.LoongArch64Backend::new(),
    chain,
  )
  @test.assert_eq(x64_s.contains("addl "), true)
  @test.assert_eq(arm_s.contains("add w"), true)
  @test.assert_eq(rv_s.contains("addw a"), true)
  @test.assert_eq(la_s.contains("add.w $a"), true)

  // OSR entry & FrameState deoptimization back to Tier-0 RegisterVm
  let mod = @ir.Module::new("deopt_mod")
  let f = @ir.Function::new("two_stage", [I32], I32)
  let b1 = f.add_block("mid")
  let c10 = f.emit(0, ConstI32(10))
  let v1 = f.emit(0, Add(f.param(0), c10, I32))
  let _ = f.emit(0, Br(b1))
  let c3 = f.emit(b1, ConstI32(3))
  let v2 = f.emit(b1, Mul(v1, c3, I32))
  let _ = f.emit(b1, Ret(Some(v2)))
  mod.add_function(f)

  let jit = @isa.TieredJit::new(
    mod,
    @isa.AArch64Backend::new(),
    tier_threshold=2,
  )
  @test.assert_eq(jit.call_i32("two_stage", [4][:]), 42)
  @test.assert_eq(jit.call_i32("two_stage", [4][:]), 42)
  @test.assert_eq(jit.is_tiered_up("two_stage"), true)

  // Deopt mid-function at block `mid` with v1 = 20 -> VM resumes and returns 20 * 3 = 60
  let locals : Map[@ir.ValueId, Int64] = Map([(v1, 20L)])
  let frame : @isa.FrameState = {
    func: "two_stage",
    block: b1,
    pc: 0,
    locals,
    reason: "guard_overflow",
  }
  let resumed = jit.deopt_to_vm(frame)
  @test.assert_eq(resumed, 60)
  @test.assert_eq(jit.is_tiered_up("two_stage"), false)
  @test.assert_eq(jit.deopt_count(), 1)
  @test.assert_eq(jit.last_deopt() is Some(_), true)

  // OSR re-enters and tiers up immediately
  let osr_val = jit.osr_enter("two_stage", b1, Map([(v1, 7L)]))
  @test.assert_eq(osr_val, 21)
  @test.assert_eq(jit.is_tiered_up("two_stage"), true)
}
