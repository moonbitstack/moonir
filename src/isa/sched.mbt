// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pipeline instruction latency model guiding critical-path list scheduling.
#derive(Eq, @debug.Debug)
pub(all) struct LatencyModel {
  alu : Int32
  mul : Int32
  div : Int32
  load : Int32
  store : Int32
  call : Int32
}

///|
pub fn LatencyModel::default() -> LatencyModel {
  { alu: 1, mul: 3, div: 12, load: 4, store: 1, call: 6, }
}

///|
pub fn LatencyModel::latency_of(self : LatencyModel, inst : @ir.Inst) -> Int32 {
  match inst {
    Mul(_, _, _) => self.mul
    Div(_, _, _) | UDiv(_, _, _) | Rem(_, _, _) | URem(_, _, _) => self.div
    Load(_, _) | AtomicLoad(..) => self.load
    Store(_, _) | AtomicStore(..) | AtomicRmw(..) => self.store
    Call(..) | CallIndirect(..) | Invoke(..) => self.call
    _ => self.alu
  }
}

///|
/// Basic-block dependency-DAG critical-path list scheduler.
pub struct ListScheduler {
  model : LatencyModel
}

///|
pub fn ListScheduler::new(
  model~ : LatencyModel = LatencyModel::default(),
) -> ListScheduler {
  { model, }
}

///|
/// Reorder non-terminator instructions in a basic block to reduce Load-Use
/// stalls while preserving all true data-flow and memory dependencies.
pub fn ListScheduler::schedule(
  self : ListScheduler,
  func : @ir.Function,
  block : @ir.BlockId,
) -> Array[@ir.ValueId] {
  let insts = func.blocks[block].insts
  let n = insts.length()
  if n <= 2 {
    return insts.copy()
  }
  let body_len = n - 1
  let pos_of : Map[@ir.ValueId, Int32] = Map([])
  for i = 0; i < body_len; i = i + 1 {
    pos_of[insts[i]] = i
  }
  let preds : Array[Array[Int32]] = Array::makei(body_len, fn(_) { [] })
  let succs : Array[Array[Int32]] = Array::makei(body_len, fn(_) { [] })
  let mut last_mem : Int32 = -1
  for i = 0; i < body_len; i = i + 1 {
    let inst = func.inst_at(insts[i])
    for op in inst.operands() {
      match pos_of.get(op) {
        Some(p) if p < i => {
          preds[i].push(p)
          succs[p].push(i)
        }
        _ => ()
      }
    }
    let is_mem = match inst {
      Load(_, _)
      | Store(_, _)
      | AtomicLoad(..)
      | AtomicStore(..)
      | AtomicRmw(..)
      | Call(..)
      | CallIndirect(..) => true
      _ => false
    }
    if is_mem {
      if last_mem >= 0 {
        preds[i].push(last_mem)
        succs[last_mem].push(i)
      }
      last_mem = i
    }
  }
  let height : Array[Int32] = Array::make(body_len, 0)
  let mut i = body_len - 1
  while i >= 0 {
    let lat = self.model.latency_of(func.inst_at(insts[i]))
    let mut best = lat
    for s in succs[i] {
      let cand = lat + height[s]
      if cand > best {
        best = cand
      }
    }
    height[i] = best
    i -= 1
  }
  let in_deg : Array[Int32] = Array::makei(body_len, fn(k) { preds[k].length() })
  let emitted : Array[Bool] = Array::make(body_len, false)
  let out : Array[@ir.ValueId] = []
  for _ in 0..<body_len {
    let mut pick = -1
    for k = 0; k < body_len; k = k + 1 {
      if !emitted[k] && in_deg[k] == 0 {
        if pick < 0 || height[k] > height[pick] {
          pick = k
        }
      }
    }
    if pick < 0 {
      break
    }
    emitted[pick] = true
    out.push(insts[pick])
    for s in succs[pick] {
      in_deg[s] -= 1
    }
  }
  out.push(insts[body_len])
  out
}

///|
/// Post-regalloc assembly peephole optimizer: eliminates redundant self-moves
/// (`movl %eax, %eax`, `mov w0, w0`, `mv a0, a0`, `move $a0, $a0`).
pub fn peephole_optimize(asm_text : String) -> String {
  let sb = StringBuilder()
  let mut start = 0
  let n = asm_text.length()
  while start < n {
    let mut end = start
    while end < n && asm_text[end].to_int().unsafe_to_char() != '\n' {
      end += 1
    }
    let line = asm_text.unsafe_substring(start~, end~)
    let is_self_mov = is_redundant_self_move(line)
    if !is_self_mov {
      sb.write_string(line)
      if end < n {
        sb.write_char('\n')
      }
    }
    start = end + 1
  }
  sb.to_string()
}

///|
fn is_redundant_self_move(line : String) -> Bool {
  let trimmed = line.trim().to_owned()
  let prefixes = ["movl ", "mov ", "mv ", "move "]
  for p in prefixes {
    if trimmed.has_prefix(p) {
      let rest = trimmed.unsafe_substring(
        start=p.length(),
        end=trimmed.length(),
      )
      match rest.find(",") {
        Some(idx) => {
          let lhs = rest.unsafe_substring(start=0, end=idx).trim().to_owned()
          let rhs = rest
            .unsafe_substring(start=idx + 1, end=rest.length())
            .trim()
            .to_owned()
          if lhs == rhs && !lhs.is_empty() {
            return true
          }
        }
        None => ()
      }
    }
  }
  false
}
