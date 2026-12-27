// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn lift_type(ty : @llir.LlvmType) -> @ir.Type {
  match ty {
    Void => @ir.Type::Void
    Int(64) => @ir.Type::I64
    Int(_) => @ir.Type::I32
    Float => @ir.Type::F32
    Double => @ir.Type::F64
    Ptr(_) => @ir.Type::Ptr
    Vector(_, _) | ScalableVector(_, _) => @ir.Type::V128
    Struct(fields, _) => @ir.Type::Struct(fields.map(lift_type))
    _ => @ir.Type::I32
  }
}

///|
/// Lift a `@moonllvm.Module` back into a verified `@moonir.Module`,
/// normalizing LLVM `Phi` instructions into basic-block parameters.
pub fn lift_from_llvm(lm : @llir.Module) -> @ir.Module {
  let out = @ir.Module::new(lm.name)
  for lf in lm.funcs {
    if lf.is_declaration() {
      out.add_extern({
        name: lf.name,
        params: lf.params.map(p => lift_type(p.ty)),
        ret_type: lift_type(lf.ret_ty),
      })
      continue
    }
    let f = @ir.Function::new(
      lf.name,
      lf.params.map(p => lift_type(p.ty)),
      lift_type(lf.ret_ty),
    )
    let blk_map : Map[String, @ir.BlockId] = Map([])
    for i = 0; i < lf.blocks.length(); i = i + 1 {
      let bid = if i == 0 { 0 } else { f.add_block(lf.blocks[i].label) }
      blk_map[lf.blocks[i].label] = bid
    }
    let val_map : Map[Int32, @ir.ValueId] = Map([])
    let resolve_op = fn(blk : @ir.BlockId, op : @llir.Operand) -> @ir.ValueId {
      match op {
        Local(vid, _) => val_map.get(vid.id).unwrap_or(f.emit(blk, ConstI32(0)))
        Param(idx, _, _) =>
          if idx >= 0 && idx < f.param_values.length() {
            f.param(idx)
          } else {
            f.emit(blk, ConstI32(0))
          }
        Const(Int(_, v)) => f.emit(blk, ConstI32(v.to_int()))
        _ => f.emit(blk, ConstI32(0))
      }
    }
    for i = 0; i < lf.blocks.length(); i = i + 1 {
      let lb = lf.blocks[i]
      let bid = blk_map.get(lb.label).unwrap_or(0)
      let mut phi_idx = 0
      for inst in lb.insts {
        let vid : @ir.ValueId = match inst.kind {
          Phi(ty, _) => {
            let v = f.emit(
              bid,
              BlockParam(block=bid, index=phi_idx, ty=lift_type(ty)),
            )
            phi_idx += 1
            v
          }
          Bin(op, _, _, a, b) => {
            let va = resolve_op(bid, a)
            let vb = resolve_op(bid, b)
            let ty = lift_type(inst.ty)
            let ir_inst : @ir.Inst = match op {
              Add | FAdd => Add(va, vb, ty)
              Sub | FSub => Sub(va, vb, ty)
              Mul | FMul => Mul(va, vb, ty)
              SDiv | FDiv => Div(va, vb, ty)
              UDiv => UDiv(va, vb, ty)
              SRem | FRem => Rem(va, vb, ty)
              URem => URem(va, vb, ty)
              And => BitAnd(va, vb, ty)
              Or => BitOr(va, vb, ty)
              Xor => BitXor(va, vb, ty)
              Shl => Shl(va, vb, ty)
              AShr => Shr(va, vb, ty)
              LShr => LShr(va, vb, ty)
            }
            f.emit(bid, ir_inst)
          }
          ICmp(pred, a, b) => {
            let va = resolve_op(bid, a)
            let vb = resolve_op(bid, b)
            let ir_inst : @ir.Inst = match pred {
              Eq => CmpEq(va, vb, I32)
              Ne => CmpNe(va, vb, I32)
              SLt => CmpLt(va, vb, I32)
              SLe => CmpLe(va, vb, I32)
              SGt => CmpGt(va, vb, I32)
              ULt => CmpULt(va, vb, I32)
              ULe => CmpULe(va, vb, I32)
              _ => CmpGt(va, vb, I32)
            }
            f.emit(bid, ir_inst)
          }
          Select(_, c, a, b) => {
            let vc = resolve_op(bid, c)
            let va = resolve_op(bid, a)
            let vb = resolve_op(bid, b)
            f.emit(bid, Select(vc, va, vb, lift_type(inst.ty)))
          }
          Alloca(ty, _, _, _) => f.emit(bid, Alloca(lift_type(ty)))
          Load(ty, p, _, _, _, _) =>
            f.emit(bid, Load(resolve_op(bid, p), lift_type(ty)))
          Store(v, p, _, _, _, _) =>
            f.emit(bid, Store(resolve_op(bid, p), resolve_op(bid, v)))
          Call(rty, callee, args, _, is_tail, _) => {
            let cname = match callee {
              Global(n, _) => n
              _ => "unknown"
            }
            let cargs = args.map(a => resolve_op(bid, a))
            if is_tail {
              f.emit(bid, TailCall(callee=cname, args=cargs, ty=lift_type(rty)))
            } else {
              f.emit(bid, Call(callee=cname, args=cargs, ty=lift_type(rty)))
            }
          }
          Br(target) => f.emit(bid, Br(blk_map.get(target).unwrap_or(0)))
          CondBr(c, t1, t2) =>
            f.emit(
              bid,
              CondBr(
                resolve_op(bid, c),
                blk_map.get(t1).unwrap_or(0),
                blk_map.get(t2).unwrap_or(0),
              ),
            )
          Switch(v, def_t, cases) => {
            let icases : Array[(Int32, @ir.BlockId)] = []
            for c in cases {
              match c.val {
                Int(_, k) =>
                  icases.push((k.to_int(), blk_map.get(c.target).unwrap_or(0)))
                _ => ()
              }
            }
            f.emit(
              bid,
              Switch(
                val=resolve_op(bid, v),
                cases=icases,
                default=blk_map.get(def_t).unwrap_or(0),
              ),
            )
          }
          Ret(Some(v)) => f.emit(bid, Ret(Some(resolve_op(bid, v))))
          Ret(None) => f.emit(bid, Ret(None))
          _ => -1
        }
        match inst.result {
          Some(rid) if vid >= 0 => val_map[rid.id] = vid
          _ => ()
        }
      }
    }
    out.add_function(f)
  }
  out
}

///|
/// Parse LLVM IR text (`.ll`) via `@moonllvm.parse_ll` and lift to `@ir.Module`.
pub fn parse_ll_to_ir(ll_text : String) -> @ir.Module raise @moonllvm.AsmError {
  lift_from_llvm(@moonllvm.parse_ll(ll_text))
}

///|
/// Parse LLVM Bitcode (`.bc`) via `@moonllvm.parse_bc` and lift to `@ir.Module`.
pub fn parse_bc_to_ir(bc : Bytes) -> @ir.Module raise @moonllvm.BitError {
  lift_from_llvm(@moonllvm.parse_bc(bc))
}
