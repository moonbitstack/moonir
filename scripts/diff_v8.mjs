/**
 * Multi-way V8 differential test for moonir:
 * 1. Validates and executes the 48-byte `add_mul` reference binary in V8.
 * 2. Invokes `moon run src/examples/02-m9cc --target native`, extracts WASM_HEX,
 *    validates via `WebAssembly.validate`, instantiates, and verifies numerical
 *    parity against expected C99 semantics `2 * (a + b)`.
 */

import { execSync } from "node:child_process";
import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function hexToBytes(hex) {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

// 1. Validate & run reference 48-byte `add_mul` binary
const refHex =
  "0061736d0100000001070160027f7f017f03020100070b01076164645f6d756c00000a0c010a00200020016a41026c0b";
const refBytes = hexToBytes(refHex);
assert.equal(WebAssembly.validate(refBytes), true, "ref add_mul failed WebAssembly.validate");
const refInst = new WebAssembly.Instance(new WebAssembly.Module(refBytes));
assert.equal(refInst.exports.add_mul(3, 4), 14);
assert.equal(refInst.exports.add_mul(-5, 12), 14);
console.log("[V8 PASS] add_mul 48B validated and executed");

// 2. Run 02-m9cc and validate/execute its emitted .wasm in V8
const out = execSync("moon run src/examples/02-m9cc --target native", {
  cwd: ROOT,
  encoding: "utf8",
});
const m = out.match(/WASM_HEX=([0-9a-f]+)/);
assert.ok(m, `Expected WASM_HEX in 02-m9cc output:\n${out}`);
const m9Bytes = hexToBytes(m[1]);
assert.equal(WebAssembly.validate(m9Bytes), true, "m9cc wasm failed WebAssembly.validate");
const m9Inst = new WebAssembly.Instance(new WebAssembly.Module(m9Bytes));
for (const [a, b] of [
  [3, 4],
  [10, 5],
  [-2, 9],
  [0, 0],
]) {
  assert.equal(m9Inst.exports.m9cc_calc(a, b), (a + b) * 2);
}
console.log("[V8 PASS] 02-m9cc emitted .wasm validated and parity-checked in V8");

// 3. Run 03-m3wm and validate/execute its .wasm in V8
const m3Out = execSync("moon run src/examples/03-m3wm --target native", {
  cwd: ROOT,
  encoding: "utf8",
});
const m3Match = m3Out.match(/WASM_M3WM_HEX=([0-9a-f]+)/);
assert.ok(m3Match, `Expected WASM_M3WM_HEX in 03-m3wm output:\n${m3Out}`);
const m3Bytes = hexToBytes(m3Match[1]);
assert.equal(WebAssembly.validate(m3Bytes), true, "m3wm wasm failed WebAssembly.validate");
const m3Inst = new WebAssembly.Instance(new WebAssembly.Module(m3Bytes));
for (const [a, b] of [
  [2, 5],
  [10, 4],
  [5, 6],
  [-3, 7],
]) {
  assert.equal(m3Inst.exports.wasm_add_mul(a, b), (a + b) * 3);
}
console.log("[V8 PASS] 03-m3wm .wasm validated and parity-checked in V8");
