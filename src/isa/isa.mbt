///|
/// Open ISA code generation backend contract.
pub(open) trait CodegenBackend {
  fn target_name(Self) -> String
  fn emit_assembly(Self, @ir.Function) -> String
}

///|
pub struct RegAlloc {
  assigned : Map[@ir.ValueId, Int32]
  spilled : Array[@ir.ValueId]
}

///|
/// Live-interval linear-scan register allocator (Poletto-Sarkar) over SSA
/// values in `func`. Reuses expired physical registers and spills the active
/// interval ending furthest in the future under register pressure.
pub fn allocate_registers(
  func : @ir.Function,
  num_regs~ : Int32 = 8,
) -> RegAlloc {
  let cap = if num_regs < 0 { 0 } else { num_regs }
  let def_pos : Map[@ir.ValueId, Int32] = Map([])
  let last_use : Map[@ir.ValueId, Int32] = Map([])
  let order : Array[@ir.ValueId] = []
  for pid in func.param_values {
    def_pos[pid] = 0
    last_use[pid] = 0
    order.push(pid)
  }
  let mut pos = 1
  for blk in func.blocks {
    for vid in blk.insts {
      let inst = func.inst_at(vid)
      if inst.result_type() != @ir.Type::Void {
        def_pos[vid] = pos
        last_use[vid] = pos
        order.push(vid)
      }
      for op in inst.operands() {
        last_use[op] = pos
      }
      pos += 1
    }
  }
  let assigned : Map[@ir.ValueId, Int32] = Map([])
  let spilled : Array[@ir.ValueId] = []
  let free_regs : Array[Int32] = []
  for r = cap - 1; r >= 0; r = r - 1 {
    free_regs.push(r)
  }
  // active entries: (vid, end_pos, reg)
  let active : Array[(@ir.ValueId, Int32, Int32)] = []
  for vid in order {
    let start = def_pos.get(vid).unwrap_or(0)
    let end = last_use.get(vid).unwrap_or(start)
    // Expire intervals whose end <= start so registers can be reused
    let mut i = 0
    while i < active.length() {
      let (_, act_end, act_reg) = active[i]
      if act_end <= start {
        free_regs.push(act_reg)
        let _ = active.remove(i)
      } else {
        i += 1
      }
    }
    if !free_regs.is_empty() {
      // Pick the lowest available physical register for deterministic output
      let mut best_i = 0
      for k = 1; k < free_regs.length(); k = k + 1 {
        if free_regs[k] < free_regs[best_i] {
          best_i = k
        }
      }
      let reg = free_regs.remove(best_i)
      assigned[vid] = reg
      active.push((vid, end, reg))
    } else if !active.is_empty() {
      // Spill whichever live interval ends furthest in the future
      let mut far_i = 0
      for k = 1; k < active.length(); k = k + 1 {
        if active[k].1 > active[far_i].1 {
          far_i = k
        }
      }
      let (far_vid, far_end, far_reg) = active[far_i]
      if far_end > end {
        assigned.remove(far_vid)
        spilled.push(far_vid)
        let _ = active.remove(far_i)
        assigned[vid] = far_reg
        active.push((vid, end, far_reg))
      } else {
        spilled.push(vid)
      }
    } else {
      spilled.push(vid)
    }
  }
  { assigned, spilled, }
}

///|
fn reg_name(table : Array[String], ra : RegAlloc, vid : @ir.ValueId) -> String {
  match ra.assigned.get(vid) {
    Some(r) if r >= 0 && r < table.length() => table[r]
    _ => table[0]
  }
}

///|
pub struct X64Backend {}

///|
pub fn X64Backend::new() -> X64Backend {
  X64Backend::{ }
}

///|
pub impl CodegenBackend for X64Backend with fn target_name(_self) {
  "x86_64"
}

