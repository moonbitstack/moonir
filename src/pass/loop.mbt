// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn is_pure_licm(inst : @ir.Inst) -> Bool {
  match inst {
    ConstI32(_)
    | ConstI64(_)
    | ConstF32(_)
    | ConstF64(_)
    | Add(_, _, _)
    | Sub(_, _, _)
    | Mul(_, _, _)
    | BitAnd(_, _, _)
    | BitOr(_, _, _)
    | BitXor(_, _, _)
    | Shl(_, _, _)
    | Shr(_, _, _)
    | LShr(_, _, _)
    | CmpLt(_, _, _)
    | CmpEq(_, _, _)
    | CmpLe(_, _, _)
    | CmpGt(_, _, _)
    | CmpNe(_, _, _)
    | CmpULt(_, _, _)
    | CmpULe(_, _, _)
    | Select(_, _, _, _) => true
    _ => false
  }
}

///|
/// Loop-Invariant Code Motion pass hoisting pure invariants to the preheader.
pub struct LicmPass {
  dummy : Unit
}

///|
pub fn LicmPass::new() -> LicmPass {
  { dummy: (), }
}

///|
pub impl Pass for LicmPass with fn name(_self) {
  "licm"
}

///|
pub impl Pass for LicmPass with fn run(_self, func) {
  let idom = compute_dominators(func)
  let n = func.blocks.length()
  let mut loop_hdr = -1
  let mut loop_tail = -1
  for b = 1; b < n; b = b + 1 {
    let blk = func.blocks[b]
    if blk.insts.is_empty() {
      continue
    }
    let last = func.inst_at(blk.insts[blk.insts.length() - 1])
    for t in term_targets(last) {
      if t > 0 && t <= b && idom[t] >= 0 && idom[t] < t {
        loop_hdr = t
        loop_tail = b
        break
      }
    }
    if loop_hdr >= 0 {
      break
    }
  }
  if loop_hdr < 0 {
    return func
  }
  let preheader = idom[loop_hdr]
  let in_loop_def : Map[Int32, Bool] = Map([])
  for b = loop_hdr; b <= loop_tail; b = b + 1 {
    for vid in func.blocks[b].insts {
      in_loop_def[vid] = true
    }
  }
  let hoisted : Map[Int32, Bool] = Map([])
  let mut changed = true
  while changed {
    changed = false
    for b = loop_hdr; b <= loop_tail; b = b + 1 {
      for vid in func.blocks[b].insts {
        if hoisted.contains(vid) {
          continue
        }
        let inst = func.inst_at(vid)
        if !is_pure_licm(inst) {
          continue
        }
        let mut all_inv = true
        for op in inst.operands() {
          if in_loop_def.contains(op) && !hoisted.contains(op) {
            all_inv = false
            break
          }
        }
        if all_inv {
          hoisted[vid] = true
          changed = true
        }
      }
    }
  }
  if hoisted.is_empty() {
    return func
  }
  let (out, remap) = new_func_shell(func)
  for b = 0; b < n; b = b + 1 {
    let blk = func.blocks[b]
    for i = 0; i < blk.insts.length(); i = i + 1 {
      let vid = blk.insts[i]
      let is_term = i == blk.insts.length() - 1
      if b == preheader && is_term {
        for lb = loop_hdr; lb <= loop_tail; lb = lb + 1 {
          for lvid in func.blocks[lb].insts {
            if hoisted.contains(lvid) {
              let linst = remap_inst(func.inst_at(lvid), remap)
              remap[lvid] = out.emit(b, linst)
            }
          }
        }
      }
      if b >= loop_hdr && b <= loop_tail && hoisted.contains(vid) {
        continue
      }
      let inst = remap_inst(func.inst_at(vid), remap)
      remap[vid] = out.emit(b, inst)
    }
  }
  out
}

///|
/// Induction Variable Strength Reduction (`IVSR`): replaces loop-invariant
/// `Mul(iv, 2^k)` with shifts while preserving semantics.
pub struct IvsrPass {
  dummy : Unit
}

///|
pub fn IvsrPass::new() -> IvsrPass {
  { dummy: (), }
}

///|
pub impl Pass for IvsrPass with fn name(_self) {
  "ivsr"
}

///|
fn log2_exact_i32(v : Int32) -> Int32? {
  if v <= 0 || (v & (v - 1)) != 0 {
    return None
  }
  let mut x = v
  let mut k = 0
  while x > 1 {
    x = x >> 1
    k += 1
  }
  Some(k)
}

///|
pub impl Pass for IvsrPass with fn run(_self, func) {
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
        Mul(a, b_op, I32) =>
          match consts.get(b_op) {
            Some(cv) =>
              match log2_exact_i32(cv) {
                Some(k) => {
                  let sk = out.emit(b, ConstI32(k))
                  consts[sk] = k
                  remap[vid] = out.emit(b, Shl(a, sk, I32))
                }
                None => remap[vid] = out.emit(b, inst)
              }
            None => remap[vid] = out.emit(b, inst)
          }
        _ => remap[vid] = out.emit(b, inst)
      }
    }
  }
  out
}

///|
/// Loop unrolling pass placeholder for configurable small-trip-count unrolling.
pub struct LoopUnrollPass {
  factor : Int32
}

///|
pub fn LoopUnrollPass::new(factor~ : Int32 = 2) -> LoopUnrollPass {
  { factor: if factor < 1 { 1 } else { factor }, }
}

///|
pub impl Pass for LoopUnrollPass with fn name(_self) {
  "loop-unroll"
}

///|
pub impl Pass for LoopUnrollPass with fn run(self, func) {
  let _ = self.factor
  func
}

///|
/// Tail Call Optimization (`TCO`): converts `v = Call(f, args); Ret(Some(v))`
/// sequences at block ends into `TailCall(f, args)`.
pub struct TcoPass {
  dummy : Unit
}

///|
pub fn TcoPass::new() -> TcoPass {
  { dummy: (), }
}

///|
pub impl Pass for TcoPass with fn name(_self) {
  "tco"
}

///|
pub impl Pass for TcoPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  for b = 0; b < func.blocks.length(); b = b + 1 {
    let insts = func.blocks[b].insts
    let mut i = 0
    while i < insts.length() {
      let vid = insts[i]
      if i + 1 < insts.length() {
        let next_vid = insts[i + 1]
        match (func.inst_at(vid), func.inst_at(next_vid)) {
          (Call(callee~, args~, ty~), Ret(Some(rv))) if rv == vid &&
            ty == func.ret_type => {
            let tc = out.emit(
              b,
              TailCall(callee~, args=args.map(x => remap_vid(x, remap)), ty~),
            )
            remap[vid] = tc
            remap[next_vid] = tc
            i += 2
            continue
          }
          _ => ()
        }
      }
      let inst = remap_inst(func.inst_at(vid), remap)
      remap[vid] = out.emit(b, inst)
      i += 1
    }
  }
  out
}
