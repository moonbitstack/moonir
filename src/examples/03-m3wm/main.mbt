// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// `m3wm`: Flagship Wasm 3.0 tiered VM + JIT runtime:
/// `.wasm` decode -> Stack-to-SSA lift -> `moonsync/fiber` cooperative host
/// -> Tier-0 `@vm.RegisterVm` (with Fuel) -> Tier-1 `@isa.TieredJit` promotion.
fn main {
  // Build a standard .wasm binary module (in-memory or external)
  let src_mod = @ir.Module::new("wasm_input")
  let f = @ir.Function::new("wasm_add_mul", [I32, I32], I32)
  let s = f.emit(0, Add(f.param(0), f.param(1), I32))
  let c3 = f.emit(0, ConstI32(3))
  let p = f.emit(0, Mul(s, c3, I32))
  let _ = f.emit(0, Ret(Some(p)))
  src_mod.add_function(f)

  try {
    let wasm_bytes = @wasm.emit_wasm(src_mod)
    let lifted_mod = @wasm.decode_wasm(wasm_bytes[:])
    let opt_f = @pass.PassPipeline::o2().run(lifted_mod.functions[0])
    let jit_mod = @ir.Module::new("m3wm_jit")
    jit_mod.add_function(opt_f)

    // Cooperative host fiber yielding execution slices
    let host_fiber : @fiber.CoroFiber[Int32] = @fiber.CoroFiber::new(async fn(
      y,
    ) {
      let vm = @vm.RegisterVm::new(jit_mod) catch { _ => return () }
      let v1 = vm.call_i32("wasm_add_mul", [2, 5][:]) catch { _ => 0 }
      y.yield_(v1)
      let v2 = vm.call_i32("wasm_add_mul", [10, 4][:]) catch { _ => 0 }
      y.yield_(v2)
    })
    let r1 = host_fiber.resume_().unwrap_or(-1)
    let r2 = host_fiber.resume_().unwrap_or(-1)

    // TieredJit promotes hot function after threshold=3 calls
    let jit = @isa.TieredJit::new(
      jit_mod,
      @isa.X64Backend::new(),
      tier_threshold=3,
    )
    let _ = jit.call_i32("wasm_add_mul", [1, 2][:])
    let _ = jit.call_i32("wasm_add_mul", [3, 4][:])
    let r3 = jit.call_i32("wasm_add_mul", [5, 6][:])
    let sb = StringBuilder()
    let digits = "0123456789abcdef"
    for b in wasm_bytes {
      let i = b.to_int()
      sb.write_char(digits[(i >> 4) & 0xf].to_int().unsafe_to_char())
      sb.write_char(digits[i & 0xf].to_int().unsafe_to_char())
    }
    println(
      "m3wm ok: vm=(" +
      r1.to_string() +
      "," +
      r2.to_string() +
      ") jit_r3=" +
      r3.to_string() +
      " tiered_up=" +
      jit.is_tiered_up("wasm_add_mul").to_string() +
      " WASM_M3WM_HEX=" +
      sb.to_string(),
    )
  } catch {
    err => println("m3wm error: " + Show::to_string(err))
  }
}
