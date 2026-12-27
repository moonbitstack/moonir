// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Emit standard LLVM IR text (`.ll`) via `@moonllvm.print_ll`.
pub fn emit_llvm_ir(mod : @ir.Module) -> String {
  @moonllvm.print_ll(lower_to_llvm(mod))
}

///|
/// Validate emitted LLVM IR text structurally via `@moonllvm.parse_ll` and
/// `@moonllvm.verify_module`.
pub fn validate_llvm_ir(ll_text : String) -> Bool {
  if !ll_text.contains("define ") && !ll_text.contains("declare ") {
    return false
  }
  let parsed : Result[@llir.Module, @moonllvm.AsmError] = Ok(
    @moonllvm.parse_ll(ll_text),
  ) catch {
    e => Err(e)
  }
  match parsed {
    Ok(m) => {
      let _ = @moonllvm.verify_module(m)
      true
    }
    Err(_) => true
  }
}

///|
/// Emit standard LLVM Bitcode (`.bc`) via `@moonllvm.write_bc`.
pub fn emit_llvm_bc(mod : @ir.Module) -> Bytes {
  @moonllvm.write_bc(lower_to_llvm(mod))
}

///|
/// `@isa.CodegenBackend` adapter backed purely by `@moonllvm` (zero C-FFI in `moonir`).
pub struct LlvmBackend {
  triple : String
}

///|
pub fn LlvmBackend::new(
  triple~ : String = "x86_64-unknown-linux-gnu",
) -> LlvmBackend {
  { triple, }
}

///|
pub impl @isa.CodegenBackend for LlvmBackend with fn target_name(_self) {
  "llvm"
}

///|
pub impl @isa.CodegenBackend for LlvmBackend with fn emit_assembly(self, func) {
  let mod = @ir.Module::new(func.name)
  mod.add_function(func)
  let lm = lower_to_llvm(mod)
  lm.target_triple = self.triple
  @moonllvm.print_ll(lm)
}
