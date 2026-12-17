// Parser for the tiny SSA deck language used by the interactive listing.
// This is demo input plumbing only: it builds `Function`s through the public
// `moonir` API and never decides optimisations or encodings itself.

///|
priv suberror DeckError {
  DeckError(String)
}

///|
fn is_blank(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn chars_between(chars : Array[Char], from : Int32, to : Int32) -> String {
  let sb = StringBuilder()
  for i = from; i < to; i = i + 1 {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

///|
fn trim_chars(chars : Array[Char], from : Int32, to : Int32) -> String {
  let mut a = from
  let mut b = to
  while a < b && is_blank(chars[a]) {
    a += 1
  }
  while b > a && is_blank(chars[b - 1]) {
    b -= 1
  }
  chars_between(chars, a, b)
}

///|
fn find_ch(chars : Array[Char], target : Char, from : Int32) -> Int32 {
  for i = from; i < chars.length(); i = i + 1 {
    if chars[i] == target {
      return i
    }
  }
  -1
}

///|
fn trim_string(text : String) -> String {
  let chars = text.to_array()
  trim_chars(chars, 0, chars.length())
}

///|
fn strip_percent(text : String) -> String {
  let chars = text.to_array()
  let trimmed = trim_chars(chars, 0, chars.length())
  let tc = trimmed.to_array()
  if tc.length() > 0 && tc[0] == '%' {
    chars_between(tc, 1, tc.length())
  } else {
    trimmed
  }
}

///|
fn split_char(text : String, sep : Char) -> Array[String] {
  let chars = text.to_array()
  let out : Array[String] = []
  let mut start = 0
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == sep {
      out.push(trim_chars(chars, start, i))
      start = i + 1
    }
  }
  out.push(trim_chars(chars, start, chars.length()))
  out
}

///|
fn first_token(text : String) -> (String, String) {
  let chars = text.to_array()
  let mut i = 0
  while i < chars.length() && !is_blank(chars[i]) {
    i += 1
  }
  (chars_between(chars, 0, i), trim_chars(chars, i, chars.length()))
}

///|
fn parse_type_name(text : String) -> @moonir.Type raise DeckError {
  match trim_string(text) {
    "i32" => I32
    "i64" => I64
    "f32" => F32
    "f64" => F64
    "ptr" => Ptr
    "v128" => V128
    "void" => Void
    other => raise DeckError("unknown type '" + other + "'")
  }
}

///|
fn parse_i32_text(text : String) -> Int32 raise DeckError {
  let chars = trim_string(text).to_array()
  if chars.length() == 0 {
    raise DeckError("empty integer literal")
  }
  let mut i = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= chars.length() {
    raise DeckError("bad integer literal")
  }
  let mut value : Int32 = 0
  while i < chars.length() {
    let c = chars[i]
    if c < '0' || c > '9' {
      raise DeckError("bad integer literal '" + trim_string(text) + "'")
    }
    value = value * 10 + (c.to_int() - '0'.to_int())
    i += 1
  }
  if neg {
    -value
  } else {
    value
  }
}

///|
fn parse_operand(
  text : String,
  env : Map[String, Int32],
) -> Int32 raise DeckError {
  let name = strip_percent(text)
  match env.get(name) {
    Some(v) => v
    None => raise DeckError("undefined value %" + name)
  }
}

///|
fn two_operands(
  text : String,
  env : Map[String, Int32],
) -> (Int32, Int32) raise DeckError {
  let parts = split_char(text, ',')
  if parts.length() != 2 {
    raise DeckError("expected two operands, got '" + text + "'")
  }
  let a = parse_operand(parts[0], env)
  let b = parse_operand(parts[1], env)
  (a, b)
}

///|
fn three_operands(
  text : String,
  env : Map[String, Int32],
) -> (Int32, Int32, Int32) raise DeckError {
  let parts = split_char(text, ',')
  if parts.length() != 3 {
    raise DeckError("expected three operands, got '" + text + "'")
  }
  let a = parse_operand(parts[0], env)
  let b = parse_operand(parts[1], env)
  let c = parse_operand(parts[2], env)
  (a, b, c)
}

///|
fn label_params(text : String) -> Array[(String, @moonir.Type)] raise DeckError {
  let out : Array[(String, @moonir.Type)] = []
  if trim_string(text) == "" {
    return out
  }
  for part in split_char(text, ',') {
    let halves = split_char(part, ':')
    if halves.length() != 2 {
      raise DeckError("block parameter needs 'name: type', got '" + part + "'")
    }
    let name = strip_percent(halves[0])
    let ty = parse_type_name(halves[1])
    out.push((name, ty))
  }
  out
}

///|
fn label_head(line : String) -> (String, String) raise DeckError {
  let chars = line.to_array()
  if chars.length() == 0 || chars[chars.length() - 1] != ':' {
    raise DeckError("not a label: " + line)
  }
  let body = chars_between(chars, 0, chars.length() - 1)
  let bc = body.to_array()
  let lp = find_ch(bc, '(', 0)
  if lp < 0 {
    return (trim_string(body), "")
  }
  let rp = find_ch(bc, ')', lp + 1)
  if rp < 0 {
    raise DeckError("unclosed label parameters: " + body)
  }
  (trim_chars(bc, 0, lp), trim_chars(bc, lp + 1, rp))
}

///|
fn is_label_line(line : String) -> Bool {
  let t = line.trim()
  t.has_suffix(":") && !t.has_prefix("%") && !t.contains("=")
}

///|
fn parse_branch_ref(
  text : String,
  labels : Map[String, Int32],
  env : Map[String, Int32],
) -> (Int32, Array[Int32]) raise DeckError {
  let chars = text.to_array()
  let lp = find_ch(chars, '(', 0)
  if lp < 0 {
    let target = trim_string(text)
    match labels.get(target) {
      Some(id) => (id, [])
      None => raise DeckError("unknown block '" + target + "'")
    }
  } else {
    let rp = find_ch(chars, ')', lp + 1)
    if rp < 0 {
      raise DeckError("unclosed branch arguments: " + text)
    }
    let target = trim_chars(chars, 0, lp)
    let args_text = trim_chars(chars, lp + 1, rp)
    let args : Array[Int32] = []
    if args_text != "" {
      for piece in split_char(args_text, ',') {
        args.push(parse_operand(piece, env))
      }
    }
    match labels.get(target) {
      Some(id) => (id, args)
      None => raise DeckError("unknown block '" + target + "'")
    }
  }
}

///|
fn rest_after(n : Int32, text : String) -> String {
  let chars = text.to_array()
  let mut i = 0
  while i < chars.length() && i < n {
    i += 1
  }
  chars_between(chars, i, chars.length())
}

///|
fn emit_line(
  func : @moonir.Function,
  block : Int32,
  line : String,
  labels : Map[String, Int32],
  env : Map[String, Int32],
) -> Unit raise DeckError {
  let chars = line.to_array()
  let eq = find_ch(chars, '=', 0)
  if eq >= 0 {
    let dst = strip_percent(trim_chars(chars, 0, eq))
    if dst == "" || (eq > 0 && chars[0] == '=') {
      raise DeckError("missing destination name in '" + line + "'")
    }
    if env.contains(dst) {
      raise DeckError("value %" + dst + " is defined twice")
    }
    let rhs = trim_chars(chars, eq + 1, chars.length())
    let (op, rest) = first_token(rhs)
    let inst : @moonir.Inst = match op {
      "const.i32" => ConstI32(parse_i32_text(rest))
      "add" => {
        let (a, b) = two_operands(rest, env)
        Add(a, b, I32)
      }
      "sub" => {
        let (a, b) = two_operands(rest, env)
        Sub(a, b, I32)
      }
      "mul" => {
        let (a, b) = two_operands(rest, env)
        Mul(a, b, I32)
      }
      "div" => {
        let (a, b) = two_operands(rest, env)
        Div(a, b, I32)
      }
      "and" => {
        let (a, b) = two_operands(rest, env)
        BitAnd(a, b, I32)
      }
      "or" => {
        let (a, b) = two_operands(rest, env)
        BitOr(a, b, I32)
      }
      "xor" => {
        let (a, b) = two_operands(rest, env)
        BitXor(a, b, I32)
      }
      "shl" => {
        let (a, b) = two_operands(rest, env)
        Shl(a, b, I32)
      }
      "shr" => {
        let (a, b) = two_operands(rest, env)
        Shr(a, b, I32)
      }
      "cmp.lt" | "cmplt" => {
        let (a, b) = two_operands(rest, env)
        CmpLt(a, b, I32)
      }
      "cmp.eq" | "cmpeq" => {
        let (a, b) = two_operands(rest, env)
        CmpEq(a, b, I32)
      }
      "cmp.le" | "cmple" => {
        let (a, b) = two_operands(rest, env)
        CmpLe(a, b, I32)
      }
      "cmp.gt" | "cmpgt" => {
        let (a, b) = two_operands(rest, env)
        CmpGt(a, b, I32)
      }
      "cmp.ne" | "cmpne" => {
        let (a, b) = two_operands(rest, env)
        CmpNe(a, b, I32)
      }
      "select" => {
        let (c, a, b) = three_operands(rest, env)
        Select(c, a, b, I32)
      }
      "alloca" => Alloca(parse_type_name(rest))
      "load" => {
        let ptr = parse_operand(rest, env)
        Load(ptr, I32)
      }
      "call" => {
        let rc = rest.to_array()
        let lp = find_ch(rc, '(', 0)
        let rp = if lp >= 0 { find_ch(rc, ')', lp + 1) } else { -1 }
        if lp < 0 || rp < 0 {
          raise DeckError("call needs 'callee(args)': " + rest)
        }
        let callee = trim_chars(rc, 0, lp)
        let inside = trim_chars(rc, lp + 1, rp)
        let args : Array[Int32] = []
        if inside != "" {
          for piece in split_char(inside, ',') {
            args.push(parse_operand(piece, env))
          }
        }
        Call(callee~, args~, ty=I32)
      }
      other => raise DeckError("unknown instruction '" + other + "'")
    }
    let vid = func.emit(block, inst)
    env[dst] = vid
    return
  }
  let (op, rest) = first_token(line)
  match op {
    "store" => {
      let (ptr, value) = two_operands(rest, env)
      let _ = func.emit(block, Store(ptr, value))
    }
    "ret" =>
      if rest == "" {
        let _ = func.emit(block, Ret(None))
      } else {
        let v = parse_operand(rest, env)
        let _ = func.emit(block, Ret(Some(v)))
      }
    "br" => {
      let (target, args) = parse_branch_ref(rest, labels, env)
      if args.length() == 0 {
        let _ = func.emit(block, Br(target))
      } else {
        let _ = func.emit(block, BrArgs(target, args))
      }
    }
    "cbr" => {
      let parts = split_char(rest, ',')
      if parts.length() != 3 {
        raise DeckError("cbr needs 'cond, then_block, else_block'")
      }
      let cond = parse_operand(parts[0], env)
      let tname = trim_string(parts[1])
      let fname = trim_string(parts[2])
      let tid = match labels.get(tname) {
        Some(id) => id
        None => raise DeckError("unknown block '" + tname + "'")
      }
      let fid = match labels.get(fname) {
        Some(id) => id
        None => raise DeckError("unknown block '" + fname + "'")
      }
      let _ = func.emit(block, CondBr(cond, tid, fid))
    }
    "nop" => ()
    other => raise DeckError("unknown statement '" + other + "'")
  }
}

///|
fn parse_deck(
  source : String,
) -> (@moonir.Function, Array[String]) raise DeckError {
  let lines : Array[String] = []
  for raw in source.split("\n") {
    let t = raw.trim()
    if t.length() == 0 || t.has_prefix("#") {
      continue
    }
    let arr = t.to_array()
    let cut = find_ch(arr, '#', 0)
    let piece = if cut >= 0 { trim_chars(arr, 0, cut) } else { t.to_owned() }
    if piece.length() > 0 {
      lines.push(piece)
    }
  }
  if lines.length() == 0 {
    raise DeckError("the deck is empty")
  }
  let header = lines[0]
  let hchars = header.to_array()
  let head_prefix = if header.trim().has_prefix("func ") {
    5
  } else if header.trim().has_prefix("fn ") {
    3
  } else {
    raise DeckError("expected 'func name(...) -> type {' on the first line")
  }
  let lp = find_ch(hchars, '(', 0)
  let rp = if lp >= 0 { find_ch(hchars, ')', lp + 1) } else { -1 }
  let brace = find_ch(hchars, '{', if rp >= 0 { rp + 1 } else { 0 })
  if lp < 0 || rp < 0 || brace < 0 {
    raise DeckError("malformed func header: " + header)
  }
  let fn_name = trim_chars(hchars, head_prefix, lp)
  if fn_name == "" {
    raise DeckError("the function needs a name")
  }
  let params_text = trim_chars(hchars, lp + 1, rp)
  let param_names : Array[String] = []
  let param_types : Array[@moonir.Type] = []
  if params_text != "" {
    for part in split_char(params_text, ',') {
      let halves = split_char(part, ':')
      if halves.length() != 2 {
        raise DeckError("parameter needs 'name: type', got '" + part + "'")
      }
      let pname = strip_percent(halves[0])
      if pname == "" {
        raise DeckError("empty parameter name")
      }
      param_names.push(pname)
      param_types.push(parse_type_name(halves[1]))
    }
  }
  let ret_part = trim_chars(hchars, rp + 1, brace)
  if !ret_part.has_prefix("->") {
    raise DeckError("expected '-> return_type' before '{'")
  }
  let ret_type = parse_type_name(rest_after(2, ret_part))
  let mut last = lines.length() - 1
  if lines[last].trim() == "}" {
    last = last - 1
  } else if lines[last].trim().has_suffix("}") {
    raise DeckError("place the closing '}' on its own line")
  }
  let func = @moonir.Function::new(fn_name, param_types, ret_type)
  let labels : Map[String, Int32] = Map([])
  labels["entry"] = 0
  let mut first_label = true
  for idx = 1; idx <= last; idx = idx + 1 {
    let line = lines[idx]
    if is_label_line(line) {
      let (lname, ptext) = label_head(line)
      let _ = label_params(ptext)
      if lname == "entry" {
        if !first_label {
          raise DeckError("'entry' must be the first block")
        }
      } else {
        if labels.contains(lname) {
          raise DeckError("duplicate block '" + lname + "'")
        }
        let id = func.add_block(lname)
        labels[lname] = id
      }
      first_label = false
    }
  }
  let env : Map[String, Int32] = Map([])
  for i = 0; i < param_names.length(); i = i + 1 {
    env[param_names[i]] = func.param(i)
  }
  let mut cur : Int32 = 0
  let mut any_inst = false
  for idx = 1; idx <= last; idx = idx + 1 {
    let line = lines[idx]
    if is_label_line(line) {
      let (lname, ptext) = label_head(line)
      let bparams = label_params(ptext)
      cur = if lname == "entry" { 0 } else { labels.get(lname).unwrap_or(0) }
      for j = 0; j < bparams.length(); j = j + 1 {
        let (pname, pty) = bparams[j]
        let vid = func.emit(cur, BlockParam(block=cur, index=j, ty=pty))
        env[pname] = vid
      }
      continue
    }
    any_inst = true
    emit_line(func, cur, line, labels, env)
  }
  if !any_inst {
    raise DeckError("the function body has no instructions")
  }
  (func, param_names)
}
