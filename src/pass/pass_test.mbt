// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Mem2Reg, GVN, EGraphOpt, SCCP, DCE, and O0..O3 equivalence" {
  // Mem2Reg eliminates Alloca/Store/Load
  let f = @ir.Function::new("mem", [I32], I32)
  let slot = f.emit(0, Alloca(I32))
  let _ = f.emit(0, Store(slot, f.param(0)))
  let v1 = f.emit(0, Load(slot, I32))
  // EGraphOpt simplifies x * 2 -> Shl(x, 1), and GVN/DCE cleans unused
  let c2 = f.emit(0, ConstI32(2))
  let prod = f.emit(0, Mul(v1, c2, I32))
  let dead = f.emit(0, Add(f.param(0), c2, I32))
  let _ = dead
  let _ = f.emit(0, Ret(Some(prod)))

  let opt = @pass.PassPipeline::o3().run(f)
  for x in [0, 3, -7, 21] {
    @test.assert_eq(@ir.eval_i32(opt, [x][:]), @ir.eval_i32(f, [x][:]))
  }
  let mut has_alloca = false
  let mut has_shl = false
  for vid in opt.blocks[0].insts {
    match opt.inst_at(vid) {
      Alloca(_) => has_alloca = true
      Shl(_, _, _) => has_shl = true
      _ => ()
    }
  }
  @test.assert_eq(has_alloca, false)
  @test.assert_eq(has_shl, true)
  @test.assert_eq(
    opt.blocks[0].insts.length() < f.blocks[0].insts.length(),
    true,
  )
}

///|
test "inline_small_functions inlines leaf callee" {
  let mod = @ir.Module::new("inl")
  let dbl = @ir.Function::new("dbl", [I32], I32)
  let sum = dbl.emit(0, Add(dbl.param(0), dbl.param(0), I32))
  let _ = dbl.emit(0, Ret(Some(sum)))
  mod.add_function(dbl)

  let caller = @ir.Function::new("caller", [I32], I32)
  let res = caller.emit(0, Call(callee="dbl", args=[caller.param(0)], ty=I32))
  let _ = caller.emit(0, Ret(Some(res)))
  mod.add_function(caller)

  let inlined = @pass.inline_small_functions(mod)
  @test.assert_eq(@ir.eval_module_i32(inlined, "caller", [9][:]), 18)
  let c_opt = inlined.find_function("caller").unwrap()
  let mut has_call = false
  for vid in c_opt.blocks[0].insts {
    if c_opt.inst_at(vid) is Call(..) {
      has_call = true
    }
  }
  @test.assert_eq(has_call, false)
}

///|
test "LicmPass hoists loop-invariant arithmetic into preheader" {
  let f = @ir.Function::new("loop_inv", [I32, I32], I32)
  let hdr = f.add_block("hdr")
  let body = f.add_block("body")
  let exit_b = f.add_block("exit")
  let c0 = f.emit(0, ConstI32(0))
  let _ = f.emit(0, BrArgs(hdr, [c0, f.param(1)]))
  let acc = f.emit(hdr, BlockParam(block=hdr, index=0, ty=I32))
  let i = f.emit(hdr, BlockParam(block=hdr, index=1, ty=I32))
  let z = f.emit(hdr, ConstI32(0))
  let gt = f.emit(hdr, CmpGt(i, z, I32))
  let _ = f.emit(hdr, CondBr(gt, body, exit_b))
  // Invariant inside loop: k = p0 + 7
  let c7 = f.emit(body, ConstI32(7))
  let inv = f.emit(body, Add(f.param(0), c7, I32))
  let next_acc = f.emit(body, Add(acc, inv, I32))
  let c1 = f.emit(body, ConstI32(1))
  let next_i = f.emit(body, Sub(i, c1, I32))
  let _ = f.emit(body, BrArgs(hdr, [next_acc, next_i]))
  let _ = f.emit(exit_b, Ret(Some(acc)))

  let opt = @pass.Pass::run(@pass.LicmPass::new(), f)
  let m1 = @ir.Module::new("orig")
  m1.add_function(f)
  let m2 = @ir.Module::new("opt")
  m2.add_function(opt)
  for pair in [(3, 4), (10, 2), (5, 0)] {
    @test.assert_eq(
      @ir.eval_module_i32(m2, "loop_inv", [pair.0, pair.1][:]),
      @ir.eval_module_i32(m1, "loop_inv", [pair.0, pair.1][:]),
    )
  }
  // Body block should have shrunk because `c7` and `inv` were hoisted to entry
  @test.assert_eq(
    opt.blocks[body].insts.length() < f.blocks[body].insts.length(),
    true,
  )
}
