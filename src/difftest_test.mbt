// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn rng_next(st : Ref[Int32]) -> Int32 {
  let x = (st.val * 1103515245 + 12345) & 0x7fffffff
  st.val = x
  x
}

///|
fn gen_random_ssa_func(seed : Int32, name : String) -> @moonir.Function {
  let rng : Ref[Int32] = { val: seed, }
  let f = @moonir.Function::new(name, [I32, I32], I32)
  let vals : Array[Int32] = [f.param(0), f.param(1)]
  let c0 = f.emit(0, ConstI32(0))
  let c1 = f.emit(0, ConstI32(1))
  let c2 = f.emit(0, ConstI32(2))
  let c3 = f.emit(0, ConstI32(3))
  vals.push(c0)
  vals.push(c1)
  vals.push(c2)
  vals.push(c3)
  let slot = f.emit(0, Alloca(I32))
  let mut has_stored = false
  for _ in 0..<8 {
    let a = vals[rng_next(rng) % vals.length()]
    let b = vals[rng_next(rng) % vals.length()]
    let op = rng_next(rng) % 12
    let v = match op {
      0 => f.emit(0, Add(a, b, I32))
      1 => f.emit(0, Sub(a, b, I32))
      2 => f.emit(0, Mul(a, b, I32))
      3 => f.emit(0, Div(a, c3, I32))
      4 => f.emit(0, BitAnd(a, b, I32))
      5 => f.emit(0, BitOr(a, b, I32))
      6 => f.emit(0, BitXor(a, b, I32))
      7 => f.emit(0, Shl(a, c2, I32))
      8 => f.emit(0, Shr(a, c1, I32))
      9 => f.emit(0, CmpLt(a, b, I32))
      10 => f.emit(0, CmpEq(a, b, I32))
      _ => {
        let cond = f.emit(0, CmpGt(a, b, I32))
        f.emit(0, Select(cond, a, b, I32))
      }
    }
    vals.push(v)
    if !has_stored {
      let _ = f.emit(0, Store(slot, v))
      let ld = f.emit(0, Load(slot, I32))
      vals.push(ld)
      has_stored = true
    }
  }
  let last = vals[vals.length() - 1]
  let _ = f.emit(0, Ret(Some(last)))
  f
}

///|
test "difftest: 40 random SSA programs across O0/O1/O2/O3, eval, VM, Wasm, LLVM, 4-ISA" {
  let inputs = [(0, 0), (1, -1), (7, 3), (-15, 4), (123, -45)]
  for i in 0..<40 {
    let fname = "rand_" + i.to_string()
    let f = gen_random_ssa_func(1000 + i * 73, fname)
    let f_o0 = @moonir.PassPipeline::o0().run(f)
    let f_o1 = @moonir.PassPipeline::o1().run(f)
    let f_o2 = @moonir.PassPipeline::o2().run(f)
    let f_o3 = @moonir.PassPipeline::o3().run(f)
    for opt_f in [f_o0, f_o1, f_o2, f_o3] {
      @moonir.verify_function(opt_f)
    }
    let m0 = @moonir.Module::new("m0")
    m0.add_function(f_o0)
    let m1 = @moonir.Module::new("m1")
    m1.add_function(f_o1)
    let m2 = @moonir.Module::new("m2")
    m2.add_function(f_o2)
    let m3 = @moonir.Module::new("m3")
    m3.add_function(f_o3)

    let vm0 = @moonir.RegisterVm::new(m0)
    let vm1 = @moonir.RegisterVm::new(m1)
    let vm2 = @moonir.RegisterVm::new(m2)
    let vm3 = @moonir.RegisterVm::new(m3)

    // Mem2Reg in O2 eliminates Alloca/Load/Store so wasm emit+decode round-trips
    let wasm_bytes = @moonir.emit_wasm(m2)
    let lifted = @moonir.decode_wasm(wasm_bytes[:])
    let vm_wasm = @moonir.RegisterVm::new(lifted)

    for pair in inputs {
      let args = [pair.0, pair.1][:]
      let r_e0 = @moonir.eval_module_i32(m0, fname, args)
      let r_e1 = @moonir.eval_module_i32(m1, fname, args)
      let r_e2 = @moonir.eval_module_i32(m2, fname, args)
      let r_e3 = @moonir.eval_module_i32(m3, fname, args)
      let r_v0 = vm0.call_i32(fname, args)
      let r_v1 = vm1.call_i32(fname, args)
      let r_v2 = vm2.call_i32(fname, args)
      let r_v3 = vm3.call_i32(fname, args)
      let r_w_eval = @moonir.eval_module_i32(lifted, fname, args)
      let r_w_vm = vm_wasm.call_i32(fname, args)
      assert_eq(r_e1, r_e0)
      assert_eq(r_e2, r_e0)
      assert_eq(r_e3, r_e0)
      assert_eq(r_v0, r_e0)
      assert_eq(r_v1, r_e0)
      assert_eq(r_v2, r_e0)
      assert_eq(r_v3, r_e0)
      assert_eq(r_w_eval, r_e0)
      assert_eq(r_w_vm, r_e0)
    }

    assert_true(@moonir.validate_llvm_ir(@moonir.emit_llvm_ir(m2)))
    let ra = @moonir.allocate_registers(f_o2, num_regs=16)
    assert_true(@moonir.verify_regalloc(f_o2, ra, num_regs=16))
    for
      b in [
        (@moonir.X64Backend::new() : &@moonir.CodegenBackend),
        @moonir.AArch64Backend::new(),
        @moonir.RiscV64Backend::new(),
        @moonir.LoongArch64Backend::new(),
      ] {
      let cm = @moonir.compile_module(b, m2)
      let elf = @moonir.emit_elf64(cm)
      let macho = @moonir.emit_macho64(cm)
      let coff = @moonir.emit_coff64(cm)
      assert_eq(elf[0:4], b"\x7fELF"[:])
      assert_eq(macho[0:4], b"\xcf\xfa\xed\xfe"[:])
      assert_true(coff.length() >= 20)
    }
  }
}

