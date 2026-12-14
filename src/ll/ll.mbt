///|
fn ll_type(ty : @ir.Type) -> String {
  match ty {
    I32 => "i32"
    I64 => "i64"
    F32 => "float"
    F64 => "double"
    Ptr => "ptr"
    Void => "void"
  }
}

///|
/// Emit human-readable LLVM IR (.ll) text for `mod`.
pub fn emit_llvm_ir(mod : @ir.Module) -> String {
  let sb = StringBuilder()
  sb.write_string("; ModuleID = '\{mod.name}'\n\n")
  for f in mod.functions {
    sb.write_string("define \{ll_type(f.ret_type)} @\{f.name}(")
    for i = 0; i < f.params.length(); i = i + 1 {
      if i > 0 {
        sb.write_string(", ")
      }
      sb.write_string("\{ll_type(f.params[i])} %v\{f.param_values[i]}")
    }
    sb.write_string(") {\n")
    for blk in f.blocks {
      sb.write_string("\{blk.name}:\n")
      for vid in blk.insts {
        match f.inst_at(vid) {
          ConstI32(c) => sb.write_string("  %v\{vid} = add i32 0, \{c}\n")
          ConstI64(c) => sb.write_string("  %v\{vid} = add i64 0, \{c}\n")
          Add(a, b, ty) =>
            sb.write_string("  %v\{vid} = add \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Sub(a, b, ty) =>
            sb.write_string("  %v\{vid} = sub \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Mul(a, b, ty) =>
            sb.write_string("  %v\{vid} = mul \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Div(a, b, ty) =>
            sb.write_string("  %v\{vid} = sdiv \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Br(t) => sb.write_string("  br label %\{f.blocks[t].name}\n")
          CondBr(c, t1, t2) =>
            sb.write_string(
              "  br i1 %v\{c}, label %\{f.blocks[t1].name}, label %\{f.blocks[t2].name}\n",
            )
          Ret(Some(v)) =>
            sb.write_string("  ret \{ll_type(f.ret_type)} %v\{v}\n")
          Ret(None) => sb.write_string("  ret void\n")
          _ => ()
        }
      }
    }
    sb.write_string("}\n\n")
  }
  sb.to_string()
}
