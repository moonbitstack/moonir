// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, @debug.Debug)
pub(all) enum Inst {
  Param(index~ : Int32, ty~ : Type)
  ConstI32(Int32)
  ConstI64(Int64)
  ConstF32(Float)
  ConstF64(Double)
  Add(ValueId, ValueId, Type)
  Sub(ValueId, ValueId, Type)
  Mul(ValueId, ValueId, Type)
  Div(ValueId, ValueId, Type)
  UDiv(ValueId, ValueId, Type)
  Rem(ValueId, ValueId, Type)
  URem(ValueId, ValueId, Type)
  BitAnd(ValueId, ValueId, Type)
  BitOr(ValueId, ValueId, Type)
  BitXor(ValueId, ValueId, Type)
  Shl(ValueId, ValueId, Type)
  Shr(ValueId, ValueId, Type)
  LShr(ValueId, ValueId, Type)
  CmpLt(ValueId, ValueId, Type)
  CmpEq(ValueId, ValueId, Type)
  CmpLe(ValueId, ValueId, Type)
  CmpGt(ValueId, ValueId, Type)
  CmpNe(ValueId, ValueId, Type)
  CmpULt(ValueId, ValueId, Type)
  CmpULe(ValueId, ValueId, Type)
  Cast(CastKind, ValueId, Type)
  Select(ValueId, ValueId, ValueId, Type)
  BlockParam(block~ : BlockId, index~ : Int32, ty~ : Type)
  Call(callee~ : String, args~ : Array[ValueId], ty~ : Type)
  CallIndirect(callee~ : ValueId, args~ : Array[ValueId], ty~ : Type)
  TailCall(callee~ : String, args~ : Array[ValueId], ty~ : Type)
  Invoke(
    callee~ : String,
    args~ : Array[ValueId],
    normal~ : BlockId,
    unwind~ : BlockId,
    ty~ : Type,
  )
  LandingPad(ty~ : Type)
  VecPack4(ValueId, ValueId, ValueId, ValueId)
  VecLane(ValueId, Int32)
  GlobalAddr(name~ : String)
  GetElemPtr(base~ : ValueId, index~ : ValueId, elem_ty~ : Type)
  Alloca(Type)
  Load(ValueId, Type)
  Store(ValueId, ValueId)
  AtomicLoad(ptr~ : ValueId, ty~ : Type)
  AtomicStore(ptr~ : ValueId, val~ : ValueId)
  AtomicRmw(op~ : AtomicOp, ptr~ : ValueId, val~ : ValueId, ty~ : Type)
  MemDef(token~ : MemToken, prev~ : MemToken, cause~ : ValueId)
  MemUse(token~ : MemToken, load~ : ValueId)
  MemPhi(token~ : MemToken, inputs~ : Array[MemToken])
  Custom(dialect~ : String, op~ : String, args~ : Array[ValueId], ty~ : Type)
  Br(BlockId)
  BrArgs(BlockId, Array[ValueId])
  CondBr(ValueId, BlockId, BlockId)
  CondBrArgs(ValueId, BlockId, Array[ValueId], BlockId, Array[ValueId])
  Switch(val~ : ValueId, cases~ : Array[(Int32, BlockId)], default~ : BlockId)
  Ret(ValueId?)
}

///|
/// Build a custom dialect instruction from an open `&DialectOp` implementation.
pub fn Inst::custom(op : &DialectOp, args : Array[ValueId]) -> Inst {
  Custom(dialect=op.dialect_name(), op=op.op_name(), args~, ty=op.result_type())
}

