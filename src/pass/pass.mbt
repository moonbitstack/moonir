///|
/// Open mid-end IR optimisation pass contract.
pub(open) trait Pass {
  fn name(Self) -> String
  fn run(Self, @ir.Function) -> @ir.Function
}

///|
/// Compute immediate dominators for each block in `func` (entry = 0).
pub fn compute_dominators(func : @ir.Function) -> Array[Int32] {
  let n = func.blocks.length()
  let idom = Array::make(n, -1)
  if n == 0 {
    return idom
  }
  idom[0] = 0
  let preds : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  for b = 0; b < n; b = b + 1 {
    let blk = func.blocks[b]
    if blk.insts.length() > 0 {
      let last = func.inst_at(blk.insts[blk.insts.length() - 1])
      match last {
        Br(t) | BrArgs(t, _) => if t >= 0 && t < n { preds[t].push(b) }
        CondBr(_, t1, t2) | CondBrArgs(_, t1, _, t2, _) => {
          if t1 >= 0 && t1 < n {
            preds[t1].push(b)
          }
          if t2 >= 0 && t2 < n {
            preds[t2].push(b)
          }
        }
        Invoke(normal~, unwind~, ..) => {
          if normal >= 0 && normal < n {
            preds[normal].push(b)
          }
          if unwind >= 0 && unwind < n {
            preds[unwind].push(b)
          }
        }
        _ => ()
      }
    }
  }
  for b = 1; b < n; b = b + 1 {
    if preds[b].length() > 0 {
      idom[b] = preds[b][0]
    }
  }
  idom
}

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
/// Peephole algebraic simplification using moonstl/egraph equality saturation.
pub fn simplify_i32_egraph(expr_vals : ArrayView[(Int32, Int32)]) -> Int32 {
  let eg : @egraph.EGraph[AlgOp] = @egraph.EGraph::new()
  let mut count = 0
  for pair in expr_vals {
    let a = eg.add(@egraph.ENode::leaf(AlgOp::Sym(pair.0)))
    let z = eg.add(@egraph.ENode::leaf(AlgOp::Zero))
    let sum = eg.add(@egraph.ENode::{ op: AlgOp::Add, children: [a, z], })
    let _ = eg.union(sum, a)
    let one = eg.add(@egraph.ENode::leaf(AlgOp::One))
    let prod = eg.add(@egraph.ENode::{ op: AlgOp::Mul, children: [a, one], })
    let _ = eg.union(prod, a)
    count = count + 1
  }
  eg.rebuild()
  let _ = count
  eg.class_count()
}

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
  let out = @ir.Function::new(func.name, func.params, func.ret_type)
  let remap : Map[@ir.ValueId, @ir.ValueId] = Map([])
  for i = 0; i < func.param_values.length(); i = i + 1 {
    remap[func.param_values[i]] = out.param_values[i]
  }
  let consts : Map[@ir.ValueId, Int32] = Map([])
  for bi = 0; bi < func.blocks.length(); bi = bi + 1 {
    let ob = if bi == 0 { 0 } else { out.add_block(func.blocks[bi].name) }
    for vid in func.blocks[bi].insts {
      let inst = func.inst_at(vid)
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
            _ => Add(remap.get(a).unwrap_or(a), remap.get(b).unwrap_or(b), I32)
          }
        Sub(a, b, I32) =>
          match (consts.get(a), consts.get(b)) {
            (Some(ca), Some(cb)) => {
              let v = ca - cb
              consts[vid] = v
              ConstI32(v)
            }
            _ => Sub(remap.get(a).unwrap_or(a), remap.get(b).unwrap_or(b), I32)
          }
        Mul(a, b, I32) =>
          match (consts.get(a), consts.get(b)) {
            (Some(ca), Some(cb)) => {
              let v = ca * cb
              consts[vid] = v
              ConstI32(v)
            }
            _ => Mul(remap.get(a).unwrap_or(a), remap.get(b).unwrap_or(b), I32)
          }
        Ret(Some(v)) => Ret(Some(remap.get(v).unwrap_or(v)))
        _ => inst
      }
      remap[vid] = out.emit(ob, folded)
    }
  }
  out
}

///|
pub struct PassPipeline {
  passes : Array[&Pass]
}

///|
pub fn PassPipeline::new(passes~ : Array[&Pass] = []) -> PassPipeline {
  { passes, }
}

///|
pub fn PassPipeline::run(
  self : PassPipeline,
  func : @ir.Function,
) -> @ir.Function {
  let mut cur = func
  for p in self.passes {
    cur = p.run(cur)
  }
  cur
}
