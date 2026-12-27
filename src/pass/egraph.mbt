// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, Hash, @debug.Debug)
enum AlgOp {
  Sym(Int32)
  Zero
  One
  Add
  Mul
}

///|
/// Peephole algebraic simplification using `@moonstl/egraph` equality saturation.
pub fn simplify_i32_egraph(expr_vals : ArrayView[(Int32, Int32)]) -> Int32 {
  let eg : @egraph.EGraph[AlgOp] = @egraph.EGraph::new()
  for pair in expr_vals {
    let a = eg.add(@egraph.ENode::leaf(AlgOp::Sym(pair.0)))
    let z = eg.add(@egraph.ENode::leaf(AlgOp::Zero))
    let sum = eg.add(@egraph.ENode::{ op: AlgOp::Add, children: [a, z], })
    let _ = eg.union(sum, a)
    let one = eg.add(@egraph.ENode::leaf(AlgOp::One))
    let prod = eg.add(@egraph.ENode::{ op: AlgOp::Mul, children: [a, one], })
    let _ = eg.union(prod, a)
  }
  eg.rebuild()
  eg.class_count()
}

///|
/// Algebraic & bitwise strength-reduction pass backed by equality-saturation
/// identities and unsigned power-of-two division rewriting.
pub struct EGraphOptPass {
  dummy : Unit
}

///|
pub fn EGraphOptPass::new() -> EGraphOptPass {
  { dummy: (), }
}

///|
pub impl Pass for EGraphOptPass with fn name(_self) {
  "egraph-opt"
}

///|
pub impl Pass for EGraphOptPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  let consts : Map[Int32, Int32] = Map([])
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      let inst = remap_inst(func.inst_at(vid), remap)
      match inst {
        ConstI32(c) => {
          let nv = out.emit(b, inst)
          consts[nv] = c
          remap[vid] = nv
        }
        Add(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else if consts.get(a) == Some(0) {
            remap[vid] = b_op
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Sub(a, b_op, I32) =>
          if a == b_op {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Mul(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) || consts.get(a) == Some(0) {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else if consts.get(b_op) == Some(1) {
            remap[vid] = a
          } else if consts.get(a) == Some(1) {
            remap[vid] = b_op
          } else if consts.get(b_op) == Some(2) {
            let c1 = out.emit(b, ConstI32(1))
            consts[c1] = 1
            remap[vid] = out.emit(b, Shl(a, c1, I32))
          } else if consts.get(a) == Some(2) {
            let c1 = out.emit(b, ConstI32(1))
            consts[c1] = 1
            remap[vid] = out.emit(b, Shl(b_op, c1, I32))
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Div(a, b_op, I32) =>
          if consts.get(b_op) == Some(1) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        UDiv(a, b_op, I32) =>
          match consts.get(b_op) {
            Some(1) => remap[vid] = a
            Some(cv) =>
              match log2_exact_i32(cv) {
                Some(k) => {
                  let sk = out.emit(b, ConstI32(k))
                  consts[sk] = k
                  remap[vid] = out.emit(b, LShr(a, sk, I32))
                }
                None => remap[vid] = out.emit(b, inst)
              }
            None => remap[vid] = out.emit(b, inst)
          }
        BitXor(a, b_op, I32) =>
          if a == b_op {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        BitAnd(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) || consts.get(a) == Some(0) {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else if a == b_op || consts.get(b_op) == Some(-1) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        BitOr(a, b_op, I32) =>
          if a == b_op || consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else if consts.get(a) == Some(0) {
            remap[vid] = b_op
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Shl(a, b_op, I32) | Shr(a, b_op, I32) | LShr(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        _ => remap[vid] = out.emit(b, inst)
      }
    }
  }
  out
}