///|
pub impl CodegenBackend for X64Backend with fn emit_assembly(_self, func) {
  let regs = ["%eax", "%ecx", "%edx", "%esi", "%edi", "%r8d", "%r9d", "%r10d"]
  let ra = allocate_registers(func, num_regs=regs.length())
  let r = fn(v : @ir.ValueId) -> String { reg_name(regs, ra, v) }
  let sb = StringBuilder()
  sb.write_string(".globl \{func.name}\n\{func.name}:\n")
  for blk in func.blocks {
    sb.write_string(".\{blk.name}:\n")
    for vid in blk.insts {
      let dst = r(vid)
      match func.inst_at(vid) {
        ConstI32(c) => sb.write_string("  movl $\{c}, \{dst}\n")
        ConstI64(c) => sb.write_string("  movl $\{c}, \{dst}\n")
        Add(_, _, V128) => sb.write_string("  paddd %xmm1, %xmm0\n")
        Sub(_, _, V128) => sb.write_string("  psubd %xmm1, %xmm0\n")
        Mul(_, _, V128) => sb.write_string("  pmulld %xmm1, %xmm0\n")
        BitAnd(_, _, V128) => sb.write_string("  pand %xmm1, %xmm0\n")
        BitOr(_, _, V128) => sb.write_string("  por %xmm1, %xmm0\n")
        BitXor(_, _, V128) => sb.write_string("  pxor %xmm1, %xmm0\n")
        VecPack4(_, _, _, _) => sb.write_string("  pinsrd $0, \{dst}, %xmm0\n")
        VecLane(_, lane) =>
          sb.write_string("  pextrd $\{lane}, %xmm0, \{dst}\n")
        Add(a, b, _) =>
          sb.write_string("  movl \{r(a)}, \{dst}\n  addl \{r(b)}, \{dst}\n")
        Sub(a, b, _) =>
          sb.write_string("  movl \{r(a)}, \{dst}\n  subl \{r(b)}, \{dst}\n")
        Mul(a, b, _) =>
          sb.write_string("  movl \{r(a)}, \{dst}\n  imull \{r(b)}, \{dst}\n")
        Div(a, b, _) =>
          sb.write_string("  movl \{r(a)}, %eax\n  cltd\n  idivl \{r(b)}\n")
        BitAnd(a, b, _) =>
          sb.write_string("  movl \{r(a)}, \{dst}\n  andl \{r(b)}, \{dst}\n")
        BitOr(a, b, _) =>
          sb.write_string("  movl \{r(a)}, \{dst}\n  orl \{r(b)}, \{dst}\n")
        BitXor(a, b, _) =>
          sb.write_string("  movl \{r(a)}, \{dst}\n  xorl \{r(b)}, \{dst}\n")
        Shl(a, b, _) =>
          sb.write_string(
            "  movl \{r(a)}, \{dst}\n  movl \{r(b)}, %ecx\n  sall %cl, \{dst}\n",
          )
        Shr(a, b, _) =>
          sb.write_string(
            "  movl \{r(a)}, \{dst}\n  movl \{r(b)}, %ecx\n  sarl %cl, \{dst}\n",
          )
        CmpLt(a, b, _) =>
          sb.write_string(
            "  cmpl \{r(b)}, \{r(a)}\n  setl %al\n  movzbl %al, \{dst}\n",
          )
        CmpEq(a, b, _) =>
          sb.write_string(
            "  cmpl \{r(b)}, \{r(a)}\n  sete %al\n  movzbl %al, \{dst}\n",
          )
        CmpLe(a, b, _) =>
          sb.write_string(
            "  cmpl \{r(b)}, \{r(a)}\n  setle %al\n  movzbl %al, \{dst}\n",
          )
        CmpGt(a, b, _) =>
          sb.write_string(
            "  cmpl \{r(b)}, \{r(a)}\n  setg %al\n  movzbl %al, \{dst}\n",
          )
        CmpNe(a, b, _) =>
          sb.write_string(
            "  cmpl \{r(b)}, \{r(a)}\n  setne %al\n  movzbl %al, \{dst}\n",
          )
        Select(c, a, b, _) =>
          sb.write_string(
            "  testl \{r(c)}, \{r(c)}\n  movl \{r(b)}, \{dst}\n  cmovnel \{r(a)}, \{dst}\n",
          )
        Load(p, _) => sb.write_string("  movl (\{r(p)}), \{dst}\n")
        Store(p, v) => sb.write_string("  movl \{r(v)}, (\{r(p)})\n")
        Call(callee~, ..) => sb.write_string("  call \{callee}\n")
        TailCall(callee~, ..) => sb.write_string("  jmp \{callee}\n")
        Invoke(callee~, normal~, unwind~, ..) =>
          sb.write_string(
            "  call \{callee}\n  jmp .\{func.blocks[normal].name} # unwind: .\{func.blocks[unwind].name}\n",
          )
        LandingPad(..) => sb.write_string("  movl %eax, \{dst} # landingpad\n")
        Br(t) | BrArgs(t, _) =>
          sb.write_string("  jmp .\{func.blocks[t].name}\n")
        CondBr(c, t1, t2) | CondBrArgs(c, t1, _, t2, _) =>
          sb.write_string(
            "  testl \{r(c)}, \{r(c)}\n  jne .\{func.blocks[t1].name}\n  jmp .\{func.blocks[t2].name}\n",
          )
        Ret(Some(v)) => {
          let src = r(v)
          if src != "%eax" {
            sb.write_string("  movl \{src}, %eax\n")
          }
          sb.write_string("  ret\n")
        }
        Ret(None) => sb.write_string("  ret\n")
        _ => ()
      }
    }
  }
  sb.to_string()
}

