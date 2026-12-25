// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn remap_vid(v : Int32, remap : Map[Int32, Int32]) -> Int32 {
  remap.get(v).unwrap_or(v)
}

///|
fn remap_inst(inst : @ir.Inst, remap : Map[Int32, Int32]) -> @ir.Inst {
  let r = vid => remap_vid(vid, remap)
  match inst {
    Param(..)
    | BlockParam(..)
    | ConstI32(_)
    | ConstI64(_)
    | ConstF64(_)
    | Alloca(_)
    | GlobalAddr(..) => inst
    Add(a, b, ty) => Add(r(a), r(b), ty)
    Sub(a, b, ty) => Sub(r(a), r(b), ty)
    Mul(a, b, ty) => Mul(r(a), r(b), ty)
    Div(a, b, ty) => Div(r(a), r(b), ty)
    BitAnd(a, b, ty) => BitAnd(r(a), r(b), ty)
    BitOr(a, b, ty) => BitOr(r(a), r(b), ty)
    BitXor(a, b, ty) => BitXor(r(a), r(b), ty)
    Shl(a, b, ty) => Shl(r(a), r(b), ty)
    Shr(a, b, ty) => Shr(r(a), r(b), ty)
    CmpLt(a, b, ty) => CmpLt(r(a), r(b), ty)
    CmpEq(a, b, ty) => CmpEq(r(a), r(b), ty)
    CmpLe(a, b, ty) => CmpLe(r(a), r(b), ty)
    CmpGt(a, b, ty) => CmpGt(r(a), r(b), ty)
    CmpNe(a, b, ty) => CmpNe(r(a), r(b), ty)
    Select(c, a, b, ty) => Select(r(c), r(a), r(b), ty)
    Load(p, ty) => Load(r(p), ty)
    Store(p, v) => Store(r(p), r(v))
    Call(callee~, args~, ty~) => Call(callee~, args=args.map(r), ty~)
    TailCall(callee~, args~, ty~) => TailCall(callee~, args=args.map(r), ty~)
    Invoke(callee~, args~, normal~, unwind~, ty~) =>
      Invoke(callee~, args=args.map(r), normal~, unwind~, ty~)
    LandingPad(ty~) => LandingPad(ty~)
    VecPack4(a, b, c, d) => VecPack4(r(a), r(b), r(c), r(d))
    VecLane(v, lane) => VecLane(r(v), lane)
    Br(t) => Br(t)
    BrArgs(t, args) => BrArgs(t, args.map(r))
    CondBr(c, t1, t2) => CondBr(r(c), t1, t2)
    CondBrArgs(c, t1, a1, t2, a2) =>
      CondBrArgs(r(c), t1, a1.map(r), t2, a2.map(r))
    Ret(Some(v)) => Ret(Some(r(v)))
    Ret(None) => Ret(None)
  }
}

///|
fn new_func_shell(func : @ir.Function) -> (@ir.Function, Map[Int32, Int32]) {
  let out = @ir.Function::new(func.name, func.params, func.ret_type)
  for b = 1; b < func.blocks.length(); b = b + 1 {
    let _ = out.add_block(func.blocks[b].name)
  }
  let remap : Map[Int32, Int32] = Map([])
  for i = 0; i < func.param_values.length(); i = i + 1 {
    remap[func.param_values[i]] = out.param_values[i]
  }
  (out, remap)
}

