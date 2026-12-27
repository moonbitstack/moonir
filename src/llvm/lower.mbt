// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn lower_type(ty : @ir.Type) -> @llir.LlvmType {
  match ty {
    I32 => @llir.i32_ty()
    I64 => @llir.i64_ty()
    F32 => @llir.Float
    F64 => @llir.Double
    Ptr => @llir.ptr_ty()
    V128 => @llir.Vector(4, @llir.i32_ty())
    Struct(fields) => @llir.Struct(fields.map(lower_type), false)
    Void => @llir.Void
  }
}

///|
fn op_of(
  func : @ir.Function,
  vid : @ir.ValueId,
  val_map : Map[@ir.ValueId, @llir.Operand],
) -> @llir.Operand {
  match val_map.get(vid) {
    Some(o) => o
    None =>
      match func.inst_at(vid) {
        Param(index~, ty~) =>
          @llir.Param(index, "p" + index.to_string(), lower_type(ty))
        ConstI32(c) => @llir.Const(@llir.Const::i32(c))
        ConstI64(c) => @llir.Const(@llir.Const::i64(c))
        ConstF32(c) => @llir.Const(@llir.Const::f32(c))
        ConstF64(c) => @llir.Const(@llir.Const::f64(c))
        _ => @llir.Const(@llir.Const::i32(0))
      }
  }
}

///|
fn lower_cast(k : @ir.CastKind) -> @llir.CastOp {
  match k {
    SExt => @llir.SExt
    ZExt => @llir.ZExt
    Trunc => @llir.Trunc
    SiToFp => @llir.SiToFp
    UiToFp => @llir.UiToFp
    FpToSi => @llir.FpToSi
    FpToUi => @llir.FpToUi
    FpExt => @llir.FpExt
    FpTrunc => @llir.FpTrunc
    Bitcast => @llir.BitCast
    PtrToInt => @llir.PtrToInt
    IntToPtr => @llir.IntToPtr
  }
}

///|
fn lower_bin_kind(inst : @ir.Inst) -> (@llir.BinOp, @ir.ValueId, @ir.ValueId)? {
  match inst {
    Add(a, b, _) => Some((Add, a, b))
    Sub(a, b, _) => Some((Sub, a, b))
    Mul(a, b, _) => Some((Mul, a, b))
    Div(a, b, _) => Some((SDiv, a, b))
    UDiv(a, b, _) => Some((UDiv, a, b))
    Rem(a, b, _) => Some((SRem, a, b))
    URem(a, b, _) => Some((URem, a, b))
    BitAnd(a, b, _) => Some((And, a, b))
    BitOr(a, b, _) => Some((Or, a, b))
    BitXor(a, b, _) => Some((Xor, a, b))
    Shl(a, b, _) => Some((Shl, a, b))
    Shr(a, b, _) => Some((AShr, a, b))
    LShr(a, b, _) => Some((LShr, a, b))
    _ => None
  }
}

///|
fn lower_icmp_kind(
  inst : @ir.Inst,
) -> (@llir.ICmpPred, @ir.ValueId, @ir.ValueId)? {
  match inst {
    CmpLt(a, b, _) => Some((SLt, a, b))
    CmpEq(a, b, _) => Some((Eq, a, b))
    CmpLe(a, b, _) => Some((SLe, a, b))
    CmpGt(a, b, _) => Some((SGt, a, b))
    CmpNe(a, b, _) => Some((Ne, a, b))
    CmpULt(a, b, _) => Some((ULt, a, b))
    CmpULe(a, b, _) => Some((ULe, a, b))
    _ => None
  }
}

