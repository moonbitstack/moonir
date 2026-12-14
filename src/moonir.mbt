///|
pub using @ir {
  eval_i32,
  verify_function,
  type BasicBlock,
  type BlockId,
  type Function,
  type Inst,
  type Module,
  type Refused,
  type Type,
  type ValueId,
}

///|
pub using @pass {
  compute_dominators,
  simplify_i32_egraph,
  trait Pass,
  type ConstFoldPass,
  type PassPipeline,
}

///|
pub using @wasm {emit_wasm}

///|
pub using @ll {emit_llvm_ir}

///|
pub using @isa {
  allocate_registers,
  trait CodegenBackend,
  type AArch64Backend,
  type RegAlloc,
  type RiscV64Backend,
  type X64Backend,
}
