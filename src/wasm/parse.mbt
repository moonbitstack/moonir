// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn wat_tokenize(src : String) -> Array[String] {
  let out : Array[String] = []
  let mut i = 0
  let n = src.length()
  while i < n {
    let ch = src[i].to_int().unsafe_to_char()
    if ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' {
      i += 1
    } else if ch == '(' {
      out.push("(")
      i += 1
    } else if ch == ')' {
      out.push(")")
      i += 1
    } else if ch == '"' {
      let start = i
      i += 1
      while i < n && src[i].to_int().unsafe_to_char() != '"' {
        i += 1
      }
      if i < n {
        i += 1
      }
      out.push(src.unsafe_substring(start~, end=i))
    } else {
      let start = i
      while i < n {
        let c = src[i].to_int().unsafe_to_char()
        if c == ' ' ||
          c == '\t' ||
          c == '\n' ||
          c == '\r' ||
          c == '(' ||
          c == ')' {
          break
        }
        i += 1
      }
      out.push(src.unsafe_substring(start~, end=i))
    }
  }
  out
}

///|
fn parse_wat_int(s : String) -> Int32 {
  let mut neg = false
  let mut i = 0
  if s.length() > 0 && s[0].to_int().unsafe_to_char() == '-' {
    neg = true
    i = 1
  }
  let mut acc = 0
  while i < s.length() {
    let d = s[i].to_int() - '0'.to_int()
    if d >= 0 && d <= 9 {
      acc = acc * 10 + d
    }
    i += 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn parse_wat_expr(
  toks : Array[String],
  pos : Ref[Int32],
  func : @ir.Function,
) -> @ir.ValueId raise @ir.Refused {
  if pos.val >= toks.length() || toks[pos.val] != "(" {
    raise @ir.Refused::InvalidOperand("expected '(' in wat expression")
  }
  pos.val += 1
  let op = toks[pos.val]
  pos.val += 1
  let vid = match op {
    "local.get" => {
      let idx = parse_wat_int(toks[pos.val])
      pos.val += 1
      func.param(idx)
    }
    "i32.const" => {
      let c = parse_wat_int(toks[pos.val])
      pos.val += 1
      func.emit(0, ConstI32(c))
    }
    "i32.add" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, Add(a, b, I32))
    }
    "i32.sub" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, Sub(a, b, I32))
    }
    "i32.mul" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, Mul(a, b, I32))
    }
    "i32.div_s" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, Div(a, b, I32))
    }
    "i32.and" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, BitAnd(a, b, I32))
    }
    "i32.or" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, BitOr(a, b, I32))
    }
    "i32.xor" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, BitXor(a, b, I32))
    }
    "i32.lt_s" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, CmpLt(a, b, I32))
    }
    "i32.eq" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      func.emit(0, CmpEq(a, b, I32))
    }
    "select" => {
      let a = parse_wat_expr(toks, pos, func)
      let b = parse_wat_expr(toks, pos, func)
      let c = parse_wat_expr(toks, pos, func)
      func.emit(0, Select(c, a, b, I32))
    }
    _ => func.emit(0, ConstI32(0))
  }
  while pos.val < toks.length() && toks[pos.val] != ")" {
    pos.val += 1
  }
  if pos.val < toks.length() {
    pos.val += 1
  }
  vid
}

///|
/// Parse folded WebAssembly text format (`.wat`) into a verified `@ir.Module`.
pub fn parse_wat(src : String) -> @ir.Module raise @ir.Refused {
  let toks = wat_tokenize(src)
  let mod = @ir.Module::new("parsed_wat")
  let pos : Ref[Int32] = { val: 0, }
  if pos.val + 1 >= toks.length() || toks[0] != "(" || toks[1] != "module" {
    raise @ir.Refused::InvalidBlock("wat must start with (module ...)")
  }
  pos.val = 2
  while pos.val < toks.length() && toks[pos.val] == "(" {
    pos.val += 1
    if pos.val < toks.length() && toks[pos.val] == "func" {
      pos.val += 1
      let mut name = "fn_" + mod.functions.length().to_string()
      if pos.val < toks.length() &&
        toks[pos.val].length() > 0 &&
        toks[pos.val][0].to_int().unsafe_to_char() == '$' {
        name = toks[pos.val].unsafe_substring(
          start=1,
          end=toks[pos.val].length(),
        )
        pos.val += 1
      }
      let params : Array[@ir.Type] = []
      let mut ret : @ir.Type = @ir.Type::Void
      while pos.val < toks.length() && toks[pos.val] == "(" {
        if pos.val + 1 < toks.length() && toks[pos.val + 1] == "export" {
          pos.val += 2
          while pos.val < toks.length() && toks[pos.val] != ")" {
            pos.val += 1
          }
          if pos.val < toks.length() {
            pos.val += 1
          }
        } else if pos.val + 1 < toks.length() && toks[pos.val + 1] == "param" {
          pos.val += 2
          while pos.val < toks.length() && toks[pos.val] != ")" {
            params.push(@ir.Type::I32)
            pos.val += 1
          }
          if pos.val < toks.length() {
            pos.val += 1
          }
        } else if pos.val + 1 < toks.length() && toks[pos.val + 1] == "result" {
          pos.val += 2
          ret = @ir.Type::I32
          while pos.val < toks.length() && toks[pos.val] != ")" {
            pos.val += 1
          }
          if pos.val < toks.length() {
            pos.val += 1
          }
        } else {
          break
        }
      }
      let func = @ir.Function::new(name, params, ret)
      if pos.val < toks.length() && toks[pos.val] == "(" {
        let rv = parse_wat_expr(toks, pos, func)
        let _ = func.emit(
          0,
          Ret(if ret == @ir.Type::Void { None } else { Some(rv) }),
        )
      } else {
        let _ = func.emit(0, Ret(None))
      }
      while pos.val < toks.length() && toks[pos.val] != ")" {
        pos.val += 1
      }
      if pos.val < toks.length() {
        pos.val += 1
      }
      @ir.verify_function(func)
      mod.add_function(func)
    } else {
      break
    }
  }
  mod
}
