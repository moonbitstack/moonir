// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Register-VM bytecode instruction lowered from `@ir.Inst`.
priv enum VmOp {
  Nop
  LoadConst(dst~ : Int32, val~ : Int64)
  Add(dst~ : Int32, a~ : Int32, b~ : Int32)
  Sub(dst~ : Int32, a~ : Int32, b~ : Int32)
  Mul(dst~ : Int32, a~ : Int32, b~ : Int32)
  Div(dst~ : Int32, a~ : Int32, b~ : Int32)
  UDiv(dst~ : Int32, a~ : Int32, b~ : Int32)
  Rem(dst~ : Int32, a~ : Int32, b~ : Int32)
  BitAnd(dst~ : Int32, a~ : Int32, b~ : Int32)
  BitOr(dst~ : Int32, a~ : Int32, b~ : Int32)
  BitXor(dst~ : Int32, a~ : Int32, b~ : Int32)
  Shl(dst~ : Int32, a~ : Int32, b~ : Int32)
  Shr(dst~ : Int32, a~ : Int32, b~ : Int32)
  LShr(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpLt(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpEq(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpLe(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpGt(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpNe(dst~ : Int32, a~ : Int32, b~ : Int32)
  Select(dst~ : Int32, cond~ : Int32, a~ : Int32, b~ : Int32)
  Cast(dst~ : Int32, src~ : Int32)
  Alloca(dst~ : Int32)
  LoadMem(dst~ : Int32, ptr~ : Int32)
  StoreMem(ptr~ : Int32, val~ : Int32)
  Call(dst~ : Int32, callee~ : String, args~ : Array[Int32])
  TailCall(callee~ : String, args~ : Array[Int32])
  Invoke(
    dst~ : Int32,
    callee~ : String,
    args~ : Array[Int32],
    normal_pc~ : Int32,
    unwind_pc~ : Int32,
  )
  LandingPad(dst~ : Int32)
  VecPack4(dst~ : Int32, a~ : Int32, b~ : Int32, c~ : Int32, d~ : Int32)
  VecLane(dst~ : Int32, vec~ : Int32, lane~ : Int32)
  VecBin(dst~ : Int32, kind~ : Int32, a~ : Int32, b~ : Int32)
  Jump(pc~ : Int32, moves~ : Array[(Int32, Int32)])
  JumpIf(
    cond~ : Int32,
    t_pc~ : Int32,
    t_moves~ : Array[(Int32, Int32)],
    f_pc~ : Int32,
    f_moves~ : Array[(Int32, Int32)],
  )
  Switch(val~ : Int32, cases~ : Array[(Int32, Int32)], default_pc~ : Int32)
  Ret(src~ : Int32?)
}

///|
priv struct CompiledFunc {
  param_regs : Array[Int32]
  num_regs : Int32
  block_start : Array[Int32]
  code : Array[VmOp]
}

///|
fn compile_ir_func(func : @ir.Function) -> CompiledFunc {
  let block_params : Array[Array[Int32]] = Array::makei(func.blocks.length(), fn(
    _,
  ) {
    []
  })
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      match func.inst_at(vid) {
        BlockParam(index~, ..) => {
          while block_params[b].length() <= index {
            block_params[b].push(0)
          }
          block_params[b][index] = vid
        }
        _ => ()
      }
    }
  }
  let block_start : Array[Int32] = Array::make(func.blocks.length(), 0)
  let code : Array[VmOp] = []
  for b = 0; b < func.blocks.length(); b = b + 1 {
    block_start[b] = code.length()
    for vid in func.blocks[b].insts {
      let op = match func.inst_at(vid) {
        Param(..) | BlockParam(..) | MemDef(..) | MemUse(..) | MemPhi(..) => Nop
        ConstI32(c) => LoadConst(dst=vid, val=c.to_int64())
        ConstI64(c) => LoadConst(dst=vid, val=c)
        ConstF32(c) => LoadConst(dst=vid, val=c.to_int64())
        ConstF64(c) => LoadConst(dst=vid, val=c.to_int64())
        Add(a, b2, V128) => VecBin(dst=vid, kind=0, a~, b=b2)
        Sub(a, b2, V128) => VecBin(dst=vid, kind=1, a~, b=b2)
        Mul(a, b2, V128) => VecBin(dst=vid, kind=2, a~, b=b2)
        BitAnd(a, b2, V128) => VecBin(dst=vid, kind=3, a~, b=b2)
        BitOr(a, b2, V128) => VecBin(dst=vid, kind=4, a~, b=b2)
        BitXor(a, b2, V128) => VecBin(dst=vid, kind=5, a~, b=b2)
        Add(a, b2, _) => Add(dst=vid, a~, b=b2)
        Sub(a, b2, _) => Sub(dst=vid, a~, b=b2)
        Mul(a, b2, _) => Mul(dst=vid, a~, b=b2)
        Div(a, b2, _) => Div(dst=vid, a~, b=b2)
        UDiv(a, b2, _) => UDiv(dst=vid, a~, b=b2)
        Rem(a, b2, _) | URem(a, b2, _) => Rem(dst=vid, a~, b=b2)
        BitAnd(a, b2, _) => BitAnd(dst=vid, a~, b=b2)
        BitOr(a, b2, _) => BitOr(dst=vid, a~, b=b2)
        BitXor(a, b2, _) => BitXor(dst=vid, a~, b=b2)
        Shl(a, b2, _) => Shl(dst=vid, a~, b=b2)
        Shr(a, b2, _) => Shr(dst=vid, a~, b=b2)
        LShr(a, b2, _) => LShr(dst=vid, a~, b=b2)
        CmpLt(a, b2, _) | CmpULt(a, b2, _) => CmpLt(dst=vid, a~, b=b2)
        CmpEq(a, b2, _) => CmpEq(dst=vid, a~, b=b2)
        CmpLe(a, b2, _) | CmpULe(a, b2, _) => CmpLe(dst=vid, a~, b=b2)
        CmpGt(a, b2, _) => CmpGt(dst=vid, a~, b=b2)
        CmpNe(a, b2, _) => CmpNe(dst=vid, a~, b=b2)
        Cast(_, src, _) => Cast(dst=vid, src~)
        Select(c, a, b2, _) => Select(dst=vid, cond=c, a~, b=b2)
        GetElemPtr(base~, index~, ..) => Add(dst=vid, a=base, b=index)
        Alloca(_) => Alloca(dst=vid)
        Load(p, _) | AtomicLoad(ptr=p, ..) => LoadMem(dst=vid, ptr=p)
        Store(p, v) | AtomicStore(ptr=p, val=v) => StoreMem(ptr=p, val=v)
        AtomicRmw(ptr=p, ..) => LoadMem(dst=vid, ptr=p)
        GlobalAddr(..) | Custom(..) => LoadConst(dst=vid, val=0L)
        Call(callee~, args~, ..) => Call(dst=vid, callee~, args~)
        CallIndirect(callee~, ..) => Cast(dst=vid, src=callee)
        TailCall(callee~, args~, ..) => TailCall(callee~, args~)
        Invoke(callee~, args~, normal~, unwind~, ..) =>
          Invoke(dst=vid, callee~, args~, normal_pc=normal, unwind_pc=unwind)
        LandingPad(..) => LandingPad(dst=vid)
        VecPack4(a, b2, c, d) => VecPack4(dst=vid, a~, b=b2, c~, d~)
        VecLane(v, lane) => VecLane(dst=vid, vec=v, lane~)
        Br(t) => Jump(pc=t, moves=[])
        BrArgs(t, args) => {
          let moves : Array[(Int32, Int32)] = []
          for i = 0; i < args.length(); i = i + 1 {
            if i < block_params[t].length() {
              moves.push((block_params[t][i], args[i]))
            }
          }
          Jump(pc=t, moves~)
        }
        CondBr(c, t1, t2) =>
          JumpIf(cond=c, t_pc=t1, t_moves=[], f_pc=t2, f_moves=[])
        CondBrArgs(c, t1, a1, t2, a2) => {
          let m1 : Array[(Int32, Int32)] = []
          for i = 0; i < a1.length(); i = i + 1 {
            if i < block_params[t1].length() {
              m1.push((block_params[t1][i], a1[i]))
            }
          }
          let m2 : Array[(Int32, Int32)] = []
          for i = 0; i < a2.length(); i = i + 1 {
            if i < block_params[t2].length() {
              m2.push((block_params[t2][i], a2[i]))
            }
          }
          JumpIf(cond=c, t_pc=t1, t_moves=m1, f_pc=t2, f_moves=m2)
        }
        Switch(val~, cases~, default~) =>
          Switch(val~, cases~, default_pc=default)
        Ret(src) => Ret(src~)
      }
      code.push(op)
    }
  }
  for i = 0; i < code.length(); i = i + 1 {
    code[i] = match code[i] {
      Jump(pc=b, moves~) => Jump(pc=block_start[b], moves~)
      JumpIf(cond~, t_pc=b1, t_moves~, f_pc=b2, f_moves~) =>
        JumpIf(
          cond~,
          t_pc=block_start[b1],
          t_moves~,
          f_pc=block_start[b2],
          f_moves~,
        )
      Switch(val~, cases~, default_pc=db) =>
        Switch(
          val~,
          cases=cases.map(c => (c.0, block_start[c.1])),
          default_pc=block_start[db],
        )
      Invoke(dst~, callee~, args~, normal_pc=bn, unwind_pc=bu) =>
        Invoke(
          dst~,
          callee~,
          args~,
          normal_pc=block_start[bn],
          unwind_pc=block_start[bu],
        )
      other => other
    }
  }
  {
    param_regs: func.param_values.copy(),
    num_regs: func.arena.length() + 1,
    block_start,
    code,
  }
}
