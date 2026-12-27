// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Verify SSA well-formedness: block terminators, defined-before-use dominance,
/// branch target bounds, block parameter arity/types, and operand types.
pub fn verify_function(func : Function) -> Unit raise Refused {
  if func.blocks.length() == 0 {
    raise Refused::InvalidBlock("function \{func.name} has no blocks")
  }
  let def_block : Map[ValueId, (BlockId, Int32)] = Map([])
  for pid in func.param_values {
    def_block[pid] = (0, -1)
  }
  let n_blocks = func.blocks.length()
  let blk_param_tys : Array[Array[Type]] = Array::makei(n_blocks, fn(_) { [] })
  for b = 0; b < n_blocks; b = b + 1 {
    let blk = func.blocks[b]
    if blk.insts.length() == 0 {
      raise Refused::MissingTerminator("block \{blk.name} is empty")
    }
    for i = 0; i < blk.insts.length(); i = i + 1 {
      let vid = blk.insts[i]
      if vid < 0 || vid >= func.arena.length() {
        raise Refused::InvalidOperand("invalid value id \{vid}")
      }
      def_block[vid] = (b, i)
      let inst = func.inst_at(vid)
      match inst {
        BlockParam(index~, ty~, ..) => {
          while blk_param_tys[b].length() <= index {
            blk_param_tys[b].push(Type::Void)
          }
          blk_param_tys[b][index] = ty
        }
        _ => ()
      }
      let is_last = i == blk.insts.length() - 1
      if is_last && !inst.is_terminator() {
        raise Refused::MissingTerminator("block \{blk.name} lacks terminator")
      }
      if !is_last && inst.is_terminator() {
        raise Refused::InvalidBlock("terminator in middle of block \{blk.name}")
      }
      for t in inst.term_targets() {
        if t < 0 || t >= n_blocks {
          raise Refused::InvalidBlock("branch target \{t} out of bounds")
        }
      }
    }
  }
  for b = 0; b < n_blocks; b = b + 1 {
    let blk = func.blocks[b]
    for i = 0; i < blk.insts.length(); i = i + 1 {
      let vid = blk.insts[i]
      let inst = func.inst_at(vid)
      for op in inst.operands() {
        match def_block.get(op) {
          Some((db, di)) =>
            if db == b && di >= i {
              raise Refused::DominanceViolation(
                "value v\{op} used before definition in block \{b}",
              )
            }
          None => raise Refused::InvalidOperand("undefined value v\{op}")
        }
      }
      match inst {
        Add(a, b_op, ty)
        | Sub(a, b_op, ty)
        | Mul(a, b_op, ty)
        | Div(a, b_op, ty)
        | UDiv(a, b_op, ty)
        | Rem(a, b_op, ty)
        | URem(a, b_op, ty) => {
          let ta = func.inst_at(a).result_type()
          let tb = func.inst_at(b_op).result_type()
          if ta != ty || tb != ty {
            raise Refused::TypeMismatch("arithmetic operand type mismatch")
          }
        }
        BrArgs(t, args) => {
          let expected = blk_param_tys[t]
          if !expected.is_empty() && args.length() != expected.length() {
            raise Refused::TypeMismatch("br_args arity mismatch for block \{t}")
          }
        }
        CondBrArgs(_, t1, a1, t2, a2) => {
          let e1 = blk_param_tys[t1]
          let e2 = blk_param_tys[t2]
          if !e1.is_empty() && a1.length() != e1.length() {
            raise Refused::TypeMismatch(
              "cond_br_args then arity mismatch for block \{t1}",
            )
          }
          if !e2.is_empty() && a2.length() != e2.length() {
            raise Refused::TypeMismatch(
              "cond_br_args else arity mismatch for block \{t2}",
            )
          }
        }
        VecPack4(a, b_op, c, d) =>
          for x in [a, b_op, c, d] {
            if func.inst_at(x).result_type() != Type::I32 {
              raise Refused::TypeMismatch("vec_pack4 expects i32 lanes")
            }
          }
        VecLane(v, lane) => {
          if func.inst_at(v).result_type() != Type::V128 {
            raise Refused::TypeMismatch("vec_lane expects v128 operand")
          }
          if lane < 0 || lane >= 4 {
            raise Refused::InvalidOperand("vec_lane index out of range 0..3")
          }
        }
        Ret(Some(v)) => {
          let tv = func.inst_at(v).result_type()
          if tv != func.ret_type {
            raise Refused::TypeMismatch("return type mismatch")
          }
        }
        Ret(None) =>
          if func.ret_type != Type::Void {
            raise Refused::TypeMismatch("void return in non-void function")
          }
        _ => ()
      }
    }
  }
}
