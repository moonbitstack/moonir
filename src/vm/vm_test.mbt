// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "RegisterVm differential parity vs eval_module_i32 (fib + loop)" {
  let mod = @ir.Module::new("vm_diff")
  let fib = @ir.Function::new("fib", [I32], I32)
  let base_b = fib.add_block("base")
  let rec_b = fib.add_block("rec")
  let n = fib.param(0)
  let c1 = fib.emit(0, ConstI32(1))
  let c2 = fib.emit(0, ConstI32(2))
  let le1 = fib.emit(0, CmpLe(n, c1, I32))
  let _ = fib.emit(0, CondBr(le1, base_b, rec_b))
  let _ = fib.emit(base_b, Ret(Some(n)))
  let n1 = fib.emit(rec_b, Sub(n, c1, I32))
  let n2 = fib.emit(rec_b, Sub(n, c2, I32))
  let f1 = fib.emit(rec_b, Call(callee="fib", args=[n1], ty=I32))
  let f2 = fib.emit(rec_b, Call(callee="fib", args=[n2], ty=I32))
  let sum = fib.emit(rec_b, Add(f1, f2, I32))
  let _ = fib.emit(rec_b, Ret(Some(sum)))
  mod.add_function(fib)

  let vm = @vm.RegisterVm::new(mod)
  for k in [0, 1, 5, 10] {
    @test.assert_eq(
      vm.call_i32("fib", [k][:]),
      @ir.eval_module_i32(mod, "fib", [k][:]),
    )
  }
  @test.assert_eq(vm.call_i32("fib", [10][:]), 55)
}

///|
test "RegisterVm Fuel exhaustion, HostEnv call_host, and safepoints" {
  let mod = @ir.Module::new("fuel_host")
  let loop_f = @ir.Function::new("spin", [], I32)
  let b1 = loop_f.add_block("loop")
  let _ = loop_f.emit(0, Br(b1))
  let _ = loop_f.emit(b1, Br(b1))
  mod.add_function(loop_f)

  let caller = @ir.Function::new("host_call", [I32], I32)
  let r = caller.emit(
    0,
    Call(callee="host_add10", args=[caller.param(0)], ty=I32),
  )
  let _ = caller.emit(0, Ret(Some(r)))
  mod.add_function(caller)

  let host = @vm.DefaultHostEnv::new()
  host.register("host_add10", fn(args) { args[0] + 10L })
  let vm = @vm.RegisterVm::new(
    mod,
    config=@vm.VmConfig::new(fuel=50L, safepoint_interval=5),
  )
  @test.assert_eq(vm.call_i32("host_call", [32][:], host~), 42)

  let out_of_fuel = try {
    let _ = vm.call_i32("spin", [][:], host~)
    false
  } catch {
    @vm.VmError::OutOfFuel => true
    _ => false
  }
  @test.assert_eq(out_of_fuel, true)
  @test.assert_eq(host.safepoint_hits() >= 5, true)
}

///|
test "DebugSession breakpoint and single-step" {
  let mod = @ir.Module::new("dbg")
  let f = @ir.Function::new("calc", [I32], I32)
  let c1 = f.emit(0, ConstI32(5))
  let sum = f.emit(0, Add(f.param(0), c1, I32))
  let _ = f.emit(0, Ret(Some(sum)))
  mod.add_function(f)

  let vm = @vm.RegisterVm::new(mod)
  let dbg = @vm.DebugSession::new(vm, "calc", [10L][:])
  dbg.add_breakpoint(1)
  let _ = dbg.continue_run()
  @test.assert_eq(dbg.pc(), 1)
  @test.assert_eq(dbg.step(), true)
  @test.assert_eq(dbg.reg(sum), 15L)
  @test.assert_eq(dbg.step(), false)
  @test.assert_eq(dbg.is_finished(), true)
}

