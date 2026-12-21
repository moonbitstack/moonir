name = "moonbitstack/moonir"

version = "0.1.3"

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
  "moonbitstack/moongraph@0.3.6",
  "moonbitstack/moonknob@0.3.1",
  "moonbitstack/moonnum@0.4.3",
  "moonbitstack/moonstl@0.6.1",
  "moonbitstack/moonvar@0.3.5",
  "moonbitstack/moonpsec@0.3.1",
  "moonbitstack/moonsync@0.2.1",
}

source = "src"
