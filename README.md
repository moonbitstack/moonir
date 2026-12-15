# moonir

Portable SSA compiler intermediate representation (`moonstl/seq.Arena`), semantic & static analysis (`sema`), `moonstl/egraph` optimisation passes (`O0`–`O3`), register VM (`vm`), bidirectional WebAssembly binary & LLVM IR `.ll` emitters, 4-ISA codegen + `TieredJit` (`isa`), zero-dependency `ELF64`/`Mach-O 64`/`PE-COFF64` + DWARF v5 object emission (`obj`), and `inkwell`-style LLVM driver (`drivers/llvm`) for MoonBit.

## Packages

| Package | Responsibility |
| :---: | :--- |
| `ir` | Arena-backed SSA CFG (`Module`, `Function`, `BasicBlock`, `Inst`), `SourceSpan`, `ExternFunc`, `GlobalData`, `verify_function`, `eval_i32`, `eval_module_i32` |
| `sema` | `Lattice` + Kildall `solve_dataflow`, Spoofax `ScopeGraph`, Hindley-Milner `Unifier`, Maranget `check_exhaustive`, `DatalogDb`, Salsa `QueryDb` |
| `pass` | `Pass` trait, `compute_dominators`, `Mem2RegPass`, `ConstFoldPass`, `SccpPass`, `GvnPass`, `EGraphOptPass`, `LicmPass`, `DcePass`, `inline_small_functions`, `O0`–`O3` |
| `vm` | `HostEnv` trait, `RegisterVm` with `Fuel` metering & safepoints, `DebugSession` |
| `wasm` | Bidirectional WebAssembly binary `.wasm` emitter (`emit_wasm`) & lifter (`decode_wasm`) |
| `ll` | Portable LLVM IR `.ll` emitter (`emit_llvm_ir`) & structural validator (`validate_llvm_ir`) |
| `isa` | `CodegenBackend` (`X64Backend`, `AArch64Backend`, `RiscV64Backend`, `LoongArch64Backend`), `compile_module`, `verify_regalloc`, `TieredJit` |
| `obj` | Zero-dependency `emit_elf64`, `emit_macho64`, `emit_coff64`, and `emit_dwarf_line` (DWARF v5) |
| `drivers/llvm` | `inkwell`-style `LlvmContext`, `LlvmModule`, `LlvmBuilder` |
| `laws` | Formally proved SSA, RegAlloc, ELF64, and VM fuel invariants (`moon prove`) |

## Quick Start

```mbt
test "readme quick start" {
  let f = @moonir.Function::new("id", [I32], I32)
  let _ = f.emit(0, Ret(Some(f.param(0))))
  let mod = @moonir.Module::new("m")
  mod.add_function(f)
  let wasm = @moonir.emit_wasm(mod)
  let lifted = @moonir.decode_wasm(wasm[:])
  assert_eq(@moonir.eval_module_i32(lifted, "id", [7][:]), 7)
}
```

## Consistency & Performance

| Component | Reference | Result |
| :---: | :---: | :---: |
| `emit_wasm` / `02-m9cc` | V8 `WebAssembly.validate` & `instantiate` | Exact parity (`48 B` `add_mul`, `m9cc_calc(a, b) == (a + b) * 2`) |
| `pass` rewrites | Alive2 Z3 `BitVec(32)` + Granlund-Montgomery `Int` | 10/10 proved `unsat` across all $2^{32}$ inputs |
| `PassPipeline::o2` | `moon bench --target native` | `14.31 µs` mean |
| `RegisterVm fib(12)` | `moon bench --target native` | `193.61 µs` mean |

## Licence

Apache-2.0. See [LICENSE](LICENSE).
