// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "bench PassPipeline::o2" (b : @bench.T) {
  let f = @ir.Function::new("bench_opt", [I32, I32], I32)
  let slot = f.emit(0, Alloca(I32))
  let s = f.emit(0, Add(f.param(0), f.param(1), I32))
  let _ = f.emit(0, Store(slot, s))
  let v = f.emit(0, Load(slot, I32))
  let c2 = f.emit(0, ConstI32(2))
  let p = f.emit(0, Mul(v, c2, I32))
  let _ = f.emit(0, Ret(Some(p)))
  let pipe = @pass.PassPipeline::o2()
  b.bench(fn() { b.keep(pipe.run(f)) })
}

///|
test "bench RegisterVm fib(12)" (b : @bench.T) {
  let mod = @ir.Module::new("bench_vm")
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
  let vm = @vm.RegisterVm::new(mod) catch { _ => abort("vm init failed") }
  b.bench(fn() {
    let r = vm.call_i32("fib", [12][:]) catch { _ => 0 }
    b.keep(r)
  })
}

///|
test "bench emit_wasm + decode_wasm round-trip" (b : @bench.T) {
  let mod = @ir.Module::new("bench_wasm")
  let f = @ir.Function::new("add_mul", [I32, I32], I32)
  let s = f.emit(0, Add(f.param(0), f.param(1), I32))
  let c2 = f.emit(0, ConstI32(2))
  let p = f.emit(0, Mul(s, c2, I32))
  let _ = f.emit(0, Ret(Some(p)))
  mod.add_function(f)
  b.bench(fn() {
    let bytes = @wasm.emit_wasm(mod) catch { _ => b"" }
    let dec = @wasm.decode_wasm(bytes[:]) catch { _ => mod }
    b.keep(dec)
  })
}

///|
test "bench compile_module + emit_elf64" (b : @bench.T) {
  let mod = @ir.Module::new("bench_obj")
  let f = @ir.Function::new("id", [I32], I32)
  let _ = f.emit(0, Ret(Some(f.param(0))))
  mod.add_function(f)
  let backend = @isa.X64Backend::new()
  b.bench(fn() {
    let cm = @isa.compile_module(backend, mod)
    b.keep(@obj.emit_elf64(cm))
  })
}