///|
pub struct AArch64Backend {}

///|
pub fn AArch64Backend::new() -> AArch64Backend {
  AArch64Backend::{ }
}

///|
pub impl CodegenBackend for AArch64Backend with fn target_name(_self) {
  "aarch64"
}

///|
pub impl CodegenBackend for AArch64Backend with fn emit_assembly(_self, func) {
  let regs = ["w0", "w1", "w2", "w3", "w4", "w5", "w6", "w7"]
  let ra = allocate_registers(func, num_regs=regs.length())
  let r = fn(v : @ir.ValueId) -> String { reg_name(regs, ra, v) }
  let sb = StringBuilder()
  sb.write_string(".global \{func.name}\n\{func.name}:\n")
  for blk in func.blocks {
    sb.write_string(".\{blk.name}:\n")
    for vid in blk.insts {
      let dst = r(vid)
      match func.inst_at(vid) {
        ConstI32(c) => sb.write_string("  mov \{dst}, #\{c}\n")
        ConstI64(c) => sb.write_string("  mov \{dst}, #\{c}\n")
        Add(_, _, V128) => sb.write_string("  add v0.4s, v0.4s, v1.4s\n")
        Sub(_, _, V128) => sb.write_string("  sub v0.4s, v0.4s, v1.4s\n")
        Mul(_, _, V128) => sb.write_string("  mul v0.4s, v0.4s, v1.4s\n")
        BitAnd(_, _, V128) => sb.write_string("  and v0.16b, v0.16b, v1.16b\n")
        BitOr(_, _, V128) => sb.write_string("  orr v0.16b, v0.16b, v1.16b\n")
        BitXor(_, _, V128) => sb.write_string("  eor v0.16b, v0.16b, v1.16b\n")
        VecPack4(_, _, _, _) => sb.write_string("  ins v0.s[0], \{dst}\n")
        VecLane(_, lane) => sb.write_string("  umov \{dst}, v0.s[\{lane}]\n")
        Add(a, b, _) => sb.write_string("  add \{dst}, \{r(a)}, \{r(b)}\n")
        Sub(a, b, _) => sb.write_string("  sub \{dst}, \{r(a)}, \{r(b)}\n")
        Mul(a, b, _) => sb.write_string("  mul \{dst}, \{r(a)}, \{r(b)}\n")
        Div(a, b, _) => sb.write_string("  sdiv \{dst}, \{r(a)}, \{r(b)}\n")
        BitAnd(a, b, _) => sb.write_string("  and \{dst}, \{r(a)}, \{r(b)}\n")
        BitOr(a, b, _) => sb.write_string("  orr \{dst}, \{r(a)}, \{r(b)}\n")
        BitXor(a, b, _) => sb.write_string("  eor \{dst}, \{r(a)}, \{r(b)}\n")
        Shl(a, b, _) => sb.write_string("  lsl \{dst}, \{r(a)}, \{r(b)}\n")
        Shr(a, b, _) => sb.write_string("  asr \{dst}, \{r(a)}, \{r(b)}\n")
        CmpLt(a, b, _) =>
          sb.write_string("  cmp \{r(a)}, \{r(b)}\n  cset \{dst}, lt\n")
        CmpEq(a, b, _) =>
          sb.write_string("  cmp \{r(a)}, \{r(b)}\n  cset \{dst}, eq\n")
        CmpLe(a, b, _) =>
          sb.write_string("  cmp \{r(a)}, \{r(b)}\n  cset \{dst}, le\n")
        CmpGt(a, b, _) =>
          sb.write_string("  cmp \{r(a)}, \{r(b)}\n  cset \{dst}, gt\n")
        CmpNe(a, b, _) =>
          sb.write_string("  cmp \{r(a)}, \{r(b)}\n  cset \{dst}, ne\n")
        Select(c, a, b, _) =>
          sb.write_string(
            "  cmp \{r(c)}, #0\n  csel \{dst}, \{r(a)}, \{r(b)}, ne\n",
          )
        Load(p, _) => sb.write_string("  ldr \{dst}, [\{r(p)}]\n")
        Store(p, v) => sb.write_string("  str \{r(v)}, [\{r(p)}]\n")
        Call(callee~, ..) => sb.write_string("  bl \{callee}\n")
        TailCall(callee~, ..) => sb.write_string("  b \{callee}\n")
        Invoke(callee~, normal~, unwind~, ..) =>
          sb.write_string(
            "  bl \{callee}\n  b .\{func.blocks[normal].name} // unwind: .\{func.blocks[unwind].name}\n",
          )
        LandingPad(..) => sb.write_string("  mov \{dst}, w0 // landingpad\n")
        Br(t) | BrArgs(t, _) => sb.write_string("  b .\{func.blocks[t].name}\n")
        CondBr(c, t1, t2) | CondBrArgs(c, t1, _, t2, _) =>
          sb.write_string(
            "  cbnz \{r(c)}, .\{func.blocks[t1].name}\n  b .\{func.blocks[t2].name}\n",
          )
        Ret(Some(v)) => {
          let src = r(v)
          if src != "w0" {
            sb.write_string("  mov w0, \{src}\n")
          }
          sb.write_string("  ret\n")
        }
        Ret(None) => sb.write_string("  ret\n")
        _ => ()
      }
    }
  }
  sb.to_string()
}

