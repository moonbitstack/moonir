// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn ll_type(ty : @ir.Type) -> String {
  match ty {
    I32 => "i32"
    I64 => "i64"
    F32 => "float"
    F64 => "double"
    Ptr => "ptr"
    V128 => "<4 x i32>"
    Struct(fields) => {
      let inner = fields.map(ll_type).join(", ")
      "{ " + inner + " }"
    }
    Void => "void"
  }
}

///|
/// Emit human-readable LLVM IR (.ll) text for `mod`.
pub fn emit_llvm_ir(mod : @ir.Module) -> String {
  let sb = StringBuilder()
  sb.write_string("; ModuleID = '\{mod.name}'\n\n")
  for ext in mod.externs {
    let ps = ext.params.map(ll_type).join(", ")
    sb.write_string("declare \{ll_type(ext.ret_type)} @\{ext.name}(\{ps})\n")
  }
  for g in mod.globals {
    let linkage = if g.mutable { "global" } else { "constant" }
    sb.write_string(
      "@\{g.name} = \{linkage} [\{g.bytes.length()} x i8] zeroinitializer\n",
    )
  }
  if !mod.externs.is_empty() || !mod.globals.is_empty() {
    sb.write_string("\n")
  }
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
          ConstF64(c) => sb.write_string("  %v\{vid} = fadd double 0.0, \{c}\n")
          Add(a, b, ty) =>
            sb.write_string("  %v\{vid} = add \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Sub(a, b, ty) =>
            sb.write_string("  %v\{vid} = sub \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Mul(a, b, ty) =>
            sb.write_string("  %v\{vid} = mul \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Div(a, b, ty) =>
            sb.write_string("  %v\{vid} = sdiv \{ll_type(ty)} %v\{a}, %v\{b}\n")
          BitAnd(a, b, ty) =>
            sb.write_string("  %v\{vid} = and \{ll_type(ty)} %v\{a}, %v\{b}\n")
          BitOr(a, b, ty) =>
            sb.write_string("  %v\{vid} = or \{ll_type(ty)} %v\{a}, %v\{b}\n")
          BitXor(a, b, ty) =>
            sb.write_string("  %v\{vid} = xor \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Shl(a, b, ty) =>
            sb.write_string("  %v\{vid} = shl \{ll_type(ty)} %v\{a}, %v\{b}\n")
          Shr(a, b, ty) =>
            sb.write_string("  %v\{vid} = ashr \{ll_type(ty)} %v\{a}, %v\{b}\n")
          CmpLt(a, b, ty) =>
            sb.write_string(
              "  %v\{vid} = icmp slt \{ll_type(ty)} %v\{a}, %v\{b}\n",
            )
          CmpEq(a, b, ty) =>
            sb.write_string(
              "  %v\{vid} = icmp eq \{ll_type(ty)} %v\{a}, %v\{b}\n",
            )
          CmpLe(a, b, ty) =>
            sb.write_string(
              "  %v\{vid} = icmp sle \{ll_type(ty)} %v\{a}, %v\{b}\n",
            )
          CmpGt(a, b, ty) =>
            sb.write_string(
              "  %v\{vid} = icmp sgt \{ll_type(ty)} %v\{a}, %v\{b}\n",
            )
          CmpNe(a, b, ty) =>
            sb.write_string(
              "  %v\{vid} = icmp ne \{ll_type(ty)} %v\{a}, %v\{b}\n",
            )
          Select(c, a, b, ty) =>
            sb.write_string(
              "  %v\{vid} = select i1 %v\{c}, \{ll_type(ty)} %v\{a}, \{ll_type(ty)} %v\{b}\n",
            )
          Alloca(ty) => sb.write_string("  %v\{vid} = alloca \{ll_type(ty)}\n")
          Load(p, ty) =>
            sb.write_string("  %v\{vid} = load \{ll_type(ty)}, ptr %v\{p}\n")
          Store(p, v) => sb.write_string("  store i32 %v\{v}, ptr %v\{p}\n")
          Call(callee~, args~, ty~) => {
            let arg_str = args.map(a => "i32 %v" + a.to_string()).join(", ")
            sb.write_string(
              "  %v\{vid} = call \{ll_type(ty)} @\{callee}(\{arg_str})\n",
            )
          }
          TailCall(callee~, args~, ty~) => {
            let arg_str = args.map(a => "i32 %v" + a.to_string()).join(", ")
            sb.write_string(
              "  %v\{vid} = tail call \{ll_type(ty)} @\{callee}(\{arg_str})\n",
            )
            sb.write_string("  ret \{ll_type(ty)} %v\{vid}\n")
          }
          Invoke(callee~, args~, normal~, unwind~, ty~) => {
            let arg_str = args.map(a => "i32 %v" + a.to_string()).join(", ")
            sb.write_string(
              "  %v\{vid} = invoke \{ll_type(ty)} @\{callee}(\{arg_str}) to label %\{f.blocks[normal].name} unwind label %\{f.blocks[unwind].name}\n",
            )
          }
          LandingPad(ty~) =>
            sb.write_string("  %v\{vid} = landingpad \{ll_type(ty)} cleanup\n")
          VecPack4(a, b, c, d) => {
            sb.write_string(
              "  %v\{vid}_0 = insertelement <4 x i32> undef, i32 %v\{a}, i32 0\n",
            )
            sb.write_string(
              "  %v\{vid}_1 = insertelement <4 x i32> %v\{vid}_0, i32 %v\{b}, i32 1\n",
            )
            sb.write_string(
              "  %v\{vid}_2 = insertelement <4 x i32> %v\{vid}_1, i32 %v\{c}, i32 2\n",
            )
            sb.write_string(
              "  %v\{vid} = insertelement <4 x i32> %v\{vid}_2, i32 %v\{d}, i32 3\n",
            )
          }
          VecLane(v, lane) =>
            sb.write_string(
              "  %v\{vid} = extractelement <4 x i32> %v\{v}, i32 \{lane}\n",
            )
          Br(t) | BrArgs(t, _) =>
            sb.write_string("  br label %\{f.blocks[t].name}\n")
          CondBr(c, t1, t2) | CondBrArgs(c, t1, _, t2, _) =>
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

///|
/// Structural LLVM IR `.ll` validator verifying module header, balanced braces,
/// and function definitions.
pub fn validate_llvm_ir(ir_text : String) -> Bool {
  if !ir_text.contains("; ModuleID =") {
    return false
  }
  let mut depth = 0
  for i in 0..<ir_text.length() {
    let ch = ir_text[i].to_int()
    if ch == 123 {
      depth += 1
    } else if ch == 125 {
      depth -= 1
      if depth < 0 {
        return false
      }
    }
  }
  depth == 0 && (ir_text.contains("define ") || ir_text.contains("declare "))
}
