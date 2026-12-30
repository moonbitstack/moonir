name = "moonbitstack/moonir"

version = "0.4.1"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonir"

license = "Apache-2.0"

keywords = [
  "ir",
  "ssa",
  "compiler",
  "wasm",
  "wat",
  "llvm",
  "egraph",
  "codegen",
  "cranelift",
  "mlir",
  "qbe",
  "isle",
  "regalloc",
  "alive2",
  "memoryssa",
  "polonius",
  "jit",
  "elf",
  "macho",
  "coff",
  "dwarf",
]

description = "Portable SSA compiler intermediate representation, MLIR regions, e-graph & Alive2 optimisation passes, register VM, bidirectional Wasm/WAT, moonllvm bridge, and four-ISA native codegen/JIT/object backend."

import {
  "moonbitstack/moongraph@0.5.1",
  "moonbitstack/moonknob@0.5.1",
  "moonbitstack/moonllvm@0.1.0",
  "moonbitstack/moonnum@0.7.1",
  "moonbitstack/moonpsec@0.5.1",
  "moonbitstack/moonstl@0.8.1",
  "moonbitstack/moonsync@0.4.1",
  "moonbitstack/moonvar@0.6.0",
}

source = "src"
