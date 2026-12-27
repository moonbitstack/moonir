// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Global Value Numbering deduplicating identical pure expressions along the
/// dominator tree computed by `compute_dominators`.
pub struct GvnPass {
  dummy : Unit
}

///|
pub fn GvnPass::new() -> GvnPass {
  { dummy: (), }
}

///|
pub impl Pass for GvnPass with fn name(_self) {
  "gvn"
}

///|
fn expr_key(inst : @ir.Inst) -> String? {
  fn norm2(a : Int32, b : Int32) -> (Int32, Int32) {
    if a <= b {
      (a, b)
    } else {
      (b, a)
    }
  }
  match inst {
    ConstI32(c) => Some("c32:" + c.to_string())
    Add(a, b, _) => {
      let (x, y) = norm2(a, b)
      Some("add:" + x.to_string() + "," + y.to_string())
    }
    Sub(a, b, _) => Some("sub:" + a.to_string() + "," + b.to_string())
    Mul(a, b, _) => {
      let (x, y) = norm2(a, b)
      Some("mul:" + x.to_string() + "," + y.to_string())
    }
    BitAnd(a, b, _) => {
      let (x, y) = norm2(a, b)
      Some("and:" + x.to_string() + "," + y.to_string())
    }
    BitOr(a, b, _) => {
      let (x, y) = norm2(a, b)
      Some("or:" + x.to_string() + "," + y.to_string())
    }
    BitXor(a, b, _) => {
      let (x, y) = norm2(a, b)
      Some("xor:" + x.to_string() + "," + y.to_string())
    }
    _ => None
  }
}

///|
pub impl Pass for GvnPass with fn run(_self, func) {
  let (out, remap) = new_func_shell(func)
  let n = func.blocks.length()
  let idom = compute_dominators(func)
  let block_tables : Array[Map[String, Int32]] = Array::makei(n, fn(_) {
    Map([])
  })
  for b = 0; b < n; b = b + 1 {
    for vid in func.blocks[b].insts {
      let inst = remap_inst(func.inst_at(vid), remap)
      match expr_key(inst) {
        Some(k) => {
          let mut found : Int32? = None
          let mut cur = b
          let mut steps = 0
          while cur >= 0 && steps < n + 2 {
            steps += 1
            match block_tables[cur].get(k) {
              Some(existing) => {
                found = Some(existing)
                break
              }
              None => ()
            }
            if cur == 0 || idom[cur] < 0 || idom[cur] == cur {
              break
            }
            cur = idom[cur]
          }
          match found {
            Some(existing) => remap[vid] = existing
            None => {
              let nv = out.emit(b, inst)
              block_tables[b][k] = nv
              remap[vid] = nv
            }
          }
        }
        None => remap[vid] = out.emit(b, inst)
      }
    }
  }
  out
}
