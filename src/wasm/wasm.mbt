///|
fn write_section(out : @buffer.Buffer, id : Byte, payload : Bytes) -> Unit {
  out.write_byte(id)
  @leb128.write(out, payload.length().to_uint64())
  out.write_bytesview(payload[:])
}

///|
fn wasm_val_type(ty : @ir.Type) -> Byte {
  match ty {
    I32 => b'\x7f'
    I64 => b'\x7e'
    F32 => b'\x7d'
    F64 => b'\x7c'
    V128 => b'\x7b'
    Ptr | Struct(_) | Void => b'\x7f'
  }
}

///|
fn emit_expr_for(
  func : @ir.Function,
  vid : @ir.ValueId,
  body : @buffer.Buffer,
  func_indices : Map[String, Int32],
) -> Unit {
  match func.inst_at(vid) {
    Param(index~, ..) => {
      body.write_byte(b'\x20')
      @leb128.write(body, index.to_uint64())
    }
    ConstI32(c) => {
      body.write_byte(b'\x41')
      @leb128.write_signed(body, c.to_int64())
    }
    Add(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x6a')
    }
    Sub(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x6b')
    }
    Mul(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x6c')
    }
    Div(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x6d')
    }
    BitAnd(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x71')
    }
    BitOr(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x72')
    }
    BitXor(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x73')
    }
    Shl(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x74')
    }
    Shr(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x75')
    }
    CmpLt(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x48')
    }
    CmpEq(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x46')
    }
    CmpNe(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x47')
    }
    CmpGt(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x4a')
    }
    CmpLe(a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      body.write_byte(b'\x4c')
    }
    Select(c, a, b, _) => {
      emit_expr_for(func, a, body, func_indices)
      emit_expr_for(func, b, body, func_indices)
      emit_expr_for(func, c, body, func_indices)
      body.write_byte(b'\x1b')
    }
    Call(callee~, args~, ..) => {
      for a in args {
        emit_expr_for(func, a, body, func_indices)
      }
      match func_indices.get(callee) {
        Some(fidx) => {
          body.write_byte(b'\x10')
          @leb128.write(body, fidx.to_uint64())
        }
        None => ()
      }
    }
    VecLane(vec_vid, lane) => {
      let lane_idx = lane & 3
      fn pack_lane(p : @ir.ValueId, k : Int32) -> @ir.ValueId? {
        match func.inst_at(p) {
          VecPack4(v0, v1, v2, v3) =>
            Some(
              match k {
                0 => v0
                1 => v1
                2 => v2
                _ => v3
              },
            )
          _ => None
        }
      }

      match func.inst_at(vec_vid) {
        VecPack4(_, _, _, _) =>
          match pack_lane(vec_vid, lane_idx) {
            Some(lv) => emit_expr_for(func, lv, body, func_indices)
            None => ()
          }
        Add(va, vb, V128) =>
          match (pack_lane(va, lane_idx), pack_lane(vb, lane_idx)) {
            (Some(la), Some(lb)) => {
              emit_expr_for(func, la, body, func_indices)
              emit_expr_for(func, lb, body, func_indices)
              body.write_byte(b'\x6a')
            }
            _ => ()
          }
        Sub(va, vb, V128) =>
          match (pack_lane(va, lane_idx), pack_lane(vb, lane_idx)) {
            (Some(la), Some(lb)) => {
              emit_expr_for(func, la, body, func_indices)
              emit_expr_for(func, lb, body, func_indices)
              body.write_byte(b'\x6b')
            }
            _ => ()
          }
        Mul(va, vb, V128) =>
          match (pack_lane(va, lane_idx), pack_lane(vb, lane_idx)) {
            (Some(la), Some(lb)) => {
              emit_expr_for(func, la, body, func_indices)
              emit_expr_for(func, lb, body, func_indices)
              body.write_byte(b'\x6c')
            }
            _ => ()
          }
        BitAnd(va, vb, V128) =>
          match (pack_lane(va, lane_idx), pack_lane(vb, lane_idx)) {
            (Some(la), Some(lb)) => {
              emit_expr_for(func, la, body, func_indices)
              emit_expr_for(func, lb, body, func_indices)
              body.write_byte(b'\x71')
            }
            _ => ()
          }
        BitOr(va, vb, V128) =>
          match (pack_lane(va, lane_idx), pack_lane(vb, lane_idx)) {
            (Some(la), Some(lb)) => {
              emit_expr_for(func, la, body, func_indices)
              emit_expr_for(func, lb, body, func_indices)
              body.write_byte(b'\x72')
            }
            _ => ()
          }
        BitXor(va, vb, V128) =>
          match (pack_lane(va, lane_idx), pack_lane(vb, lane_idx)) {
            (Some(la), Some(lb)) => {
              emit_expr_for(func, la, body, func_indices)
              emit_expr_for(func, lb, body, func_indices)
              body.write_byte(b'\x73')
            }
            _ => ()
          }
        _ => ()
      }
    }
    _ => ()
  }
}

