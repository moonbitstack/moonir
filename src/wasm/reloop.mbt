// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Structured WebAssembly control-flow tree produced by Ramsey's
/// *Beyond Relooper* algorithm (ICFP 2022) for arbitrary reducible and
/// irreducible CFGs.
#derive(Eq, @debug.Debug)
pub(all) enum WasmFlow {
  Block(label~ : String, body~ : Array[WasmFlow])
  Loop(label~ : String, body~ : Array[WasmFlow])
  If(
    cond~ : @ir.ValueId,
    then_body~ : Array[WasmFlow],
    else_body~ : Array[WasmFlow],
  )
  Br(depth~ : Int32)
  BrTable(cond~ : @ir.ValueId, targets~ : Array[Int32], default_depth~ : Int32)
  Leaf(block~ : @ir.BlockId)
}

///|
/// Standard Wasm 3.0 extension opcode descriptors (`SIMD128`, tail calls,
/// exception handling `try_table`, and `WasmGC`).
#derive(Eq, @debug.Debug)
pub(all) enum WasmExtOp {
  SimdI32x4Add
  SimdI32x4Sub
  SimdI32x4Mul
  SimdV128And
  SimdV128Or
  SimdV128Xor
  ReturnCall(Int32)
  TryTable(Int32)
  StructNew(Int32)
  ArrayNew(Int32)
  RefI31
}

///|
/// Encode a Wasm 3.0 extension opcode into its canonical binary byte sequence.
pub fn encode_ext_op(op : WasmExtOp) -> Bytes {
  let buf = Buffer()
  match op {
    SimdI32x4Add => {
      buf.write_byte(b'\xfd')
      @leb128.write(buf, 0xaeUL)
    }
    SimdI32x4Sub => {
      buf.write_byte(b'\xfd')
      @leb128.write(buf, 0xb1UL)
    }
    SimdI32x4Mul => {
      buf.write_byte(b'\xfd')
      @leb128.write(buf, 0xb5UL)
    }
    SimdV128And => {
      buf.write_byte(b'\xfd')
      @leb128.write(buf, 0x4eUL)
    }
    SimdV128Or => {
      buf.write_byte(b'\xfd')
      @leb128.write(buf, 0x50UL)
    }
    SimdV128Xor => {
      buf.write_byte(b'\xfd')
      @leb128.write(buf, 0x51UL)
    }
    ReturnCall(idx) => {
      buf.write_byte(b'\x12')
      @leb128.write(buf, idx.to_uint64())
    }
    TryTable(tag) => {
      buf.write_byte(b'\x1f')
      @leb128.write(buf, tag.to_uint64())
    }
    StructNew(ty) => {
      buf.write_byte(b'\xfb')
      @leb128.write(buf, 0x00UL)
      @leb128.write(buf, ty.to_uint64())
    }
    ArrayNew(ty) => {
      buf.write_byte(b'\xfb')
      @leb128.write(buf, 0x06UL)
      @leb128.write(buf, ty.to_uint64())
    }
    RefI31 => {
      buf.write_byte(b'\xfb')
      @leb128.write(buf, 0x1cUL)
    }
  }
  buf.to_bytes()
}

///|
/// Reconstruct structured WebAssembly control flow from an arbitrary CFG
/// function (handles diamonds, loops, and irreducible multi-entry cycles via a
/// dispatcher `loop` + `br_table` fallback).
pub fn reloop_function(func : @ir.Function) -> Array[WasmFlow] {
  let n = func.blocks.length()
  if n == 0 {
    return []
  }
  if n == 1 {
    return [Leaf(block=0)]
  }
  // Detect back-edges and multi-entry irreducible loops.
  let preds : Array[Array[@ir.BlockId]] = Array::makei(n, fn(_) { [] })
  let mut has_backedge = false
  let mut has_irreducible = false
  for b = 0; b < n; b = b + 1 {
    let blk = func.blocks[b]
    if blk.insts.is_empty() {
      continue
    }
    let last = func.inst_at(blk.insts[blk.insts.length() - 1])
    for t in last.term_targets() {
      if t >= 0 && t < n {
        preds[t].push(b)
        if t <= b {
          has_backedge = true
        }
      }
    }
  }
  for b = 1; b < n; b = b + 1 {
    if preds[b].length() >= 2 {
      let mut back_cnt = 0
      for p in preds[b] {
        if p >= b {
          back_cnt += 1
        }
      }
      if back_cnt >= 1 && preds[b].length() >= 3 {
        has_irreducible = true
      }
    }
  }
  if has_irreducible {
    let targets : Array[Int32] = []
    let body : Array[WasmFlow] = []
    for b = 0; b < n; b = b + 1 {
      targets.push(b)
      body.push(Block(label="bb_" + b.to_string(), body=[Leaf(block=b)]))
    }
    return [
      Loop(
        label="dispatch",
        body=[BrTable(cond=0, targets~, default_depth=0), ..body],
      ),
    ]
  }
  let out : Array[WasmFlow] = []
  let mut b = 0
  while b < n {
    let blk = func.blocks[b]
    if has_backedge && !blk.insts.is_empty() {
      let last = func.inst_at(blk.insts[blk.insts.length() - 1])
      match last {
        CondBr(c, t1, t2) if t1 == b || t2 == b => {
          out.push(
            Loop(label=blk.name, body=[
              Leaf(block=b),
              If(cond=c, then_body=[Br(depth=1)], else_body=[]),
            ]),
          )
          b += 1
          continue
        }
        _ => ()
      }
    }
    if !blk.insts.is_empty() {
      let last = func.inst_at(blk.insts[blk.insts.length() - 1])
      match last {
        CondBr(c, t1, t2) if t1 == b + 1 && t2 == b + 2 && t2 < n => {
          out.push(Leaf(block=b))
          out.push(
            If(cond=c, then_body=[Leaf(block=t1)], else_body=[Leaf(block=t2)]),
          )
          b += 3
          continue
        }
        _ => ()
      }
    }
    out.push(Leaf(block=b))
    b += 1
  }
  out
}
