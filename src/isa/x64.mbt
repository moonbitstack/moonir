// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
  peephole_optimize(sb.to_string())
}

///|
/// Emit real x86-64 machine code bytes for a single IR instruction.
fn encode_x64_inst(
  buf : @buffer.Buffer,
  relocs : Array[Reloc],
  inst : @ir.Inst,
  vid : @ir.ValueId,
  ra : RegAlloc,
) -> Unit {
  let modrm = fn(reg : Int32, rm : Int32) -> Byte {
    (0xC0 | ((reg & 7) << 3) | (rm & 7)).to_byte()
  }
  let rd = reg_idx(ra, vid, 7)
  match inst {
    ConstI32(c) => {
      buf.write_byte((0xB8 + rd).to_byte()) // mov r32, imm32
      write_u32_le(buf, c.reinterpret_as_uint())
    }
    ConstI64(c) => {
      buf.write_byte((0xB8 + rd).to_byte())
      write_u32_le(buf, (c & 0xFFFFFFFFL).to_int().reinterpret_as_uint())
    }
    Add(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x01')
      buf.write_byte(modrm(reg_idx(ra, b, 7), rd))
    }
    Sub(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x29')
      buf.write_byte(modrm(reg_idx(ra, b, 7), rd))
    }
    Mul(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x0F')
      buf.write_byte(b'\xAF')
      buf.write_byte(modrm(rd, reg_idx(ra, b, 7)))
    }
    Div(a, b, _) | UDiv(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), 0))
      buf.write_byte(b'\x99') // cdq
      buf.write_byte(b'\xF7')
      buf.write_byte((0xF8 | reg_idx(ra, b, 7)).to_byte())
    }
    BitAnd(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x21')
      buf.write_byte(modrm(reg_idx(ra, b, 7), rd))
    }
    BitOr(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x09')
      buf.write_byte(modrm(reg_idx(ra, b, 7), rd))
    }
    BitXor(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x31')
      buf.write_byte(modrm(reg_idx(ra, b, 7), rd))
    }
    Shl(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, b, 7), 1))
      buf.write_byte(b'\xD3')
      buf.write_byte((0xE0 | rd).to_byte())
    }
    Shr(a, b, _) => {
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, a, 7), rd))
      buf.write_byte(b'\x89')
      buf.write_byte(modrm(reg_idx(ra, b, 7), 1))
      buf.write_byte(b'\xD3')
      buf.write_byte((0xF8 | rd).to_byte())
    }
    CmpLt(a, b, _)
    | CmpEq(a, b, _)
    | CmpLe(a, b, _)
    | CmpGt(a, b, _)
    | CmpNe(a, b, _) => {
      buf.write_byte(b'\x39')
      buf.write_byte(modrm(reg_idx(ra, b, 7), reg_idx(ra, a, 7)))
      let cc = match inst {
        CmpEq(_, _, _) => b'\x94'
        CmpNe(_, _, _) => b'\x95'
        CmpLt(_, _, _) => b'\x9C'
        CmpLe(_, _, _) => b'\x9E'
        _ => b'\x9F'
      }
      buf.write_byte(b'\x0F')
      buf.write_byte(cc)
      buf.write_byte(b'\xC0')
      buf.write_byte(b'\x0F')
      buf.write_byte(b'\xB6')
      buf.write_byte(modrm(rd, 0))
    }
    Load(p, _) | AtomicLoad(ptr=p, ..) => {
      buf.write_byte(b'\x8B') // mov r32, [r64]
      buf.write_byte(((rd << 3) | reg_idx(ra, p, 7)).to_byte())
    }
    Store(p, v) | AtomicStore(ptr=p, val=v) => {
      buf.write_byte(b'\x89') // mov [r64], r32
      buf.write_byte(((reg_idx(ra, v, 7) << 3) | reg_idx(ra, p, 7)).to_byte())
    }
    Call(callee~, ..) | Invoke(callee~, ..) => {
      let off = buf.length()
      buf.write_byte(b'\xE8')
      write_u32_le(buf, 0U)
      relocs.push({ offset: off + 1, symbol: callee, kind: "PC32", })
    }
    TailCall(callee~, ..) => {
      let off = buf.length()
      buf.write_byte(b'\xE9')
      write_u32_le(buf, 0U)
      relocs.push({ offset: off + 1, symbol: callee, kind: "PC32", })
    }
    Br(_) | BrArgs(_, _) => {
      buf.write_byte(b'\xEB')
      buf.write_byte(b'\x00')
    }
    CondBr(c, _, _) | CondBrArgs(c, _, _, _, _) => {
      let rc = reg_idx(ra, c, 7)
      buf.write_byte(b'\x85')
      buf.write_byte(modrm(rc, rc))
      buf.write_byte(b'\x75')
      buf.write_byte(b'\x00')
    }
    Ret(Some(v)) => {
      let rv = reg_idx(ra, v, 7)
      if rv != 0 {
        buf.write_byte(b'\x89')
        buf.write_byte(modrm(rv, 0))
      }
      buf.write_byte(b'\xC3')
    }
    Ret(None) => buf.write_byte(b'\xC3')
    _ =>
      // Emit mov eax, eax only when required? No: emit zero-cost 2-byte xor eax,eax for void/param skip.
      ()
  }
}
