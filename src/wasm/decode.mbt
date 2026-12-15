// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn read_u32_leb(b : BytesView, pos : Ref[Int32]) -> Int32 raise @ir.Refused {
  let (v, used) = @leb128.decode(b, at=pos.val) catch {
    err => raise @ir.Refused::InvalidOperand(Show::to_string(err))
  }
  pos.val += used
  v.to_int()
}

///|
fn read_i64_leb(b : BytesView, pos : Ref[Int32]) -> Int64 raise @ir.Refused {
  let (v, used) = @leb128.decode_signed(b, at=pos.val) catch {
    err => raise @ir.Refused::InvalidOperand(Show::to_string(err))
  }
  pos.val += used
  v
}

///|
fn ir_type_from_wasm(byte : Byte) -> @ir.Type {
  match byte {
    b'\x7f' => @ir.Type::I32
    b'\x7e' => @ir.Type::I64
    b'\x7d' => @ir.Type::F32
    b'\x7c' => @ir.Type::F64
    b'\x7b' => @ir.Type::V128
    _ => @ir.Type::I32
  }
}

///|
fn pop_val(stack : Array[@ir.ValueId]) -> @ir.ValueId raise @ir.Refused {
  match stack.pop() {
    Some(v) => v
    None => raise @ir.Refused::InvalidOperand("wasm operand stack underflow")
  }
}