///|
test "regression: GvnPass dominance scoping across sibling if/else branches" {
  // Both `then` and `else` compute `a + b`; GvnPass must NOT reuse `then`'s ValueId in `else`!
  let f = @moonir.Function::new("branch_gvn", [I32, I32], I32)
  let tb = f.add_block("then")
  let eb = f.add_block("else")
  let z = f.emit(0, ConstI32(0))
  let gt = f.emit(0, CmpGt(f.param(0), z, I32))
  let _ = f.emit(0, CondBr(gt, tb, eb))
  let tsum = f.emit(tb, Add(f.param(0), f.param(1), I32))
  let _ = f.emit(tb, Ret(Some(tsum)))
  let esum = f.emit(eb, Add(f.param(0), f.param(1), I32))
  let _ = f.emit(eb, Ret(Some(esum)))

  let opt = @moonir.PassPipeline::o2().run(f)
  @moonir.verify_function(opt)
  let mod = @moonir.Module::new("gvn_dom")
  mod.add_function(opt)
  let vm = @moonir.RegisterVm::new(mod)
  // Execute else branch (a = -3 <= 0): if GvnPass leaked `tsum`, `esum` wouldn't exist or would be 0!
  assert_eq(vm.call_i32("branch_gvn", [-3, 10][:]), 7)
  assert_eq(vm.call_i32("branch_gvn", [4, 10][:]), 14)
}

///|
test "regression: LicmPass does NOT hoist potentially-trapping Div out of 0-trip loop" {
  let f = @moonir.Function::new("zero_trip_div", [I32, I32], I32)
  let hdr = f.add_block("hdr")
  let body = f.add_block("body")
  let exit_b = f.add_block("exit")
  let c0 = f.emit(0, ConstI32(0))
  let _ = f.emit(0, BrArgs(hdr, [c0]))
  let idx = f.emit(hdr, BlockParam(block=hdr, index=0, ty=I32))
  let cond = f.emit(hdr, CmpLt(idx, c0, I32))
  let _ = f.emit(hdr, CondBr(cond, body, exit_b))
  // Loop invariant Div(param0, param1) where param1 may be 0 when loop runs 0 times
  let _q = f.emit(body, Div(f.param(0), f.param(1), I32))
  let c1 = f.emit(body, ConstI32(1))
  let next_i = f.emit(body, Add(idx, c1, I32))
  let _ = f.emit(body, BrArgs(hdr, [next_i]))
  let _ = f.emit(exit_b, Ret(Some(f.param(0))))

  let opt = @moonir.Pass::run(@moonir.LicmPass::new(), f)
  @moonir.verify_function(opt)
  let mod = @moonir.Module::new("licm_div")
  mod.add_function(opt)
  let vm = @moonir.RegisterVm::new(mod)
  // Divisor = 0, loop trips = 0 -> must return 42 without DivisionByZero!
  assert_eq(vm.call_i32("zero_trip_div", [42, 0][:]), 42)
}

///|
test "difftest: inline_small_functions + O3 + wasm round-trip parity" {
  let mod = @moonir.Module::new("inl")
  let leaf = @moonir.Function::new("sq_plus", [I32, I32], I32)
  let sq = leaf.emit(0, Mul(leaf.param(0), leaf.param(0), I32))
  let res = leaf.emit(0, Add(sq, leaf.param(1), I32))
  let _ = leaf.emit(0, Ret(Some(res)))
  mod.add_function(leaf)

  let caller = @moonir.Function::new("main_fn", [I32, I32], I32)
  let c = caller.emit(
    0,
    Call(callee="sq_plus", args=[caller.param(0), caller.param(1)], ty=I32),
  )
  let c2 = caller.emit(0, ConstI32(2))
  let m = caller.emit(0, Mul(c, c2, I32))
  let _ = caller.emit(0, Ret(Some(m)))
  mod.add_function(caller)

  let inlined = @moonir.inline_small_functions(mod, max_insts=16)
  let opt_m = @moonir.Module::new("inl_o3")
  for fn_item in inlined.functions {
    opt_m.add_function(@moonir.PassPipeline::o3().run(fn_item))
  }
  let wasm_b = @moonir.emit_wasm(opt_m)
  let lifted = @moonir.decode_wasm(wasm_b[:])
  let vm = @moonir.RegisterVm::new(opt_m)
  for pair in [(3, 4), (-2, 5), (0, 9)] {
    let e_orig = @moonir.eval_module_i32(mod, "main_fn", [pair.0, pair.1][:])
    let e_opt = @moonir.eval_module_i32(opt_m, "main_fn", [pair.0, pair.1][:])
    let e_vm = vm.call_i32("main_fn", [pair.0, pair.1][:])
    let e_wasm = @moonir.eval_module_i32(lifted, "main_fn", [pair.0, pair.1][:])
    assert_eq(e_opt, e_orig)
    assert_eq(e_vm, e_orig)
    assert_eq(e_wasm, e_orig)
  }
}