///|
pub fn Inst::result_type(self : Inst) -> Type {
  match self {
    Param(ty~, ..) | BlockParam(ty~, ..) => ty
    ConstI32(_) => I32
    ConstI64(_) => I64
    ConstF32(_) => F32
    ConstF64(_) => F64
    Add(_, _, ty)
    | Sub(_, _, ty)
    | Mul(_, _, ty)
    | Div(_, _, ty)
    | UDiv(_, _, ty)
    | Rem(_, _, ty)
    | URem(_, _, ty)
    | BitAnd(_, _, ty)
    | BitOr(_, _, ty)
    | BitXor(_, _, ty)
    | Shl(_, _, ty)
    | Shr(_, _, ty)
    | LShr(_, _, ty)
    | Cast(_, _, ty)
    | Select(_, _, _, ty) => ty
    CmpLt(_, _, _)
    | CmpEq(_, _, _)
    | CmpLe(_, _, _)
    | CmpGt(_, _, _)
    | CmpNe(_, _, _)
    | CmpULt(_, _, _)
    | CmpULe(_, _, _) => I32
    Call(ty~, ..)
    | CallIndirect(ty~, ..)
    | TailCall(ty~, ..)
    | Invoke(ty~, ..)
    | LandingPad(ty~)
    | Custom(ty~, ..) => ty
    VecPack4(_, _, _, _) => V128
    VecLane(_, _) => I32
    Alloca(_) | GlobalAddr(..) | GetElemPtr(..) => Ptr
    Load(_, ty) | AtomicLoad(ty~, ..) | AtomicRmw(ty~, ..) => ty
    Store(_, _)
    | AtomicStore(..)
    | MemDef(..)
    | MemUse(..)
    | MemPhi(..)
    | Br(_)
    | BrArgs(_, _)
    | CondBr(_, _, _)
    | CondBrArgs(_, _, _, _, _)
    | Switch(..)
    | Ret(_) => Void
  }
}

///|
pub fn Inst::is_terminator(self : Inst) -> Bool {
  match self {
    Br(_)
    | BrArgs(_, _)
    | CondBr(_, _, _)
    | CondBrArgs(_, _, _, _, _)
    | Switch(..)
    | TailCall(..)
    | Invoke(..)
    | Ret(_) => true
    _ => false
  }
}

///|
pub fn Inst::term_targets(self : Inst) -> Array[BlockId] {
  match self {
    Br(t) | BrArgs(t, _) => [t]
    CondBr(_, t1, t2) | CondBrArgs(_, t1, _, t2, _) => [t1, t2]
    Invoke(normal~, unwind~, ..) => [normal, unwind]
    Switch(cases~, default~, ..) => {
      let out : Array[BlockId] = []
      for c in cases {
        out.push(c.1)
      }
      out.push(default)
      out
    }
    _ => []
  }
}

///|
pub fn Inst::operands(self : Inst) -> Array[ValueId] {
  match self {
    Add(a, b, _)
    | Sub(a, b, _)
    | Mul(a, b, _)
    | Div(a, b, _)
    | UDiv(a, b, _)
    | Rem(a, b, _)
    | URem(a, b, _)
    | BitAnd(a, b, _)
    | BitOr(a, b, _)
    | BitXor(a, b, _)
    | Shl(a, b, _)
    | Shr(a, b, _)
    | LShr(a, b, _)
    | CmpLt(a, b, _)
    | CmpEq(a, b, _)
    | CmpLe(a, b, _)
    | CmpGt(a, b, _)
    | CmpNe(a, b, _)
    | CmpULt(a, b, _)
    | CmpULe(a, b, _)
    | Store(a, b) => [a, b]
    GetElemPtr(base~, index~, ..) => [base, index]
    AtomicStore(ptr~, val~) | AtomicRmw(ptr~, val~, ..) => [ptr, val]
    AtomicLoad(ptr~, ..) => [ptr]
    Cast(_, v, _) => [v]
    Select(c, a, b, _) => [c, a, b]
    Call(args~, ..)
    | TailCall(args~, ..)
    | Invoke(args~, ..)
    | Custom(args~, ..) => args.copy()
    CallIndirect(callee~, args~, ..) => {
      let out : Array[ValueId] = [callee]
      for x in args {
        out.push(x)
      }
      out
    }
    VecPack4(a, b, c, d) => [a, b, c, d]
    VecLane(v, _) => [v]
    MemDef(cause~, ..) => [cause]
    MemUse(load~, ..) => [load]
    BrArgs(_, args) => args.copy()
    CondBrArgs(c, _, a1, _, a2) => {
      let out : Array[ValueId] = [c]
      for x in a1 {
        out.push(x)
      }
      for x in a2 {
        out.push(x)
      }
      out
    }
    Switch(val~, ..) => [val]
    Load(a, _) | CondBr(a, _, _) => [a]
    Ret(Some(a)) => [a]
    _ => []
  }
}
