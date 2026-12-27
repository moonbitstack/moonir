// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn slp_binop_kind(inst : @ir.Inst) -> (Int32, Int32, Int32)? {
  match inst {
    Add(a, b, I32) => Some((0, a, b))
    Sub(a, b, I32) => Some((1, a, b))
    Mul(a, b, I32) => Some((2, a, b))
    BitAnd(a, b, I32) => Some((3, a, b))
    BitOr(a, b, I32) => Some((4, a, b))
    BitXor(a, b, I32) => Some((5, a, b))
    _ => None
  }
}

///|
fn make_v128_binop(kind : Int32, va : Int32, vb : Int32) -> @ir.Inst {
  match kind {
    0 => Add(va, vb, V128)
    1 => Sub(va, vb, V128)
    2 => Mul(va, vb, V128)
    3 => BitAnd(va, vb, V128)
    4 => BitOr(va, vb, V128)
    _ => BitXor(va, vb, V128)
  }
}

///|
/// Superword-Level Parallelism (`SLP`) auto-vectorizer: packs 4 independent
/// isomorphic `I32` binary ops into a single `V128` 4-lane vector instruction.
pub struct SlpPass {
  dummy : Unit
}

///|
pub fn SlpPass::new() -> SlpPass {
  { dummy: (), }
}

///|
pub impl Pass for SlpPass with fn name(_self) {
  "slp"
}

///|
pub impl Pass for SlpPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  for b = 0; b < func.blocks.length(); b = b + 1 {
    let insts = func.blocks[b].insts
    let n = insts.length()
    let used_in_bundle : Array[Bool] = Array::make(n, false)
    let deferred : Array[Bool] = Array::make(n, false)
    let bundles : Map[Int32, (Int32, Array[Int32])] = Map([])
    for i0 = 0; i0 < n; i0 = i0 + 1 {
      if used_in_bundle[i0] {
        continue
      }
      match slp_binop_kind(func.inst_at(insts[i0])) {
        Some((k0, _, _)) => {
          let group : Array[Int32] = [i0]
          let group_vids : Map[Int32, Bool] = Map([])
          group_vids[insts[i0]] = true
          let mut blocked = false
          for j = i0 + 1; j < n && group.length() < 4; j = j + 1 {
            for op in func.inst_at(insts[j]).operands() {
              if group_vids.contains(op) {
                blocked = true
                break
              }
            }
            if blocked {
              break
            }
            if !used_in_bundle[j] {
              match slp_binop_kind(func.inst_at(insts[j])) {
                Some((kj, _, _)) if kj == k0 => {
                  group.push(j)
                  group_vids[insts[j]] = true
                }
                _ => ()
              }
            }
          }
          if group.length() == 4 {
            for m = 0; m < 4; m = m + 1 {
              used_in_bundle[group[m]] = true
              if m < 3 {
                deferred[group[m]] = true
              }
            }
            bundles[group[3]] = (k0, group)
          }
        }
        None => ()
      }
    }
    for i = 0; i < n; i = i + 1 {
      if deferred[i] {
        continue
      }
      match bundles.get(i) {
        Some((kind, group)) => {
          let vids : Array[Int32] = []
          let as_ : Array[Int32] = []
          let bs_ : Array[Int32] = []
          for idx in group {
            let vid = insts[idx]
            vids.push(vid)
            match slp_binop_kind(remap_inst(func.inst_at(vid), remap)) {
              Some((_, a, b_op)) => {
                as_.push(a)
                bs_.push(b_op)
              }
              None => ()
            }
          }
          let va = out.emit(b, VecPack4(as_[0], as_[1], as_[2], as_[3]))
          let vb = out.emit(b, VecPack4(bs_[0], bs_[1], bs_[2], bs_[3]))
          let vr = out.emit(b, make_v128_binop(kind, va, vb))
          for lane = 0; lane < 4; lane = lane + 1 {
            remap[vids[lane]] = out.emit(b, VecLane(vr, lane))
          }
        }
        None => {
          let vid = insts[i]
          let inst = remap_inst(func.inst_at(vid), remap)
          remap[vid] = out.emit(b, inst)
        }
      }
    }
  }
  out
}
