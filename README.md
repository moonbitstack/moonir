# moonir

Portable SSA compiler intermediate representation (`moonstl/seq.Arena`), `moonstl/egraph` optimisation passes, standard WebAssembly binary & LLVM IR `.ll` emitters, and baseline ISA codegen for MoonBit.

## Packages

| Package | Responsibility |
| :---: | :--- |
| `ir` | Arena-backed SSA CFG (`Module`, `Function`, `BasicBlock`, `Inst`), `verify_function`, `eval_i32` |
| `pass` | `Pass` trait, `compute_dominators`, `ConstFoldPass`, `simplify_i32_egraph`, `PassPipeline` |
| `wasm` | Standard WebAssembly binary `.wasm` emitter (`moonvar/leb128`) |
| `ll` | Portable LLVM IR `.ll` text emitter |
| `isa` | `CodegenBackend` trait, linear-scan `allocate_registers`, `X64Backend`, `AArch64Backend`, `RiscV64Backend` |
| `laws` | Formally proved SSA & Wasm invariants (`moon prove`) |

## Quick Start

```mbt
test "readme quick start" {
  let f = @moonir.Function::new("id", [I32], I32)
  let _ = f.emit(0, Ret(Some(f.param(0))))
  let mod = @moonir.Module::new("m")
  mod.add_function(f)
  let wasm = @moonir.emit_wasm(mod)
  assert_true(wasm.length() > 8)
}
```

## Consistency

| Component | Reference | Error |
| :---: | :---: | :---: |
| `emit_wasm` binary output | V8 `WebAssembly.validate` & `instantiate` | Exact byte-for-byte (`48 B`, `add_mul(3, 4) == 14`) |

## Licence

Apache-2.0. See [LICENSE](LICENSE).