///|
/// Emit a standard WebAssembly binary module (.wasm) for `mod`.
pub fn emit_wasm(mod : @ir.Module) -> Bytes raise @ir.Refused {
  for f in mod.functions {
    @ir.verify_function(f)
  }
  let out = Buffer()
  // Magic + version 1
  out.write_bytesview(b"\x00\x61\x73\x6d\x01\x00\x00\x00"[:])
  // Section 1: Type
  let type_buf = Buffer()
  @leb128.write(type_buf, mod.functions.length().to_uint64())
  for f in mod.functions {
    type_buf.write_byte(b'\x60')
    @leb128.write(type_buf, f.params.length().to_uint64())
    for p in f.params {
      type_buf.write_byte(wasm_val_type(p))
    }
    if f.ret_type == @ir.Type::Void {
      @leb128.write(type_buf, 0UL)
    } else {
      @leb128.write(type_buf, 1UL)
      type_buf.write_byte(wasm_val_type(f.ret_type))
    }
  }
  write_section(out, b'\x01', type_buf.to_bytes())
  // Section 3: Function
  let func_buf = Buffer()
  @leb128.write(func_buf, mod.functions.length().to_uint64())
  for i = 0; i < mod.functions.length(); i = i + 1 {
    @leb128.write(func_buf, i.to_uint64())
  }
  write_section(out, b'\x03', func_buf.to_bytes())
  // Section 7: Export
  let exp_buf = Buffer()
  @leb128.write(exp_buf, mod.functions.length().to_uint64())
  for i = 0; i < mod.functions.length(); i = i + 1 {
    let name_bytes = @utf8.encode(mod.functions[i].name)
    @leb128.write(exp_buf, name_bytes.length().to_uint64())
    exp_buf.write_bytesview(name_bytes[:])
    exp_buf.write_byte(b'\x00')
    @leb128.write(exp_buf, i.to_uint64())
  }
  write_section(out, b'\x07', exp_buf.to_bytes())
  // Section 10: Code
  let func_indices : Map[String, Int32] = Map([])
  for i = 0; i < mod.functions.length(); i = i + 1 {
    func_indices[mod.functions[i].name] = i
  }
  let code_buf = Buffer()
  @leb128.write(code_buf, mod.functions.length().to_uint64())
  for f in mod.functions {
    let body = Buffer()
    @leb128.write(body, 0UL) // 0 locals
    let entry = f.blocks[0]
    let last_vid = entry.insts[entry.insts.length() - 1]
    match f.inst_at(last_vid) {
      Ret(Some(rv)) => emit_expr_for(f, rv, body, func_indices)
      CondBr(cond, tb, eb) => {
        emit_expr_for(f, cond, body, func_indices)
        body.write_byte(b'\x04') // if
        body.write_byte(wasm_val_type(f.ret_type))
        let tblk = f.blocks[tb]
        let tlast = tblk.insts[tblk.insts.length() - 1]
        match f.inst_at(tlast) {
          Ret(Some(rv)) => emit_expr_for(f, rv, body, func_indices)
          _ => ()
        }
        body.write_byte(b'\x05') // else
        let eblk = f.blocks[eb]
        let elast = eblk.insts[eblk.insts.length() - 1]
        match f.inst_at(elast) {
          Ret(Some(rv)) => emit_expr_for(f, rv, body, func_indices)
          _ => ()
        }
        body.write_byte(b'\x0b') // end if
      }
      _ => ()
    }
    body.write_byte(b'\x0b') // end
    let body_bytes = body.to_bytes()
    @leb128.write(code_buf, body_bytes.length().to_uint64())
    code_buf.write_bytesview(body_bytes[:])
  }
  write_section(out, b'\x0a', code_buf.to_bytes())
  out.to_bytes()
}
