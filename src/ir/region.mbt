// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// MLIR-style hierarchical structured control-flow region.
#derive(Eq, @debug.Debug)
pub(all) struct Region {
  ops : Array[RegionOp]
}

///|
pub fn Region::new(ops~ : Array[RegionOp] = []) -> Region {
  { ops, }
}

///|
/// Structured control-flow operations nesting child `Region`s before CFG lowering.
#derive(Eq, @debug.Debug)
pub(all) enum RegionOp {
  Leaf(Inst)
  IfRegion(cond~ : ValueId, then_body~ : Region, else_body~ : Region)
  LoopRegion(cond~ : ValueId, body~ : Region)
  BlockRegion(label~ : String, body~ : Region)
}

///|
fn lower_region_into(
  func : Function,
  region : Region,
  cur_blk : BlockId,
  remap : Map[ValueId, ValueId],
) -> BlockId {
  let mut blk = cur_blk
  for op in region.ops {
    match op {
      Leaf(inst) =>
        match inst {
          Ret(_) => {
            let _ = func.emit(blk, inst)
            return blk
          }
          _ => {
            let vid = func.emit(blk, inst)
            remap[vid] = vid
          }
        }
      IfRegion(cond~, then_body~, else_body~) => {
        let then_b = func.add_block("reg_then")
        let else_b = func.add_block("reg_else")
        let join_b = func.add_block("reg_join")
        let c = remap.get(cond).unwrap_or(cond)
        let _ = func.emit(blk, CondBr(c, then_b, else_b))
        let then_end = lower_region_into(func, then_body, then_b, remap)
        let else_end = lower_region_into(func, else_body, else_b, remap)
        if !block_terminated(func, then_end) {
          let _ = func.emit(then_end, Br(join_b))
        }
        if !block_terminated(func, else_end) {
          let _ = func.emit(else_end, Br(join_b))
        }
        blk = join_b
      }
      LoopRegion(cond~, body~) => {
        let hdr = func.add_block("reg_loop_hdr")
        let body_b = func.add_block("reg_loop_body")
        let exit_b = func.add_block("reg_loop_exit")
        let _ = func.emit(blk, Br(hdr))
        let c = remap.get(cond).unwrap_or(cond)
        let _ = func.emit(hdr, CondBr(c, body_b, exit_b))
        let body_end = lower_region_into(func, body, body_b, remap)
        if !block_terminated(func, body_end) {
          let _ = func.emit(body_end, Br(hdr))
        }
        blk = exit_b
      }
      BlockRegion(label~, body~) => {
        let inner_b = func.add_block(label)
        let after_b = func.add_block(label + "_end")
        let _ = func.emit(blk, Br(inner_b))
        let inner_end = lower_region_into(func, body, inner_b, remap)
        if !block_terminated(func, inner_end) {
          let _ = func.emit(inner_end, Br(after_b))
        }
        blk = after_b
      }
    }
  }
  blk
}

///|
fn block_terminated(func : Function, b : BlockId) -> Bool {
  let insts = func.blocks[b].insts
  if insts.is_empty() {
    false
  } else {
    func.inst_at(insts[insts.length() - 1]).is_terminator()
  }
}

///|
/// Lower a structured `Region` tree into a verified flat CFG `Function`.
pub fn lower_regions_to_cfg(
  name : String,
  params : Array[Type],
  ret_type : Type,
  root : Region,
) -> Function {
  let func = Function::new(name, params, ret_type)
  let remap : Map[ValueId, ValueId] = Map([])
  for pid in func.param_values {
    remap[pid] = pid
  }
  let end_b = lower_region_into(func, root, 0, remap)
  if !block_terminated(func, end_b) {
    if ret_type == Type::Void {
      let _ = func.emit(end_b, Ret(None))
    } else {
      let z = func.emit(end_b, ConstI32(0))
      let _ = func.emit(end_b, Ret(Some(z)))
    }
  }
  func
}

///|
/// Lift a CFG `Function` back into a structured `Region` representation.
pub fn lift_cfg_to_regions(func : Function) -> Region {
  let ops : Array[RegionOp] = []
  let n = func.blocks.length()
  if n == 0 {
    return Region::new()
  }
  let visited : Array[Bool] = Array::make(n, false)
  let mut b = 0
  while b < n && !visited[b] {
    visited[b] = true
    let blk = func.blocks[b]
    let inner : Array[RegionOp] = []
    let mut handled_term = false
    for i = 0; i < blk.insts.length(); i = i + 1 {
      let inst = func.inst_at(blk.insts[i])
      let is_last = i == blk.insts.length() - 1
      if is_last {
        match inst {
          CondBr(c, t1, t2) if t1 < n && t2 < n =>
            if t1 == b + 1 && t2 > t1 {
              let then_ops : Array[RegionOp] = []
              for vid in func.blocks[t1].insts {
                let ti = func.inst_at(vid)
                if !ti.is_terminator() {
                  then_ops.push(Leaf(ti))
                }
              }
              visited[t1] = true
              let else_ops : Array[RegionOp] = []
              if t2 < n && !visited[t2] {
                for vid in func.blocks[t2].insts {
                  let ei = func.inst_at(vid)
                  if !ei.is_terminator() {
                    else_ops.push(Leaf(ei))
                  }
                }
                visited[t2] = true
              }
              inner.push(
                IfRegion(
                  cond=c,
                  then_body=Region::new(ops=then_ops),
                  else_body=Region::new(ops=else_ops),
                ),
              )
              handled_term = true
            } else if t2 == b {
              let body_ops : Array[RegionOp] = []
              for vid in func.blocks[t1].insts {
                let bi = func.inst_at(vid)
                if !bi.is_terminator() {
                  body_ops.push(Leaf(bi))
                }
              }
              inner.push(LoopRegion(cond=c, body=Region::new(ops=body_ops)))
              handled_term = true
            } else {
              inner.push(Leaf(inst))
            }
          _ => inner.push(Leaf(inst))
        }
      } else {
        inner.push(Leaf(inst))
      }
    }
    if b == 0 && !handled_term {
      for op in inner {
        ops.push(op)
      }
    } else {
      ops.push(BlockRegion(label=blk.name, body=Region::new(ops=inner)))
    }
    b += 1
  }
  Region::new(ops~)
}
