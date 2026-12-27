// Listing printers for the docs deck. These turn moonir values into readable
// lines and JSON strings for the browser page.

///|
fn json_escape(text : String) -> String {
  let sb = StringBuilder()
  for c in text {
    match c {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ => {
        let code = c.to_int()
        if code < 0x20 {
          sb.write_string("\\u00")
          let hex = "0123456789abcdef".to_array()
          sb.write_char(hex[(code >> 4) & 0xf])
          sb.write_char(hex[code & 0xf])
        } else {
          sb.write_char(c)
        }
      }
    }
  }
  sb.to_string()
}

///|
fn json_str(text : String) -> String {
  "\"" + json_escape(text) + "\""
}

///|
fn json_bool(value : Bool) -> String {
  if value {
    "true"
  } else {
    "false"
  }
}

///|
fn type_label(ty : @moonir.Type) -> String {
  match ty {
    I32 => "i32"
    I64 => "i64"
    F32 => "f32"
    F64 => "f64"
    Ptr => "ptr"
    V128 => "v128"
    Struct(_) => "struct"
    Void => "void"
  }
}

///|
fn value_label(vid : Int32, param_names : Array[String]) -> String {
  if vid >= 0 && vid < param_names.length() {
    "%" + param_names[vid]
  } else {
    "%" + vid.to_string()
  }
}

///|
fn inst_rhs(
  inst : @moonir.Inst,
  _vid : Int32,
  param_names : Array[String],
) -> String {
  let v = fn(x : Int32) { value_label(x, param_names) }
  match inst {
    Param(index~, ty~) => {
      let name = if index >= 0 && index < param_names.length() {
        param_names[index]
      } else {
        "p" + index.to_string()
      }
      "param " + name + " : " + type_label(ty)
    }
    BlockParam(block~, index~, ty~) =>
      "blockparam bb" +
      block.to_string() +
      "#" +
      index.to_string() +
      " : " +
      type_label(ty)
    ConstI32(c) => "const.i32 " + c.to_string()
    ConstI64(c) => "const.i64 " + c.to_string()
    ConstF64(c) => "const.f64 " + c.to_string()
    Add(a, b, ty) => "add " + v(a) + ", " + v(b) + " : " + type_label(ty)
    Sub(a, b, ty) => "sub " + v(a) + ", " + v(b) + " : " + type_label(ty)
    Mul(a, b, ty) => "mul " + v(a) + ", " + v(b) + " : " + type_label(ty)
    Div(a, b, ty) => "div " + v(a) + ", " + v(b) + " : " + type_label(ty)
    BitAnd(a, b, ty) => "and " + v(a) + ", " + v(b) + " : " + type_label(ty)
    BitOr(a, b, ty) => "or " + v(a) + ", " + v(b) + " : " + type_label(ty)
    BitXor(a, b, ty) => "xor " + v(a) + ", " + v(b) + " : " + type_label(ty)
    Shl(a, b, ty) => "shl " + v(a) + ", " + v(b) + " : " + type_label(ty)
    Shr(a, b, ty) => "shr " + v(a) + ", " + v(b) + " : " + type_label(ty)
    CmpLt(a, b, _) => "cmp.lt " + v(a) + ", " + v(b)
    CmpEq(a, b, _) => "cmp.eq " + v(a) + ", " + v(b)
    CmpLe(a, b, _) => "cmp.le " + v(a) + ", " + v(b)
    CmpGt(a, b, _) => "cmp.gt " + v(a) + ", " + v(b)
    CmpNe(a, b, _) => "cmp.ne " + v(a) + ", " + v(b)
    Select(c, a, b, ty) =>
      "select " + v(c) + ", " + v(a) + ", " + v(b) + " : " + type_label(ty)
    Call(callee~, args~, ty~) => {
      let parts : Array[String] = []
      for a in args {
        parts.push(v(a))
      }
      "call @" + callee + "(" + parts.join(", ") + ") : " + type_label(ty)
    }
    TailCall(callee~, args~, ty~) => {
      let parts : Array[String] = []
      for a in args {
        parts.push(v(a))
      }
      "tailcall @" + callee + "(" + parts.join(", ") + ") : " + type_label(ty)
    }
    Invoke(callee~, args~, normal~, unwind~, ty~) => {
      let parts : Array[String] = []
      for a in args {
        parts.push(v(a))
      }
      "invoke @" +
      callee +
      "(" +
      parts.join(", ") +
      ") to bb" +
      normal.to_string() +
      " unwind bb" +
      unwind.to_string() +
      " : " +
      type_label(ty)
    }
    LandingPad(ty~) => "landingpad : " + type_label(ty)
    VecPack4(a, b, c, d) =>
      "vec.pack4 " + v(a) + ", " + v(b) + ", " + v(c) + ", " + v(d)
    VecLane(vec, lane) => "vec.lane " + v(vec) + "[" + lane.to_string() + "]"
    GlobalAddr(name~) => "global.addr @" + name
    Alloca(ty) => "alloca " + type_label(ty)
    Load(ptr, ty) => "load " + v(ptr) + " : " + type_label(ty)
    Store(ptr, val) => "store " + v(ptr) + ", " + v(val)
    Br(target) => "br bb" + target.to_string()
    BrArgs(target, args) => {
      let parts : Array[String] = []
      for a in args {
        parts.push(v(a))
      }
      "br bb" + target.to_string() + "(" + parts.join(", ") + ")"
    }
    CondBr(cond, t, f) =>
      "cbr " + v(cond) + ", bb" + t.to_string() + ", bb" + f.to_string()
    CondBrArgs(cond, t, a1, f, a2) => {
      let p1 : Array[String] = []
      for a in a1 {
        p1.push(v(a))
      }
      let p2 : Array[String] = []
      for a in a2 {
        p2.push(v(a))
      }
      "cbr " +
      v(cond) +
      ", bb" +
      t.to_string() +
      "(" +
      p1.join(", ") +
      "), bb" +
      f.to_string() +
      "(" +
      p2.join(", ") +
      ")"
    }
    Ret(Some(x)) => "ret " + v(x)
    Ret(None) => "ret void"
    ConstF32(c) => "const.f32 " + c.to_string()
    UDiv(a, b, ty) => "udiv." + type_label(ty) + " " + v(a) + ", " + v(b)
    Rem(a, b, ty) => "rem." + type_label(ty) + " " + v(a) + ", " + v(b)
    URem(a, b, ty) => "urem." + type_label(ty) + " " + v(a) + ", " + v(b)
    LShr(a, b, ty) => "lshr." + type_label(ty) + " " + v(a) + ", " + v(b)
    CmpULt(a, b, ty) => "cmp.ult." + type_label(ty) + " " + v(a) + ", " + v(b)
    CmpULe(a, b, ty) => "cmp.ule." + type_label(ty) + " " + v(a) + ", " + v(b)
    Cast(_, x, ty) => "cast." + type_label(ty) + " " + v(x)
    CallIndirect(callee~, ..) => "call_indirect " + v(callee)
    GetElemPtr(base~, index~, elem_ty~) =>
      "gep." + type_label(elem_ty) + " " + v(base) + ", " + v(index)
    AtomicLoad(ptr~, ty~) => "atomic.load." + type_label(ty) + " " + v(ptr)
    AtomicStore(ptr~, val~) => "atomic.store " + v(ptr) + ", " + v(val)
    AtomicRmw(ptr~, val~, ty~, ..) =>
      "atomic.rmw." + type_label(ty) + " " + v(ptr) + ", " + v(val)
    MemDef(token~, prev~, ..) =>
      "mem.def m" +
      token.version.to_string() +
      " <- m" +
      prev.version.to_string()
    MemUse(token~, load~) =>
      "mem.use m" + token.version.to_string() + " " + v(load)
    MemPhi(token~, ..) => "mem.phi m" + token.version.to_string()
    Custom(dialect~, op~, ..) => "custom " + dialect + "." + op
    Switch(val~, default~, ..) =>
      "switch " + v(val) + " default bb" + default.to_string()
  }
}