///|
/// Promotes single-block `Alloca`/`Store`/`Load` chains into direct SSA values.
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
  // Only promote allocas whose address is only used by Load/Store in a single block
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
/// Sparse conditional constant propagation: folds constant `CondBr`/`CondBrArgs`
/// into unconditional branches.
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
              let chosen = if cv != 0 { a } else { b_op }
              remap[vid] = chosen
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
/// Global Value Numbering deduplicating identical pure expressions per block.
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
  let preds : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  for b = 0; b < n; b = b + 1 {
    let blk = func.blocks[b]
    if !blk.insts.is_empty() {
      for t in term_targets(func.inst_at(blk.insts[blk.insts.length() - 1])) {
        if t >= 0 && t < n {
          preds[t].push(b)
        }
      }
    }
  }
  // Safe immediate dominator: single predecessor (< b) or entry block 0.
  let safe_idom : Array[Int32] = Array::make(n, 0)
  for b = 1; b < n; b = b + 1 {
    if preds[b].length() == 1 && preds[b][0] < b {
      safe_idom[b] = preds[b][0]
    } else {
      safe_idom[b] = 0
    }
  }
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
          while true {
            match block_tables[cur].get(k) {
              Some(existing) => {
                found = Some(existing)
                break
              }
              None => ()
            }
            if cur == 0 {
              break
            }
            cur = safe_idom[cur]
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

///|
/// Algebraic & bitwise strength-reduction pass backed by equality-saturation
/// identities (`x + 0 -> x`, `x * 1 -> x`, `x * 0 -> 0`, `x * 2 -> x << 1`,
/// `x - x -> 0`, `x ^ x -> 0`, `x & x -> x`, `x | 0 -> x`).
pub struct EGraphOptPass {
  dummy : Unit
}

///|
pub fn EGraphOptPass::new() -> EGraphOptPass {
  { dummy: (), }
}

///|
pub impl Pass for EGraphOptPass with fn name(_self) {
  "egraph-opt"
}

///|
pub impl Pass for EGraphOptPass with fn run(_self, func) {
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
        Add(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else if consts.get(a) == Some(0) {
            remap[vid] = b_op
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Sub(a, b_op, I32) =>
          if a == b_op {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Mul(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) || consts.get(a) == Some(0) {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else if consts.get(b_op) == Some(1) {
            remap[vid] = a
          } else if consts.get(a) == Some(1) {
            remap[vid] = b_op
          } else if consts.get(b_op) == Some(2) {
            let c1 = out.emit(b, ConstI32(1))
            consts[c1] = 1
            remap[vid] = out.emit(b, Shl(a, c1, I32))
          } else if consts.get(a) == Some(2) {
            let c1 = out.emit(b, ConstI32(1))
            consts[c1] = 1
            remap[vid] = out.emit(b, Shl(b_op, c1, I32))
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Div(a, b_op, I32) =>
          if consts.get(b_op) == Some(1) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        BitXor(a, b_op, I32) =>
          if a == b_op {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else {
            remap[vid] = out.emit(b, inst)
          }
        BitAnd(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) || consts.get(a) == Some(0) {
            let nv = out.emit(b, ConstI32(0))
            consts[nv] = 0
            remap[vid] = nv
          } else if a == b_op {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        BitOr(a, b_op, I32) =>
          if a == b_op {
            remap[vid] = a
          } else if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else if consts.get(a) == Some(0) {
            remap[vid] = b_op
          } else {
            remap[vid] = out.emit(b, inst)
          }
        Shl(a, b_op, I32) | Shr(a, b_op, I32) =>
          if consts.get(b_op) == Some(0) {
            remap[vid] = a
          } else {
            remap[vid] = out.emit(b, inst)
          }
        _ => remap[vid] = out.emit(b, inst)
      }
    }
  }
  out
}

///|
/// Mark-and-sweep Dead Code Elimination preserving terminators, `Store`, `Call`,
/// and `TailCall`.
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
fn is_effectful(inst : @ir.Inst) -> Bool {
  if inst.is_terminator() {
    return true
  }
  match inst {
    Store(_, _)
    | Call(..)
    | TailCall(..)
    | Invoke(..)
    | LandingPad(..)
    | BlockParam(..) => true
    _ => false
  }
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
/// Loop-Invariant Code Motion pass using `compute_dominators` to preserve
/// single-block / preheader SSA invariants.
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
fn is_pure_licm(inst : @ir.Inst) -> Bool {
  match inst {
    ConstI32(_)
    | ConstI64(_)
    | ConstF64(_)
    | Add(_, _, _)
    | Sub(_, _, _)
    | Mul(_, _, _)
    | BitAnd(_, _, _)
    | BitOr(_, _, _)
    | BitXor(_, _, _)
    | Shl(_, _, _)
    | Shr(_, _, _)
    | CmpLt(_, _, _)
    | CmpEq(_, _, _)
    | CmpLe(_, _, _)
    | CmpGt(_, _, _)
    | CmpNe(_, _, _)
    | Select(_, _, _, _) => true
    _ => false
  }
}

///|
fn term_targets(inst : @ir.Inst) -> Array[Int32] {
  match inst {
    Br(t) | BrArgs(t, _) => [t]
    CondBr(_, t1, t2) | CondBrArgs(_, t1, _, t2, _) => [t1, t2]
    Invoke(normal~, unwind~, ..) => [normal, unwind]
    _ => []
  }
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
/// Inlines single-block pure leaf calls whose body has at most `max_insts`
/// instructions.
pub fn inline_small_functions(
  mod : @ir.Module,
  max_insts~ : Int32 = 16,
) -> @ir.Module {
  let small : Map[String, @ir.Function] = Map([])
  for f in mod.functions {
    if f.blocks.length() == 1 && f.blocks[0].insts.length() <= max_insts {
      let mut has_call = false
      for vid in f.blocks[0].insts {
        match f.inst_at(vid) {
          Call(..)
          | TailCall(..)
          | Invoke(..)
          | LandingPad(..)
          | Alloca(_)
          | Load(_, _)
          | Store(_, _) => has_call = true
          _ => ()
        }
      }
      if !has_call {
        small[f.name] = f
      }
    }
  }
  let out_mod = @ir.Module::new(mod.name)
  for e in mod.externs {
    out_mod.add_extern(e)
  }
  for g in mod.globals {
    out_mod.add_global(g)
  }
  for func in mod.functions {
    let (out, remap) = new_func_shell(func)
    for b = 0; b < func.blocks.length(); b = b + 1 {
      for vid in func.blocks[b].insts {
        let inst = remap_inst(func.inst_at(vid), remap)
        match inst {
          Call(callee~, args~, ..) =>
            match small.get(callee) {
              Some(cf) if callee != func.name => {
                let c_map : Map[Int32, Int32] = Map([])
                for i = 0; i < cf.param_values.length(); i = i + 1 {
                  if i < args.length() {
                    c_map[cf.param_values[i]] = args[i]
                  }
                }
                let mut ret_val = 0
                for cvid in cf.blocks[0].insts {
                  let cinst = remap_inst(cf.inst_at(cvid), c_map)
                  match cinst {
                    Ret(Some(rv)) => ret_val = rv
                    Ret(None) => ()
                    _ => c_map[cvid] = out.emit(b, cinst)
                  }
                }
                remap[vid] = ret_val
              }
              _ => remap[vid] = out.emit(b, inst)
            }
          _ => remap[vid] = out.emit(b, inst)
        }
      }
    }
    out_mod.add_function(out)
  }
  out_mod
}

///|
pub fn PassPipeline::o0() -> PassPipeline {
  PassPipeline::new(passes=[])
}

///|
pub fn PassPipeline::o1() -> PassPipeline {
  PassPipeline::new(passes=[
    Mem2RegPass::new(),
    ConstFoldPass::new(),
    DcePass::new(),
  ])
}

///|
pub fn PassPipeline::o2() -> PassPipeline {
  PassPipeline::new(passes=[
    Mem2RegPass::new(),
    ConstFoldPass::new(),
    SccpPass::new(),
    GvnPass::new(),
    EGraphOptPass::new(),
    LicmPass::new(),
    DcePass::new(),
  ])
}

///|

///|
/// Scalar Replacement of Aggregates (`SROA`): splits non-escaping single-block
/// `Alloca(Struct(fields))` allocations into per-field scalar `Alloca` slots so
/// `Mem2RegPass` can promote them into SSA registers.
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
/// isomorphic `I32` scalar binary operations within a basic block into a
/// single `V128` 4-lane vector instruction (`VecPack4` + `Op(_, _, V128)` +
/// `VecLane`) while preserving strict SSA dominance.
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
    // Maps anchor index i3 -> (kind, [idx0, idx1, idx2, idx3])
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
            // Stop scanning if any intermediate instruction consumes a grouped value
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

///|
pub fn PassPipeline::o3() -> PassPipeline {
  PassPipeline::new(passes=[
    SroaPass::new(),
    Mem2RegPass::new(),
    ConstFoldPass::new(),
    SccpPass::new(),
    GvnPass::new(),
    EGraphOptPass::new(),
    LicmPass::new(),
    SlpPass::new(),
    ConstFoldPass::new(),
    DcePass::new(),
  ])
}

///|
/// Declarative pass pipeline configuration resolved via `@moonknob`.
#derive(Eq, @debug.Debug)
pub(all) struct PassConfig {
  mem2reg : Bool
  const_fold : Bool
  sccp : Bool
  gvn : Bool
  egraph : Bool
  licm : Bool
  dce : Bool
}

///|
pub fn PassConfig::default() -> PassConfig {
  {
    mem2reg: true,
    const_fold: true,
    sccp: true,
    gvn: true,
    egraph: true,
    licm: true,
    dce: true,
  }
}

///|
#callsite(autofill(loc))
pub fn PassConfig::resolve(
  config~ : PassConfig = PassConfig::default(),
  mem2reg? : Bool,
  const_fold? : Bool,
  sccp? : Bool,
  gvn? : Bool,
  egraph? : Bool,
  licm? : Bool,
  dce? : Bool,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[PassConfig] = Ignore,
  loc~ : SourceLoc,
) -> PassConfig {
  let names : Array[String] = []
  let pick = fn(name : String, base_v : Bool, over : Bool?) -> Bool {
    match over {
      Some(v) => {
        names.push(name)
        match wins {
          Extra => v
          Base => base_v
        }
      }
      None => base_v
    }
  }
  let merged : PassConfig = {
    mem2reg: pick("mem2reg", config.mem2reg, mem2reg),
    const_fold: pick("const_fold", config.const_fold, const_fold),
    sccp: pick("sccp", config.sccp, sccp),
    gvn: pick("gvn", config.gvn, gvn),
    egraph: pick("egraph", config.egraph, egraph),
    licm: pick("licm", config.licm, licm),
    dce: pick("dce", config.dce, dce),
  }
  clash.settle(
    config,
    merged,
    names,
    "PassConfig::resolve: config and arguments",
    loc~,
  )
}

///|
pub fn PassPipeline::from_config(cfg : PassConfig) -> PassPipeline {
  let passes : Array[&Pass] = []
  if cfg.mem2reg {
    passes.push(Mem2RegPass::new())
  }
  if cfg.const_fold {
    passes.push(ConstFoldPass::new())
  }
  if cfg.sccp {
    passes.push(SccpPass::new())
  }
  if cfg.gvn {
    passes.push(GvnPass::new())
  }
  if cfg.egraph {
    passes.push(EGraphOptPass::new())
  }
  if cfg.licm {
    passes.push(LicmPass::new())
  }
  if cfg.dce {
    passes.push(DcePass::new())
  }
  PassPipeline::new(passes~)
}
