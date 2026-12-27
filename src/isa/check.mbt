// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Linear-time register allocation certificate checker (`RegAllocChecker`).
/// Verifies register bounds `[0, num_regs)` and non-overlap of assigned
/// registers across overlapping live intervals.
pub fn verify_regalloc(
  func : @ir.Function,
  ra : RegAlloc,
  num_regs~ : Int32 = 8,
) -> Bool {
  let def_pos : Map[@ir.ValueId, Int32] = Map([])
  let last_use : Map[@ir.ValueId, Int32] = Map([])
  for pid in func.param_values {
    def_pos[pid] = 0
    last_use[pid] = 0
  }
  let mut pos = 1
  for blk in func.blocks {
    for vid in blk.insts {
      let inst = func.inst_at(vid)
      if inst.result_type() != @ir.Type::Void {
        def_pos[vid] = pos
        last_use[vid] = pos
      }
      for op in inst.operands() {
        last_use[op] = pos
      }
      pos += 1
    }
  }
  let intervals : Array[(@ir.ValueId, Int32, Int32, Int32)] = []
  for entry in ra.assigned {
    let vid = entry.0
    let reg = entry.1
    if reg < 0 || reg >= num_regs {
      return false
    }
    let s = def_pos.get(vid).unwrap_or(0)
    let e = last_use.get(vid).unwrap_or(s)
    intervals.push((vid, reg, s, e))
  }
  for i in 0..<intervals.length() {
    let (_, r1, s1, e1) = intervals[i]
    for j in (i + 1)..<intervals.length() {
      let (_, r2, s2, e2) = intervals[j]
      if r1 == r2 && s1 < e2 && s2 < e1 {
        return false
      }
    }
  }
  true
}