///|
fn inst_listing(
  inst : @moonir.Inst,
  vid : Int32,
  param_names : Array[String],
) -> String {
  let rhs = inst_rhs(inst, vid, param_names)
  match inst {
    Store(_, _)
    | Br(_)
    | BrArgs(_, _)
    | CondBr(_, _, _)
    | CondBrArgs(_, _, _, _, _)
    | Ret(_) => "      " + rhs
    TailCall(callee~, args~, ty~) => {
      let _ = (callee, args, ty)
      "      " + rhs
    }
    _ => "  %" + vid.to_string() + " = " + rhs
  }
}

///|
fn block_json(
  func : @moonir.Function,
  block_index : Int32,
  idom : Array[Int32],
  param_names : Array[String],
) -> String {
  let sb = StringBuilder()
  let blk = func.blocks[block_index]
  sb.write_string("{\"id\":")
  sb.write_string(block_index.to_string())
  sb.write_string(",\"name\":")
  sb.write_string(json_str(blk.name))
  sb.write_string(",\"idom\":")
  sb.write_string(
    if block_index < idom.length() {
      idom[block_index].to_string()
    } else {
      "-1"
    },
  )
  sb.write_string(",\"lines\":[")
  for i = 0; i < blk.insts.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(",")
    }
    let vid = blk.insts[i]
    sb.write_string(json_str(inst_listing(func.inst_at(vid), vid, param_names)))
  }
  sb.write_string("]}")
  sb.to_string()
}

///|
fn cfg_json(func : @moonir.Function, param_names : Array[String]) -> String {
  let idom = @moonir.compute_dominators(func)
  let sb = StringBuilder()
  sb.write_string("{\"name\":")
  sb.write_string(json_str(func.name))
  sb.write_string(",\"blocks\":[")
  for b = 0; b < func.blocks.length(); b = b + 1 {
    if b > 0 {
      sb.write_string(",")
    }
    sb.write_string(block_json(func, b, idom, param_names))
  }
  sb.write_string("],\"insts\":")
  let mut count = 0
  for blk in func.blocks {
    count += blk.insts.length()
  }
  sb.write_string(count.to_string())
  sb.write_string("}")
  sb.to_string()
}

///|
fn hex_of(bytes : Bytes) -> String {
  let digits = "0123456789abcdef".to_array()
  let sb = StringBuilder()
  for b in bytes {
    let i = b.to_int()
    sb.write_char(digits[(i >> 4) & 0xf])
    sb.write_char(digits[i & 0xf])
  }
  sb.to_string()
}
