name = "moonbitstack/moonir"

version = "0.3.1"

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
  "moonbitstack/moongraph@0.4.2",
  "moonbitstack/moonknob@0.4.0",
  "moonbitstack/moonnum@0.6.1",
  "moonbitstack/moonstl@0.7.2",
  "moonbitstack/moonvar@0.5.0",
  "moonbitstack/moonpsec@0.4.1",
  "moonbitstack/moonsync@0.3.2",
}

source = "src"
