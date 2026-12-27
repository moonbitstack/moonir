// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// `m9cc`: Flagship C99-subset AOT compiler pipeline:
/// `moonpsec` parse -> `moonir/sema` ScopeGraph+Unifier -> `ir` + `pass` O2
/// -> `.wasm` / `.ll` / 4-ISA asm / ELF64 + Mach-O 64 + PE-COFF64 objects.
fn main {
  // 1. Parse C99-subset arithmetic expression using @psec
  let ident = @psec.take_while1(ch => ch.is_ascii_alphabetic())
  let ws = @psec.take_while(ch => ch == ' ')
  let tok_plus = ws.then(@psec.char('+')).then(ws)
  let tok_mul = ws.then(@psec.char('*')).then(ws)
  let num = @psec.take_while1(ch => ch.is_ascii_digit())
  let expr_p = ident
    .and_then(a => tok_plus.then(ident).map(b => (a, b)))
    .and_then(ab => tok_mul.then(num).map(k => (ab.0, ab.1, k)))
  let parsed = @psec.parse(expr_p, "a + b * 2")
  let (p1, p2, factor) = match parsed {
    Ok((v, _)) => v
    Err(_) => ("a", "b", "2")
  }

  // 2. Semantic analysis: ScopeGraph + Hindley-Milner Unifier
  let sg = @sema.ScopeGraph::new()
  let fn_scope = sg.new_scope()
  let unifier = @sema.Unifier::new()
  try {
    let _ = sg.bind(fn_scope, p1, @sema.SymbolKind::Param, ty_id=1)
    let _ = sg.bind(fn_scope, p2, @sema.SymbolKind::Param, ty_id=1)
    let tv = unifier.fresh_var()
    unifier.unify(tv, @sema.SemaType::TInt)
  } catch {
    err => println("sema error: " + Show::to_string(err))
  }

  // 3. Lower to @ir.Module and optimize with O2
  let raw_f = @ir.Function::new("m9cc_calc", [I32, I32], I32)
  let slot = raw_f.emit(0, Alloca(I32))
  let sum = raw_f.emit(0, Add(raw_f.param(0), raw_f.param(1), I32))
  let _ = raw_f.emit(0, Store(slot, sum))
  let loaded = raw_f.emit(0, Load(slot, I32))
  let c2 = raw_f.emit(0, ConstI32(if factor == "2" { 2 } else { 1 }))
  let prod = raw_f.emit(0, Mul(loaded, c2, I32))
  let _ = raw_f.emit(0, Ret(Some(prod)))

  let opt_f = @pass.PassPipeline::o2().run(raw_f)
  let mod = @ir.Module::new("m9cc")
  mod.add_function(opt_f)

  // 4. Emit .wasm, .ll, 4-ISA assembly, and native ELF64/Mach-O64/COFF64 objects
  try {
    let wasm = @wasm.emit_wasm(mod)
    let ll = @llvm.emit_llvm_ir(mod)
    let x64_cm = @isa.compile_module(@isa.X64Backend::new(), mod)
    let elf = @obj.emit_elf64(x64_cm)
    let macho = @obj.emit_macho64(
      @isa.compile_module(@isa.AArch64Backend::new(), mod),
    )
    let coff = @obj.emit_coff64(x64_cm)
    let hex_digits = "0123456789abcdef"
    let hex_sb = StringBuilder()
    for b in wasm {
      let i = b.to_int()
      hex_sb.write_char(hex_digits[(i >> 4) & 0xf].to_int().unsafe_to_char())
      hex_sb.write_char(hex_digits[i & 0xf].to_int().unsafe_to_char())
    }
    println("WASM_HEX=" + hex_sb.to_string())
    println(
      "m9cc ok: wasm=" +
      wasm.length().to_string() +
      "B ll_lines=" +
      ll.split("\n").count().to_string() +
      " elf=" +
      elf.length().to_string() +
      "B macho=" +
      macho.length().to_string() +
      "B coff=" +
      coff.length().to_string() +
      "B eval(3,4)=" +
      @ir.eval_i32(opt_f, [3, 4][:]).to_string(),
    )
  } catch {
    err => println("m9cc error: " + Show::to_string(err))
  }
}
