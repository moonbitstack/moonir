<p align="center">
  <img src="docs/assets/logo.svg" width="96" height="96" alt="moonir logo: a hand-brushed ir with a red-pencil dot and underline on a torn, ruled listing slip">
</p>

<h1 align="center">moonir</h1>

<p align="center">
  <a href="https://moonbitstack.github.io/moonir/"><b>Website</b></a> &middot;
  <a href="https://moonbitstack.github.io/moonir/guide.html"><b>Guide</b></a> &middot;
  <a href="https://moonbitstack.github.io/moonir/api.html"><b>API reference</b></a> &middot;
  <a href="https://moonbitstack.github.io/moonir/workbench.html"><b>Workbench</b></a> &middot;
  <a href="https://mooncakes.io/docs/moonbitstack/moonir"><b>Mooncakes</b></a>
</p>

<p align="center">
  Portable SSA compiler backend for MoonBit: typed IR, semantic analysis,<br>
  optimisation passes, a register VM, Wasm and LLVM IR emitters, four-ISA codegen, and native objects.
</p>

## Packages

| Package | Responsibility |
| :---: | :--- |
| `moonir` | Facade re-exporting the shared surface (`eval_module_i32`, `PassPipeline`, `emit_wasm`, `emit_llvm_ir`, `verify_regalloc` and aliases) |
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

## Documentation

- **Website**: the listing-deck home page introduces the package map and runs the compiled engine live.
- **Guide**: seven runnable chapters with real printouts cover IR construction, the pass pipeline, semantic analysis, emission, the VM, codegen and objects, and the tiered JIT.
- **API reference**: every exported type, function, method and trait across all eleven packages, generated from the compiler interface files.
- **Workbench**: edit an SSA deck in the browser, flip the seven pass switches, and compare CFG, LLVM IR, Wasm bytes and register allocation.

## Consistency & Performance

| Component | Reference | Result |
| :---: | :---: | :---: |
| `emit_wasm` / `02-m9cc` | V8 `WebAssembly.validate` & `instantiate` | Exact parity (`48 B` `add_mul`, `m9cc_calc(a, b) == (a + b) * 2`) |
| `pass` rewrites | Alive2 Z3 `BitVec(32)` + Granlund-Montgomery `Int` | 10/10 proved `unsat` across all $2^{32}$ inputs |
| `PassPipeline::o2` | `moon bench --target native` | `14.31 µs` mean |
| `RegisterVm fib(12)` | `moon bench --target native` | `193.61 µs` mean |

## Licence

Apache-2.0. See [LICENSE](LICENSE).
