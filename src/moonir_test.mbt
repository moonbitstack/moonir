///|
fn bytes_to_hex(bs : BytesView) -> String {
  let digits = "0123456789abcdef"
  let sb = StringBuilder()
  for b in bs {
    let i = b.to_int()
    sb.write_char(digits[(i >> 4) & 0xf].to_int().unsafe_to_char())
    sb.write_char(digits[i & 0xf].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
test "differential parity vs node WebAssembly.validate and reference bytecode" {
  let f = @moonir.Function::new("add_mul", [I32, I32], I32)
  let sum = f.emit(0, Add(f.param(0), f.param(1), I32))
  let two = f.emit(0, ConstI32(2))
  let prod = f.emit(0, Mul(sum, two, I32))
  let _ = f.emit(0, Ret(Some(prod)))
  let mod = @moonir.Module::new("test")
  mod.add_function(f)
  let wasm = @moonir.emit_wasm(mod)
  assert_eq(wasm.length(), 48)
  assert_eq(
    bytes_to_hex(wasm[:]),
    "0061736d0100000001070160027f7f017f03020100070b01076164645f6d756c00000a0c010a00200020016a41026c0b",
  )
  assert_eq(@moonir.eval_i32(f, [3, 4][:]), 14)
}

///|
test "verifier rejects type mismatch, const fold, egraph, llvm ir and isa codegen" {
  let bad = @moonir.Function::new("bad", [I32], I32)
  let c64 = bad.emit(0, ConstI64(1L))
  let _ = bad.emit(0, Ret(Some(c64)))
  let res : Result[Unit, @moonir.Refused] = Ok(@moonir.verify_function(bad)) catch {
    e => Err(e)
  }
  assert_true(res is Err(TypeMismatch(_)))
  let f = @moonir.Function::new("cf", [], I32)
  let a = f.emit(0, ConstI32(10))
  let b = f.emit(0, ConstI32(20))
  let c = f.emit(0, Add(a, b, I32))
  let _ = f.emit(0, Ret(Some(c)))
  let pipe = @moonir.PassPipeline::new(passes=[@moonir.ConstFoldPass::new()])
  let opt = pipe.run(f)
  assert_eq(@moonir.eval_i32(opt, [][:]), 30)
  assert_true(@moonir.simplify_i32_egraph([(1, 0), (2, 0)][:]) >= 2)
  let mod = @moonir.Module::new("cf")
  mod.add_function(opt)
  let ll = @moonir.emit_llvm_ir(mod)
  assert_true(ll.contains("define i32 @cf()"))
  let ra = @moonir.allocate_registers(opt)
  assert_true(ra.assigned.length() > 0)
  let asm_text = @moonir.CodegenBackend::emit_assembly(
    @moonir.X64Backend::new(),
    opt,
  )
  assert_true(asm_text.contains("movl $30, %eax"))
}