///|
fn decode_utf8_slice(b : BytesView, start : Int32, len : Int32) -> String {
  let sb = StringBuilder()
  for i in 0..<len {
    sb.write_char(b[start + i].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
/// Decodes a standard WebAssembly binary module (`.wasm`) and lifts its
/// functions back into a verified `@ir.Module`.
pub fn decode_wasm(bytes : BytesView) -> @ir.Module raise @ir.Refused {
  if bytes.length() < 8 {
    raise @ir.Refused::InvalidBlock("wasm binary too short")
  }
  let expected_hdr = b"\x00\x61\x73\x6d\x01\x00\x00\x00"
  for i in 0..<8 {
    if bytes[i] != expected_hdr[i] {
      raise @ir.Refused::InvalidBlock("invalid wasm magic/version header")
    }
  }
  let pos : Ref[Int32] = { val: 8, }
  let types : Array[(Array[@ir.Type], @ir.Type)] = []
  let func_type_idxs : Array[Int32] = []
  let export_names : Map[Int32, String] = Map([])
  let bodies : Array[BytesView] = []

  while pos.val < bytes.length() {
    let sec_id = bytes[pos.val]
    pos.val += 1
    let sec_len = read_u32_leb(bytes, pos)
    let sec_end = pos.val + sec_len
    if sec_end > bytes.length() {
      raise @ir.Refused::InvalidBlock("truncated wasm section")
    }
    match sec_id {
      b'\x01' => {
        let count = read_u32_leb(bytes, pos)
        for _ in 0..<count {
          let _form = bytes[pos.val]
          pos.val += 1
          let np = read_u32_leb(bytes, pos)
          let params : Array[@ir.Type] = []
          for _ in 0..<np {
            params.push(ir_type_from_wasm(bytes[pos.val]))
            pos.val += 1
          }
          let nr = read_u32_leb(bytes, pos)
          let ret = if nr == 0 {
            @ir.Type::Void
          } else {
            let t = ir_type_from_wasm(bytes[pos.val])
            pos.val += nr
            t
          }
          types.push((params, ret))
        }
      }
      b'\x03' => {
        let count = read_u32_leb(bytes, pos)
        for _ in 0..<count {
          func_type_idxs.push(read_u32_leb(bytes, pos))
        }
      }
      b'\x07' => {
        let count = read_u32_leb(bytes, pos)
        for _ in 0..<count {
          let nlen = read_u32_leb(bytes, pos)
          let name = decode_utf8_slice(bytes, pos.val, nlen)
          pos.val += nlen
          let kind = bytes[pos.val]
          pos.val += 1
          let idx = read_u32_leb(bytes, pos)
          if kind == b'\x00' {
            export_names[idx] = name
          }
        }
      }
      b'\x0a' => {
        let count = read_u32_leb(bytes, pos)
        for _ in 0..<count {
          let blen = read_u32_leb(bytes, pos)
          let bstart = pos.val
          bodies.push(bytes[bstart:bstart + blen])
          pos.val += blen
        }
      }
      _ => pos.val = sec_end
    }
    pos.val = sec_end
  }

  let func_names : Array[String] = []
  for i in 0..<func_type_idxs.length() {
    func_names.push(export_names.get(i).unwrap_or("func_" + i.to_string()))
  }
  let mod = @ir.Module::new("decoded_wasm")
  for i in 0..<func_type_idxs.length() {
    let tidx = func_type_idxs[i]
    if tidx < 0 || tidx >= types.length() {
      raise @ir.Refused::InvalidBlock("wasm type index out of bounds")
    }
    if i >= bodies.length() {
      raise @ir.Refused::InvalidBlock("wasm code section count mismatch")
    }
    let (params, ret) = types[tidx]
    let f = @ir.Function::new(func_names[i], params, ret)
    let b = bodies[i]
    let bp : Ref[Int32] = { val: 0, }
    let local_decls = read_u32_leb(b, bp)
    for _ in 0..<local_decls {
      let _cnt = read_u32_leb(b, bp)
      bp.val += 1
    }
    let stack : Array[@ir.ValueId] = []
    let mut cur_blk = 0
    // Track simple structured `if (result i32) ... else ... end` blocks
    let mut if_state : (Int32, Int32, Int32, Int32, Bool)? = None
    while bp.val < b.length() {
      let op = b[bp.val]
      bp.val += 1
      match op {
        b'\x20' => {
          let lidx = read_u32_leb(b, bp)
          if lidx < 0 || lidx >= f.param_values.length() {
            raise @ir.Refused::InvalidOperand("wasm local index out of bounds")
          }
          stack.push(f.param(lidx))
        }
        b'\x41' => {
          let c = read_i64_leb(b, bp).to_int()
          stack.push(f.emit(cur_blk, ConstI32(c)))
        }
        b'\x42' => {
          let c = read_i64_leb(b, bp)
          stack.push(f.emit(cur_blk, ConstI64(c)))
        }
        b'\x46' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, CmpEq(lhs, rhs, I32)))
        }
        b'\x47' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, CmpNe(lhs, rhs, I32)))
        }
        b'\x48' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, CmpLt(lhs, rhs, I32)))
        }
        b'\x4a' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, CmpGt(lhs, rhs, I32)))
        }
        b'\x4c' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, CmpLe(lhs, rhs, I32)))
        }
        b'\x6a' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, Add(lhs, rhs, I32)))
        }
        b'\x6b' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, Sub(lhs, rhs, I32)))
        }
        b'\x6c' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, Mul(lhs, rhs, I32)))
        }
        b'\x6d' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, Div(lhs, rhs, I32)))
        }
        b'\x71' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, BitAnd(lhs, rhs, I32)))
        }
        b'\x72' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, BitOr(lhs, rhs, I32)))
        }
        b'\x73' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, BitXor(lhs, rhs, I32)))
        }
        b'\x74' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, Shl(lhs, rhs, I32)))
        }
        b'\x75' => {
          let rhs = pop_val(stack)
          let lhs = pop_val(stack)
          stack.push(f.emit(cur_blk, Shr(lhs, rhs, I32)))
        }
        b'\x1b' => {
          let cond = pop_val(stack)
          let v2 = pop_val(stack)
          let v1 = pop_val(stack)
          stack.push(f.emit(cur_blk, Select(cond, v1, v2, I32)))
        }
        b'\x10' => {
          let target_idx = read_u32_leb(b, bp)
          if target_idx < 0 || target_idx >= func_names.length() {
            raise @ir.Refused::InvalidOperand("wasm call index out of bounds")
          }
          let target_name = func_names[target_idx]
          let (tparams, tret) = types[func_type_idxs[target_idx]]
          let rev_args : Array[@ir.ValueId] = []
          for _ in 0..<tparams.length() {
            rev_args.push(pop_val(stack))
          }
          let args : Array[@ir.ValueId] = []
          let mut k = rev_args.length() - 1
          while k >= 0 {
            args.push(rev_args[k])
            k -= 1
          }
          stack.push(f.emit(cur_blk, Call(callee=target_name, args~, ty=tret)))
        }
        b'\x04' => {
          if bp.val >= b.length() {
            raise @ir.Refused::InvalidBlock("truncated wasm if blocktype")
          }
          let _bt = b[bp.val]
          bp.val += 1
          let cond = pop_val(stack)
          let then_b = f.add_block("if_then")
          let else_b = f.add_block("if_else")
          let join_b = f.add_block("if_join")
          let _ = f.emit(cur_blk, CondBr(cond, then_b, else_b))
          if_state = Some((then_b, else_b, join_b, 0, false))
          cur_blk = then_b
        }
        b'\x05' =>
          match if_state {
            Some((then_b, else_b, join_b, _, _)) => {
              let tv = pop_val(stack)
              let _ = f.emit(then_b, BrArgs(join_b, [tv]))
              if_state = Some((then_b, else_b, join_b, tv, true))
              cur_blk = else_b
            }
            None => ()
          }
        b'\x0b' =>
          match if_state {
            Some((_, else_b, join_b, _, true)) => {
              let ev = pop_val(stack)
              let _ = f.emit(else_b, BrArgs(join_b, [ev]))
              let joined = f.emit(
                join_b,
                BlockParam(block=join_b, index=0, ty=I32),
              )
              stack.push(joined)
              if_state = None
              cur_blk = join_b
            }
            _ =>
              if bp.val == b.length() {
                if ret == @ir.Type::Void {
                  let _ = f.emit(cur_blk, Ret(None))
                } else {
                  let rv = pop_val(stack)
                  let _ = f.emit(cur_blk, Ret(Some(rv)))
                }
              }
          }
        b'\x0f' =>
          if ret == @ir.Type::Void {
            let _ = f.emit(cur_blk, Ret(None))
          } else {
            let rv = pop_val(stack)
            let _ = f.emit(cur_blk, Ret(Some(rv)))
          }
        _ => ()
      }
    }
    @ir.verify_function(f)
    mod.add_function(f)
  }
  mod
}
