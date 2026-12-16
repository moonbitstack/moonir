name = "moonbitstack/moonir"

version = "0.1.2"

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
  "moonbit",
]

description = "Portable SSA compiler intermediate representation, e-graph optimisation passes, Wasm binary & LLVM IR emitters, and baseline ISA codegen for MoonBit."

import {
  "moonbitstack/moongraph@0.3.4",
  "moonbitstack/moonknob@0.3.1",
  "moonbitstack/moonnum@0.4.2",
  "moonbitstack/moonstl@0.6.0",
  "moonbitstack/moonvar@0.3.5",
  "moonbitstack/moonpsec@0.3.1",
  "moonbitstack/moonsync@0.2.0",
}

source = "src"
