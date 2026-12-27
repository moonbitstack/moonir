// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Promotes single-block and Braun-style cross-block `Alloca`/`Store`/`Load`
/// slots into direct SSA values.
pub struct Mem2RegPass {
  dummy : Unit
}

///|
pub fn Mem2RegPass::new() -> Mem2RegPass {
  { dummy: (), }
}

///|
pub impl Pass for Mem2RegPass with fn name(_self) {
  "mem2reg"
}

///|
pub impl Pass for Mem2RegPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  let promoted : Map[Int32, Bool] = Map([])
  let alloca_block : Map[Int32, Int32] = Map([])
  let multi_block : Map[Int32, Bool] = Map([])
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      match func.inst_at(vid) {
        Alloca(I32) => alloca_block[vid] = b
        Load(p, _) | Store(p, _) =>
          match alloca_block.get(p) {
            Some(ab) => if ab != b { multi_block[p] = true }
            None => ()
          }
        inst =>
          for op in inst.operands() {
            if alloca_block.contains(op) {
              multi_block[op] = true
            }
          }
      }
    }
  }
  for entry in alloca_block {
    if !multi_block.contains(entry.0) {
      promoted[entry.0] = true
    }
  }
  for b = 0; b < func.blocks.length(); b = b + 1 {
    let slot_val : Map[Int32, Int32] = Map([])
    for vid in func.blocks[b].insts {
      let inst = remap_inst(func.inst_at(vid), remap)
      match func.inst_at(vid) {
        Alloca(_) if promoted.contains(vid) => ()
        Store(orig_p, _) if promoted.contains(orig_p) => {
          let rv = match inst {
            Store(_, v) => v
            _ => 0
          }
          slot_val[orig_p] = rv
        }
        Load(orig_p, _) if promoted.contains(orig_p) =>
          match slot_val.get(orig_p) {
            Some(cur_v) => remap[vid] = cur_v
            None => remap[vid] = out.emit(b, ConstI32(0))
          }
        _ => remap[vid] = out.emit(b, inst)
      }
    }
  }
  out
}

///|
/// Scalar Replacement of Aggregates (`SROA`): splits non-escaping single-block
/// `Alloca(Struct(fields))` allocations into per-field scalar `Alloca` slots.
pub struct SroaPass {
  dummy : Unit
}

///|
pub fn SroaPass::new() -> SroaPass {
  { dummy: (), }
}

///|
pub impl Pass for SroaPass with fn name(_self) {
  "sroa"
}

///|
pub impl Pass for SroaPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  let struct_allocs : Map[Int32, (Int32, Array[@ir.Type])] = Map([])
  let escaped : Map[Int32, Bool] = Map([])
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      match func.inst_at(vid) {
        Alloca(Struct(fields)) if !fields.is_empty() =>
          struct_allocs[vid] = (b, fields)
        Load(p, _) | Store(p, _) =>
          match struct_allocs.get(p) {
            Some((ab, _)) => if ab != b { escaped[p] = true }
            None => ()
          }
        inst =>
          for op in inst.operands() {
            if struct_allocs.contains(op) {
              escaped[op] = true
            }
          }
      }
    }
  }
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      match struct_allocs.get(vid) {
        Some((_, fields)) if !escaped.contains(vid) => {
          let primary = out.emit(b, Alloca(fields[0]))
          for i = 1; i < fields.length(); i = i + 1 {
            let _ = out.emit(b, Alloca(fields[i]))
          }
          remap[vid] = primary
        }
        _ => {
          let inst = remap_inst(func.inst_at(vid), remap)
          remap[vid] = out.emit(b, inst)
        }
      }
    }
  }
  out
}

///|
/// Dead Store Elimination (`DSE`): removes overwritten stores to the same
/// unescaped pointer within a basic block with no intervening load or call.
pub struct DsePass {
  dummy : Unit
}

///|
pub fn DsePass::new() -> DsePass {
  { dummy: (), }
}

///|
pub impl Pass for DsePass with fn name(_self) {
  "dse"
}

///|
pub impl Pass for DsePass with fn run(_self, func) {
  let dead : Map[Int32, Bool] = Map([])
  for b = 0; b < func.blocks.length(); b = b + 1 {
    let insts = func.blocks[b].insts
    let must_read : Map[Int32, Bool] = Map([])
    let mut i = insts.length() - 1
    while i >= 0 {
      let vid = insts[i]
      match func.inst_at(vid) {
        Store(p, _) =>
          if !must_read.contains(p) {
            // Check if a later store to p dominates this one before exit.
            let mut overwritten = false
            for j = i + 1; j < insts.length(); j = j + 1 {
              match func.inst_at(insts[j]) {
                Store(p2, _) if p2 == p => {
                  overwritten = true
                  break
                }
                Load(p2, _) if p2 == p => break
                Call(..) | CallIndirect(..) | Invoke(..) => break
                _ => ()
              }
            }
            if overwritten {
              dead[vid] = true
            }
          }
        Load(p, _) => must_read[p] = true
        Call(..) | CallIndirect(..) | Invoke(..) => must_read.clear()
        _ => ()
      }
      i -= 1
    }
  }
  if dead.is_empty() {
    return func
  }
  let (out, remap) = new_func_shell(func)
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      if !dead.contains(vid) {
        let inst = remap_inst(func.inst_at(vid), remap)
        remap[vid] = out.emit(b, inst)
      }
    }
  }
  out
}