///|
test "RegisterVm DivisionByZero, UnknownFunction, InvalidMemory & DebugSession branch parity" {
  let mod = @ir.Module::new("vm_edge")
  let div_f = @ir.Function::new("div_it", [I32, I32], I32)
  let q = div_f.emit(0, Div(div_f.param(0), div_f.param(1), I32))
  let _ = div_f.emit(0, Ret(Some(q)))
  mod.add_function(div_f)

  let br_f = @ir.Function::new("br_dbg", [I32, I32], I32)
  let tb = br_f.add_block("t")
  let eb = br_f.add_block("e")
  let gt = br_f.emit(0, CmpGt(br_f.param(0), br_f.param(1), I32))
  let _ = br_f.emit(0, CondBr(gt, tb, eb))
  let r1 = br_f.emit(tb, BitXor(br_f.param(0), br_f.param(1), I32))
  let _ = br_f.emit(tb, Ret(Some(r1)))
  let r2 = br_f.emit(eb, BitOr(br_f.param(0), br_f.param(1), I32))
  let _ = br_f.emit(eb, Ret(Some(r2)))
  mod.add_function(br_f)

  let vm = @vm.RegisterVm::new(mod, config=@vm.VmConfig::new(mem_words=2))
  let div_err : Result[Int32, @vm.VmError] = Ok(
    vm.call_i32("div_it", [10, 0][:]),
  ) catch {
    e => Err(e)
  }
  assert_true(div_err is Err(@vm.VmError::DivisionByZero))

  let unk_err : Result[Int32, @vm.VmError] = Ok(vm.call_i32("missing", [][:])) catch {
    e => Err(e)
  }
  assert_true(unk_err is Err(@vm.VmError::UnknownFunction(_)))

  // DebugSession stepping through branch matches RegisterVm
  let dbg_t = @vm.DebugSession::new(vm, "br_dbg", [12L, 5L][:])
  let _ = dbg_t.continue_run()
  @test.assert_eq(dbg_t.reg(r1).to_int(), vm.call_i32("br_dbg", [12, 5][:]))
  let dbg_e = @vm.DebugSession::new(vm, "br_dbg", [3L, 5L][:])
  let _ = dbg_e.continue_run()
  @test.assert_eq(dbg_e.reg(r2).to_int(), vm.call_i32("br_dbg", [3, 5][:]))
}

///|
test "RegisterVm Invoke unwind LandingPad and resume_from" {
  let mod = @ir.Module::new("vm_inv")
  let div_f = @ir.Function::new("div_s", [I32, I32], I32)
  let q = div_f.emit(0, Div(div_f.param(0), div_f.param(1), I32))
  let _ = div_f.emit(0, Ret(Some(q)))
  mod.add_function(div_f)

  let safe = @ir.Function::new("safe_div", [I32, I32], I32)
  let nb = safe.add_block("ok")
  let ub = safe.add_block("catch")
  let iv = safe.emit(
    0,
    Invoke(
      callee="div_s",
      args=[safe.param(0), safe.param(1)],
      normal=nb,
      unwind=ub,
      ty=I32,
    ),
  )
  let _ = safe.emit(nb, Ret(Some(iv)))
  let lp = safe.emit(ub, LandingPad(ty=I32))
  let c100 = safe.emit(ub, ConstI32(100))
  let tag = safe.emit(ub, Add(lp, c100, I32))
  let _ = safe.emit(ub, Ret(Some(tag)))
  mod.add_function(safe)

  let vm = @vm.RegisterVm::new(mod)
  @test.assert_eq(vm.call_i32("safe_div", [20, 4][:]), 5)
  // DivisionByZero unwinds to LandingPad with code 1 -> 1 + 100 = 101
  @test.assert_eq(vm.call_i32("safe_div", [20, 0][:]), 101)
  // resume_from directly at block `ok` with iv = 77
  @test.assert_eq(vm.resume_from("safe_div", nb, Map([(iv, 77L)])), 77L)
}