///|
/// Lower a `@moonir.Module` into a pure MoonBit `@moonllvm.Module`, converting
/// basic-block parameters into standard LLVM `Phi` instructions.
pub fn lower_to_llvm(mod : @ir.Module) -> @llir.Module {
  let out = @llir.Module::new(mod.name)
  for ext in mod.externs {
    let params = ext.params.map(p => @llir.Param::new(lower_type(p)))
    out.add_func(
      @llir.Func::new(
        ext.name,
        lower_type(ext.ret_type),
        params,
        linkage=@llir.External,
      ),
    )
  }
  for g in mod.globals {
    out.add_global(
      @llir.Global::new(
        g.name,
        @llir.Array(g.bytes.length().to_int64(), @llir.i8_ty()),
        is_constant=!g.mutable,
      ),
    )
  }
  for f in mod.functions {
    let params : Array[@llir.Param] = []
    for i = 0; i < f.params.length(); i = i + 1 {
      params.push(
        @llir.Param::new(lower_type(f.params[i]), name="p" + i.to_string()),
      )
    }
    let lf = @llir.Func::new(f.name, lower_type(f.ret_type), params)
    let val_map : Map[@ir.ValueId, @llir.Operand] = Map([])
    for i = 0; i < f.param_values.length(); i = i + 1 {
      val_map[f.param_values[i]] = @llir.Param(
        i,
        "p" + i.to_string(),
        lower_type(f.params[i]),
      )
    }
    let blk_names : Array[String] = f.blocks.map(b => b.name)
    let phi_edges : Map[(Int32, Int32), Array[@llir.PhiEdge]] = Map([])
    let push_edge = fn(
      tb : Int32,
      idx : Int32,
      from_name : String,
      val : @llir.Operand,
    ) {
      let key = (tb, idx)
      match phi_edges.get(key) {
        Some(arr) => arr.push({ val, block: from_name, })
        None => phi_edges[key] = [{ val, block: from_name, }]
      }
    }
    let no_flags = @llir.IntFlags::none()
    let no_fm = @llir.FastMath::none()
    for b = 0; b < f.blocks.length(); b = b + 1 {
      let blk = f.blocks[b]
      let lb = lf.add_block(blk.name)
      for vid in blk.insts {
        let inst = f.inst_at(vid)
        let rty = lower_type(inst.result_type())
        let emit_val = fn(kind : @llir.InstKind, ty : @llir.LlvmType) {
          let id = lf.fresh_id()
          lb.push(@llir.Inst::new(kind, ty~, result=Some(id)))
          val_map[vid] = @llir.Local(id, ty)
        }
        match lower_bin_kind(inst) {
          Some((op, a, b2)) => {
            emit_val(
              @llir.Bin(
                op,
                no_flags,
                no_fm,
                op_of(f, a, val_map),
                op_of(f, b2, val_map),
              ),
              rty,
            )
            continue
          }
          None => ()
        }
        match lower_icmp_kind(inst) {
          Some((pred, a, b2)) => {
            emit_val(
              @llir.ICmp(pred, op_of(f, a, val_map), op_of(f, b2, val_map)),
              @llir.i1_ty(),
            )
            continue
          }
          None => ()
        }
        match inst {
          Param(..) | MemDef(..) | MemUse(..) | MemPhi(..) => ()
          BlockParam(index~, ty~, ..) =>
            emit_val(
              @llir.Phi(lower_type(ty), phi_edges.get((b, index)).unwrap_or([])),
              lower_type(ty),
            )
          ConstI32(c) => val_map[vid] = @llir.Const(@llir.Const::i32(c))
          ConstI64(c) => val_map[vid] = @llir.Const(@llir.Const::i64(c))
          ConstF32(c) => val_map[vid] = @llir.Const(@llir.Const::f32(c))
          ConstF64(c) => val_map[vid] = @llir.Const(@llir.Const::f64(c))
          Cast(k, v, ty) =>
            emit_val(
              @llir.Cast(lower_cast(k), op_of(f, v, val_map), lower_type(ty)),
              lower_type(ty),
            )
          Select(c, a, b2, _) =>
            emit_val(
              @llir.Select(
                no_fm,
                op_of(f, c, val_map),
                op_of(f, a, val_map),
                op_of(f, b2, val_map),
              ),
              rty,
            )
          Alloca(ty) =>
            emit_val(
              @llir.Alloca(lower_type(ty), None, 4, false),
              @llir.ptr_ty(),
            )
          Load(p, ty) | AtomicLoad(ptr=p, ty~) =>
            emit_val(
              @llir.Load(
                lower_type(ty),
                op_of(f, p, val_map),
                4,
                false,
                NotAtomic,
                System,
              ),
              lower_type(ty),
            )
          Store(p, v) | AtomicStore(ptr=p, val=v) =>
            lb.push(
              @llir.Inst::new(
                @llir.Store(
                  op_of(f, v, val_map),
                  op_of(f, p, val_map),
                  4,
                  false,
                  NotAtomic,
                  System,
                ),
              ),
            )
          Call(callee~, args~, ty~) =>
            emit_val(
              @llir.Call(
                lower_type(ty),
                @llir.Global(callee, @llir.ptr_ty()),
                args.map(a => op_of(f, a, val_map)),
                C,
                false,
                [],
              ),
              lower_type(ty),
            )
          TailCall(callee~, args~, ty~) => {
            let id = lf.fresh_id()
            let t = lower_type(ty)
            lb.push(
              @llir.Inst::new(
                @llir.Call(
                  t,
                  @llir.Global(callee, @llir.ptr_ty()),
                  args.map(a => op_of(f, a, val_map)),
                  C,
                  true,
                  [],
                ),
                ty=t,
                result=Some(id),
              ),
            )
            lb.push(@llir.Inst::new(@llir.Ret(Some(@llir.Local(id, t)))))
          }
          Br(t) => lb.push(@llir.Inst::new(@llir.Br(blk_names[t])))
          BrArgs(t, args) => {
            for i = 0; i < args.length(); i = i + 1 {
              push_edge(t, i, blk.name, op_of(f, args[i], val_map))
            }
            lb.push(@llir.Inst::new(@llir.Br(blk_names[t])))
          }
          CondBr(c, t1, t2) =>
            lb.push(
              @llir.Inst::new(
                @llir.CondBr(op_of(f, c, val_map), blk_names[t1], blk_names[t2]),
              ),
            )
          CondBrArgs(c, t1, a1, t2, a2) => {
            for i = 0; i < a1.length(); i = i + 1 {
              push_edge(t1, i, blk.name, op_of(f, a1[i], val_map))
            }
            for i = 0; i < a2.length(); i = i + 1 {
              push_edge(t2, i, blk.name, op_of(f, a2[i], val_map))
            }
            lb.push(
              @llir.Inst::new(
                @llir.CondBr(op_of(f, c, val_map), blk_names[t1], blk_names[t2]),
              ),
            )
          }
          Switch(val~, cases~, default~) => {
            let lc = cases.map(c => @llir.SwitchCase::{
              val: @llir.Const::i32(c.0),
              target: blk_names[c.1],
            })
            lb.push(
              @llir.Inst::new(
                @llir.Switch(op_of(f, val, val_map), blk_names[default], lc),
              ),
            )
          }
          Ret(Some(v)) =>
            lb.push(@llir.Inst::new(@llir.Ret(Some(op_of(f, v, val_map)))))
          Ret(None) => lb.push(@llir.Inst::new(@llir.Ret(None)))
          _ => ()
        }
      }
    }
    out.add_func(lf)
  }
  out
}
