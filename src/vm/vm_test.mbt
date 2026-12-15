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