///|
pub struct RiscV64Backend {}

///|
pub fn RiscV64Backend::new() -> RiscV64Backend {
  RiscV64Backend::{ }
}

///|
pub impl CodegenBackend for RiscV64Backend with fn target_name(_self) {
  "riscv64"
}

///|
pub impl CodegenBackend for RiscV64Backend with fn emit_assembly(_self, func) {
  let regs = ["a0", "a1", "a2", "a3", "a4", "a5", "a6", "a7"]
  let ra = allocate_registers(func, num_regs=regs.length())
  let r = fn(v : @ir.ValueId) -> String { reg_name(regs, ra, v) }
  let sb = StringBuilder()
  sb.write_string(".globl \{func.name}\n\{func.name}:\n")
  for blk in func.blocks {
    sb.write_string(".\{blk.name}:\n")
    for vid in blk.insts {
      let dst = r(vid)
      match func.inst_at(vid) {
        ConstI32(c) => sb.write_string("  li \{dst}, \{c}\n")
        ConstI64(c) => sb.write_string("  li \{dst}, \{c}\n")
        Add(_, _, V128) => sb.write_string("  vadd.vv v0, v0, v1\n")
        Sub(_, _, V128) => sb.write_string("  vsub.vv v0, v0, v1\n")
        Mul(_, _, V128) => sb.write_string("  vmul.vv v0, v0, v1\n")
        BitAnd(_, _, V128) => sb.write_string("  vand.vv v0, v0, v1\n")
        BitOr(_, _, V128) => sb.write_string("  vor.vv v0, v0, v1\n")
        BitXor(_, _, V128) => sb.write_string("  vxor.vv v0, v0, v1\n")
        VecPack4(_, _, _, _) => sb.write_string("  vmv.v.x v0, \{dst}\n")
        VecLane(_, _) => sb.write_string("  vmv.x.s \{dst}, v0\n")
        Add(a, b, _) => sb.write_string("  addw \{dst}, \{r(a)}, \{r(b)}\n")
        Sub(a, b, _) => sb.write_string("  subw \{dst}, \{r(a)}, \{r(b)}\n")
        Mul(a, b, _) => sb.write_string("  mulw \{dst}, \{r(a)}, \{r(b)}\n")
        Div(a, b, _) => sb.write_string("  divw \{dst}, \{r(a)}, \{r(b)}\n")
        BitAnd(a, b, _) => sb.write_string("  and \{dst}, \{r(a)}, \{r(b)}\n")
        BitOr(a, b, _) => sb.write_string("  or \{dst}, \{r(a)}, \{r(b)}\n")
        BitXor(a, b, _) => sb.write_string("  xor \{dst}, \{r(a)}, \{r(b)}\n")
        Shl(a, b, _) => sb.write_string("  sllw \{dst}, \{r(a)}, \{r(b)}\n")
        Shr(a, b, _) => sb.write_string("  sraw \{dst}, \{r(a)}, \{r(b)}\n")
        CmpLt(a, b, _) => sb.write_string("  slt \{dst}, \{r(a)}, \{r(b)}\n")
        CmpEq(a, b, _) =>
          sb.write_string(
            "  subw \{dst}, \{r(a)}, \{r(b)}\n  seqz \{dst}, \{dst}\n",
          )
        CmpLe(a, b, _) =>
          sb.write_string(
            "  slt \{dst}, \{r(b)}, \{r(a)}\n  xori \{dst}, \{dst}, 1\n",
          )
        CmpGt(a, b, _) => sb.write_string("  slt \{dst}, \{r(b)}, \{r(a)}\n")
        CmpNe(a, b, _) =>
          sb.write_string(
            "  subw \{dst}, \{r(a)}, \{r(b)}\n  snez \{dst}, \{dst}\n",
          )
        Select(c, a, b, _) =>
          sb.write_string(
            "  mv \{dst}, \{r(b)}\n  beqz \{r(c)}, 1f\n  mv \{dst}, \{r(a)}\n1:\n",
          )
        Load(p, _) => sb.write_string("  lw \{dst}, 0(\{r(p)})\n")
        Store(p, v) => sb.write_string("  sw \{r(v)}, 0(\{r(p)})\n")
        Call(callee~, ..) => sb.write_string("  call \{callee}\n")
        TailCall(callee~, ..) => sb.write_string("  tail \{callee}\n")
        Invoke(callee~, normal~, unwind~, ..) =>
          sb.write_string(
            "  call \{callee}\n  j .\{func.blocks[normal].name} # unwind: .\{func.blocks[unwind].name}\n",
          )
        LandingPad(..) => sb.write_string("  mv \{dst}, a0 # landingpad\n")
        Br(t) | BrArgs(t, _) => sb.write_string("  j .\{func.blocks[t].name}\n")
        CondBr(c, t1, t2) | CondBrArgs(c, t1, _, t2, _) =>
          sb.write_string(
            "  bnez \{r(c)}, .\{func.blocks[t1].name}\n  j .\{func.blocks[t2].name}\n",
          )
        Ret(Some(v)) => {
          let src = r(v)
          if src != "a0" {
            sb.write_string("  mv a0, \{src}\n")
          }
          sb.write_string("  ret\n")
        }
        Ret(None) => sb.write_string("  ret\n")
        _ => ()
      }
    }
  }
  sb.to_string()
}
