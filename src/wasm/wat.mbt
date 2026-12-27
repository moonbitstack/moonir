// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn wat_type_name(ty : @ir.Type) -> String {
  match ty {
    I32 => "i32"
    I64 => "i64"
    F32 => "f32"
    F64 => "f64"
    V128 => "v128"
    Ptr | Struct(_) | Void => "i32"
  }
}

///|
fn emit_wat_expr(
  func : @ir.Function,
  vid : @ir.ValueId,
  sb : StringBuilder,
) -> Unit {
  let bin = fn(op : String, a : @ir.ValueId, b : @ir.ValueId) {
    sb.write_string("(" + op + " ")
    emit_wat_expr(func, a, sb)
    sb.write_string(" ")
    emit_wat_expr(func, b, sb)
    sb.write_string(")")
  }
  match func.inst_at(vid) {
    Param(index~, ..) => sb.write_string("(local.get \{index})")
    ConstI32(c) => sb.write_string("(i32.const \{c})")
    ConstI64(c) => sb.write_string("(i64.const \{c})")
    Add(a, b, _) => bin("i32.add", a, b)
    Sub(a, b, _) => bin("i32.sub", a, b)
    Mul(a, b, _) => bin("i32.mul", a, b)
    Div(a, b, _) => bin("i32.div_s", a, b)
    BitAnd(a, b, _) => bin("i32.and", a, b)
    BitOr(a, b, _) => bin("i32.or", a, b)
    BitXor(a, b, _) => bin("i32.xor", a, b)
    CmpLt(a, b, _) => bin("i32.lt_s", a, b)
    CmpEq(a, b, _) => bin("i32.eq", a, b)
    Select(c, a, b, _) => {
      sb.write_string("(select ")
      emit_wat_expr(func, a, sb)
      sb.write_string(" ")
      emit_wat_expr(func, b, sb)
      sb.write_string(" ")
      emit_wat_expr(func, c, sb)
      sb.write_string(")")
    }
    Call(callee~, args~, ..) => {
      sb.write_string("(call $\{callee}")
      for a in args {
        sb.write_string(" ")
        emit_wat_expr(func, a, sb)
      }
      sb.write_string(")")
    }
    _ => sb.write_string("(i32.const 0)")
  }
}

///|
/// Print a verified `@ir.Module` as folded WebAssembly text format (`.wat`).
pub fn emit_wat(mod : @ir.Module) -> String {
  let sb = StringBuilder()
  sb.write_string("(module\n")
  for f in mod.functions {
    sb.write_string("  (func $\{f.name} (export \"\{f.name}\")")
    for i = 0; i < f.params.length(); i = i + 1 {
      sb.write_string(" (param \{wat_type_name(f.params[i])})")
    }
    if f.ret_type != @ir.Type::Void {
      sb.write_string(" (result \{wat_type_name(f.ret_type)})")
    }
    sb.write_string("\n    ")
    if !f.blocks.is_empty() && !f.blocks[0].insts.is_empty() {
      let entry = f.blocks[0]
      match f.inst_at(entry.insts[entry.insts.length() - 1]) {
        Ret(Some(rv)) => emit_wat_expr(f, rv, sb)
        _ => sb.write_string("(nop)")
      }
    }
    sb.write_string("\n  )\n")
  }
  sb.write_string(")\n")
  sb.to_string()
}
