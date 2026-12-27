// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn term_targets(inst : @ir.Inst) -> Array[Int32] {
  inst.term_targets()
}

///|
/// Compute immediate dominators for each block in `func` (entry = 0) using
/// Cooper-Harvey-Kennedy iterative intersection.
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
    if !blk.insts.is_empty() {
      let last = func.inst_at(blk.insts[blk.insts.length() - 1])
      for t in term_targets(last) {
        if t >= 0 && t < n {
          preds[t].push(b)
        }
      }
    }
  }
  let intersect = fn(a0 : Int32, b0 : Int32) -> Int32 {
    let mut a = a0
    let mut b = b0
    let mut guard_steps = 0
    while a != b && guard_steps < n * 2 + 4 {
      guard_steps += 1
      while a > b && idom[a] >= 0 && idom[a] != a {
        a = idom[a]
      }
      while b > a && idom[b] >= 0 && idom[b] != b {
        b = idom[b]
      }
      if a != b {
        if a > b {
          a = idom[a]
        } else {
          b = idom[b]
        }
      }
    }
    if a >= 0 {
      a
    } else {
      0
    }
  }
  let mut changed = true
  let mut rounds = 0
  while changed && rounds < n + 4 {
    changed = false
    rounds += 1
    for b = 1; b < n; b = b + 1 {
      let mut new_idom = -1
      for p in preds[b] {
        if idom[p] != -1 {
          new_idom = if new_idom == -1 { p } else { intersect(p, new_idom) }
        }
      }
      if new_idom != -1 && new_idom != idom[b] {
        idom[b] = new_idom
        changed = true
      }
    }
  }
  idom
}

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
    | ConstF32(_)
    | ConstF64(_)
    | Alloca(_)
    | GlobalAddr(..)
    | MemDef(..)
    | MemUse(..)
    | MemPhi(..) => inst
    Add(a, b, ty) => Add(r(a), r(b), ty)
    Sub(a, b, ty) => Sub(r(a), r(b), ty)
    Mul(a, b, ty) => Mul(r(a), r(b), ty)
    Div(a, b, ty) => Div(r(a), r(b), ty)
    UDiv(a, b, ty) => UDiv(r(a), r(b), ty)
    Rem(a, b, ty) => Rem(r(a), r(b), ty)
    URem(a, b, ty) => URem(r(a), r(b), ty)
    BitAnd(a, b, ty) => BitAnd(r(a), r(b), ty)
    BitOr(a, b, ty) => BitOr(r(a), r(b), ty)
    BitXor(a, b, ty) => BitXor(r(a), r(b), ty)
    Shl(a, b, ty) => Shl(r(a), r(b), ty)
    Shr(a, b, ty) => Shr(r(a), r(b), ty)
    LShr(a, b, ty) => LShr(r(a), r(b), ty)
    CmpLt(a, b, ty) => CmpLt(r(a), r(b), ty)
    CmpEq(a, b, ty) => CmpEq(r(a), r(b), ty)
    CmpLe(a, b, ty) => CmpLe(r(a), r(b), ty)
    CmpGt(a, b, ty) => CmpGt(r(a), r(b), ty)
    CmpNe(a, b, ty) => CmpNe(r(a), r(b), ty)
    CmpULt(a, b, ty) => CmpULt(r(a), r(b), ty)
    CmpULe(a, b, ty) => CmpULe(r(a), r(b), ty)
    Cast(k, v, ty) => Cast(k, r(v), ty)
    Select(c, a, b, ty) => Select(r(c), r(a), r(b), ty)
    GetElemPtr(base~, index~, elem_ty~) =>
      GetElemPtr(base=r(base), index=r(index), elem_ty~)
    Load(p, ty) => Load(r(p), ty)
    Store(p, v) => Store(r(p), r(v))
    AtomicLoad(ptr~, ty~) => AtomicLoad(ptr=r(ptr), ty~)
    AtomicStore(ptr~, val~) => AtomicStore(ptr=r(ptr), val=r(val))
    AtomicRmw(op~, ptr~, val~, ty~) =>
      AtomicRmw(op~, ptr=r(ptr), val=r(val), ty~)
    Call(callee~, args~, ty~) => Call(callee~, args=args.map(r), ty~)
    CallIndirect(callee~, args~, ty~) =>
      CallIndirect(callee=r(callee), args=args.map(r), ty~)
    TailCall(callee~, args~, ty~) => TailCall(callee~, args=args.map(r), ty~)
    Invoke(callee~, args~, normal~, unwind~, ty~) =>
      Invoke(callee~, args=args.map(r), normal~, unwind~, ty~)
    LandingPad(ty~) => LandingPad(ty~)
    Custom(dialect~, op~, args~, ty~) =>
      Custom(dialect~, op~, args=args.map(r), ty~)
    VecPack4(a, b, c, d) => VecPack4(r(a), r(b), r(c), r(d))
    VecLane(v, lane) => VecLane(r(v), lane)
    Br(t) => Br(t)
    BrArgs(t, args) => BrArgs(t, args.map(r))
    CondBr(c, t1, t2) => CondBr(r(c), t1, t2)
    CondBrArgs(c, t1, a1, t2, a2) =>
      CondBrArgs(r(c), t1, a1.map(r), t2, a2.map(r))
    Switch(val~, cases~, default~) => Switch(val=r(val), cases~, default~)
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
