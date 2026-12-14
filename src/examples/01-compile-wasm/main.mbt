///|
fn main {
  let f = @moonir.Function::new("add_mul", [I32, I32], I32)
  let sum = f.emit(0, Add(f.param(0), f.param(1), I32))
  let two = f.emit(0, ConstI32(2))
  let prod = f.emit(0, Mul(sum, two, I32))
  let _ = f.emit(0, Ret(Some(prod)))
  let mod = @moonir.Module::new("demo")
  mod.add_function(f)
  let wasm = try! @moonir.emit_wasm(mod)
  let out = try! @moonir.eval_i32(f, [3, 4][:])
  let ll = @moonir.emit_llvm_ir(mod)
  println(
    "01-compile-wasm OK: wasm_bytes=\{wasm.length()}, eval(3,4)=\{out}, ll_len=\{ll.length()}",
  )
}
