---
name: moonir
description: Portable SSA compiler IR, semantic analysis, e-graph optimisation passes (O0-O3), register VM, bidirectional Wasm/LLVM-IR emitters, 4-ISA codegen/TieredJit, and ELF64/Mach-O/COFF object emission for MoonBit.
---

# moonir

Use `moonbitstack/moonir` to run semantic analysis (`sema`), build and optimise SSA IR (`ir` + `pass`), execute on `RegisterVm` (`vm`), round-trip `.wasm` (`wasm`), or emit `.ll`, 4-ISA assembly (`isa`), and native `ELF64`/`Mach-O`/`PE-COFF` objects (`obj`).

```mbt
test "skill ir and register vm" {
  let mod = @moonir.Module::new("skill")
  let f = @moonir.Function::new("add1", [I32], I32)
  let one = f.emit(0, ConstI32(1))
  let sum = f.emit(0, Add(f.param(0), one, I32))
  let _ = f.emit(0, Ret(Some(sum)))
  mod.add_function(f)
  let opt = @moonir.PassPipeline::o2().run(f)
  assert_eq(@moonir.eval_i32(opt, [41][:]), 42)
  let vm = @moonir.RegisterVm::new(mod)
  assert_eq(vm.call_i32("add1", [41][:]), 42)
}
```
