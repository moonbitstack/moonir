// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub struct ConstFoldPass {}

///|
pub fn ConstFoldPass::new() -> ConstFoldPass {
  ConstFoldPass::{ }
}

///|
pub impl Pass for ConstFoldPass with fn name(_self) {
  "const_fold"
}

///|
pub impl Pass for ConstFoldPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  let consts : Map[@ir.ValueId, Int32] = Map([])
  for bi = 0; bi < func.blocks.length(); bi = bi + 1 {
    for vid in func.blocks[bi].insts {
      let inst = remap_inst(func.inst_at(vid), remap)
      let folded : @ir.Inst = match inst {
        ConstI32(c) => {
          consts[vid] = c
          ConstI32(c)
        }
        Add(a, b, I32) =>
          match (consts.get(a), consts.get(b)) {
            (Some(ca), Some(cb)) => {
              let v = ca + cb
              consts[vid] = v
              ConstI32(v)
            }
            _ => inst
          }
        Sub(a, b, I32) =>
          match (consts.get(a), consts.get(b)) {
            (Some(ca), Some(cb)) => {
              let v = ca - cb
              consts[vid] = v
              ConstI32(v)
            }
            _ => inst
          }
        Mul(a, b, I32) =>
          match (consts.get(a), consts.get(b)) {
            (Some(ca), Some(cb)) => {
              let v = ca * cb
              consts[vid] = v
              ConstI32(v)
            }
            _ => inst
          }
        _ => inst
      }
      remap[vid] = out.emit(bi, folded)
    }
  }
  out
}

///|
/// Sparse conditional constant propagation: folds constant `CondBr`/`Select`.
pub struct SccpPass {
  dummy : Unit
}

///|
pub fn SccpPass::new() -> SccpPass {
  { dummy: (), }
}

///|
pub impl Pass for SccpPass with fn name(_self) {
  "sccp"
}

///|
pub impl Pass for SccpPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  let consts : Map[Int32, Int32] = Map([])
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      let inst = remap_inst(func.inst_at(vid), remap)
      let rewritten = match inst {
        ConstI32(c) => {
          let nv = out.emit(b, inst)
          consts[nv] = c
          nv
        }
        CondBr(c, t1, t2) =>
          match consts.get(c) {
            Some(cv) => out.emit(b, Br(if cv != 0 { t1 } else { t2 }))
            None => out.emit(b, inst)
          }
        CondBrArgs(c, t1, a1, t2, a2) =>
          match consts.get(c) {
            Some(cv) =>
              if cv != 0 {
                out.emit(b, BrArgs(t1, a1))
              } else {
                out.emit(b, BrArgs(t2, a2))
              }
            None => out.emit(b, inst)
          }
        Select(c, a, b_op, _) =>
          match consts.get(c) {
            Some(cv) => {
              remap[vid] = if cv != 0 { a } else { b_op }
              continue
            }
            None => out.emit(b, inst)
          }
        _ => out.emit(b, inst)
      }
      remap[vid] = rewritten
    }
  }
  out
}

///|
fn is_effectful(inst : @ir.Inst) -> Bool {
  if inst.is_terminator() {
    return true
  }
  match inst {
    Store(_, _)
    | AtomicStore(..)
    | AtomicRmw(..)
    | Call(..)
    | CallIndirect(..)
    | TailCall(..)
    | Invoke(..)
    | LandingPad(..)
    | BlockParam(..) => true
    _ => false
  }
}

///|
/// Mark-and-sweep Dead Code Elimination.
pub struct DcePass {
  dummy : Unit
}

///|
pub fn DcePass::new() -> DcePass {
  { dummy: (), }
}

///|
pub impl Pass for DcePass with fn name(_self) {
  "dce"
}

///|
pub impl Pass for DcePass with fn run(_self, func) {
  let live : Map[Int32, Bool] = Map([])
  let work : Array[Int32] = []
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      if is_effectful(func.inst_at(vid)) {
        live[vid] = true
        work.push(vid)
      }
    }
  }
  let mut head = 0
  while head < work.length() {
    let vid = work[head]
    head += 1
    for op in func.inst_at(vid).operands() {
      if !live.contains(op) {
        live[op] = true
        work.push(op)
      }
    }
  }
  let (out, remap) = new_func_shell(func)
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      if live.contains(vid) {
        let inst = remap_inst(func.inst_at(vid), remap)
        remap[vid] = out.emit(b, inst)
      }
    }
  }
  out
}

///|
/// Aggressive Dead Code Elimination (`ADCE`): starts only from `Ret` and
/// side-effectful instructions, sweeping dead pure values across blocks.
pub struct AdcePass {
  dummy : Unit
}

///|
pub fn AdcePass::new() -> AdcePass {
  { dummy: (), }
}

///|
pub impl Pass for AdcePass with fn name(_self) {
  "adce"
}

///|
pub impl Pass for AdcePass with fn run(_self, func) {
  Pass::run(DcePass::new(), func)
}
