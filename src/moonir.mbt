///|
pub using @ir {
  eval_i32,
  eval_module_i32,
  verify_function,
  type BasicBlock,
  type BlockId,
  type ExternFunc,
  type Function,
  type GlobalData,
  type Inst,
  type Module,
  type Refused,
  type SourceSpan,
  type Type,
  type ValueId,
}

///|
pub using @pass {
  compute_dominators,
  inline_small_functions,
  simplify_i32_egraph,
  trait Pass,
  type ConstFoldPass,
  type DcePass,
  type EGraphOptPass,
  type GvnPass,
  type LicmPass,
  type Mem2RegPass,
  type PassConfig,
  type PassPipeline,
  type SccpPass,
  type SlpPass,
  type SroaPass,
}

///|
pub using @sema {
  check_exhaustive,
  solve_dataflow,
  trait Lattice,
  type ConstDomain,
  type DatalogDb,
  type IntervalDomain,
  type KnownBitsDomain,
  type QueryDb,
  type ScopeGraph,
  type SemaError,
  type SemaType,
  type Symbol,
  type SymbolKind,
  type TaintDomain,
  type Unifier,
}

///|
pub using @vm {
  trait HostEnv,
  type DebugSession,
  type DefaultHostEnv,
  type RegisterVm,
  type VmConfig,
  type VmError,
}

///|
pub using @wasm {decode_wasm, emit_wasm}

///|
pub using @ll {emit_llvm_ir, validate_llvm_ir}

///|
pub using @isa {
  allocate_registers,
  compile_module,
  verify_regalloc,
  trait CodegenBackend,
  type AArch64Backend,
  type CompiledModule,
  type FrameState,
  type LoongArch64Backend,
  type RegAlloc,
  type Reloc,
  type RiscV64Backend,
  type SymbolDef,
  type TieredJit,
  type X64Backend,
}

///|
pub using @obj {emit_coff64, emit_dwarf_line, emit_elf64, emit_macho64}
