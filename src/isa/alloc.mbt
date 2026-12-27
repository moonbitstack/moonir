// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open ISA code generation backend contract.
pub(open) trait CodegenBackend {
  fn target_name(Self) -> String
  fn emit_assembly(Self, @ir.Function) -> String
}

///|
pub struct RegAlloc {
  assigned : Map[@ir.ValueId, Int32]
  spilled : Array[@ir.ValueId]
}

///|
/// Live-interval linear-scan register allocator (Poletto-Sarkar) over SSA
/// values in `func`. Reuses expired physical registers and spills the active
/// interval ending furthest in the future under register pressure.
pub fn allocate_registers(
  func : @ir.Function,
  num_regs~ : Int32 = 8,
) -> RegAlloc {
  let cap = if num_regs < 0 { 0 } else { num_regs }
  let def_pos : Map[@ir.ValueId, Int32] = Map([])
  let last_use : Map[@ir.ValueId, Int32] = Map([])
  let order : Array[@ir.ValueId] = []
  for pid in func.param_values {
    def_pos[pid] = 0
    last_use[pid] = 0
    order.push(pid)
  }
  let mut pos = 1
  for blk in func.blocks {
    for vid in blk.insts {
      let inst = func.inst_at(vid)
      if inst.result_type() != @ir.Type::Void {
        def_pos[vid] = pos
        last_use[vid] = pos
        order.push(vid)
      }
      for op in inst.operands() {
        last_use[op] = pos
      }
      pos += 1
    }
  }
  let assigned : Map[@ir.ValueId, Int32] = Map([])
  let spilled : Array[@ir.ValueId] = []
  let free_regs : Array[Int32] = []
  for r = cap - 1; r >= 0; r = r - 1 {
    free_regs.push(r)
  }
  let active : Array[(@ir.ValueId, Int32, Int32)] = []
  for vid in order {
    let start = def_pos.get(vid).unwrap_or(0)
    let end = last_use.get(vid).unwrap_or(start)
    let mut i = 0
    while i < active.length() {
      let (_, act_end, act_reg) = active[i]
      if act_end <= start {
        free_regs.push(act_reg)
        let _ = active.remove(i)
      } else {
        i += 1
      }
    }
    if !free_regs.is_empty() {
      let mut best_i = 0
      for k = 1; k < free_regs.length(); k = k + 1 {
        if free_regs[k] < free_regs[best_i] {
          best_i = k
        }
      }
      let reg = free_regs.remove(best_i)
      assigned[vid] = reg
      active.push((vid, end, reg))
    } else if !active.is_empty() {
      let mut far_i = 0
      for k = 1; k < active.length(); k = k + 1 {
        if active[k].1 > active[far_i].1 {
          far_i = k
        }
      }
      let (far_vid, far_end, far_reg) = active[far_i]
      if far_end > end {
        assigned.remove(far_vid)
        spilled.push(far_vid)
        let _ = active.remove(far_i)
        assigned[vid] = far_reg
        active.push((vid, end, far_reg))
      } else {
        spilled.push(vid)
      }
    } else {
      spilled.push(vid)
    }
  }
  { assigned, spilled, }
}

///|
fn reg_name(table : Array[String], ra : RegAlloc, vid : @ir.ValueId) -> String {
  match ra.assigned.get(vid) {
    Some(r) if r >= 0 && r < table.length() => table[r]
    _ => table[0]
  }
}

///|
fn reg_idx(ra : RegAlloc, vid : @ir.ValueId, mask : Int32) -> Int32 {
  ra.assigned.get(vid).unwrap_or(0) & mask
}

///|
fn write_u32_le(buf : @buffer.Buffer, v : UInt32) -> Unit {
  buf.write_byte((v & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
  buf.write_byte(((v >> 16) & 0xFFU).to_byte())
  buf.write_byte(((v >> 24) & 0xFFU).to_byte())
}
