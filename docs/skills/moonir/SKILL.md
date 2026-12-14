---
name: moonir
description: Portable SSA compiler IR, e-graph optimisation passes, Wasm/LLVM-IR emitters, and baseline ISA codegen for MoonBit.
---

# moonir

Use `moonbitstack/moonir` to build SSA IR functions, verify dominance/types, optimise via passes, and emit `.wasm` or `.ll`.

```mbt
test "skill ir" {
  let f = @moonir.Function::new("add1", [I32], I32)
  let one = f.emit(0, ConstI32(1))
  let sum = f.emit(0, Add(f.param(0), one, I32))
  let _ = f.emit(0, Ret(Some(sum)))
  assert_eq(@moonir.eval_i32(f, [41][:]), 42)
}
```
