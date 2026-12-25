name = "moonbitstack/moonir"

version = "0.2.1"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonir"

license = "Apache-2.0"

keywords = [
  "ir",
  "ssa",
  "compiler",
  "wasm",
  "llvm",
  "egraph",
  "codegen",
  "cranelift",
  "mlir",
  "qbe",
]

description = "Portable SSA compiler intermediate representation, e-graph optimisation passes, Wasm binary & LLVM IR emitters, and baseline ISA codegen for MoonBit."

import {
  "moonbitstack/moongraph@0.4.1",
  "moonbitstack/moonknob@0.4.0",
  "moonbitstack/moonnum@0.5.0",
  "moonbitstack/moonstl@0.7.1",
  "moonbitstack/moonvar@0.4.0",
  "moonbitstack/moonpsec@0.4.0",
  "moonbitstack/moonsync@0.3.1",
}

source = "src"
