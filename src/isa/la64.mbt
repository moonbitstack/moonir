// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub struct LoongArch64Backend {
  dummy : Unit
}

///|
pub fn LoongArch64Backend::new() -> LoongArch64Backend {
  { dummy: (), }
}

///|
pub impl CodegenBackend for LoongArch64Backend with fn target_name(_self) {
  "loongarch64"
}

///|
pub impl CodegenBackend for LoongArch64Backend with fn emit_assembly(
  _self,
  func,
) {
  let regs = ["$a0", "$a1", "$a2", "$a3", "$a4", "$a5", "$a6", "$a7"]
  let ra = allocate_registers(func, num_regs=regs.length())
  let r = fn(v : @ir.ValueId) -> String { reg_name(regs, ra, v) }
  let sb = StringBuilder()
  sb.write_string(".globl \{func.name}\n\{func.name}:\n")
  for blk in func.blocks {
    sb.write_string(".\{blk.name}:\n")
    for vid in blk.insts {
      let dst = r(vid)
      match func.inst_at(vid) {
        ConstI32(c) => sb.write_string("  li.w \{dst}, \{c}\n")
        ConstI64(c) => sb.write_string("  li.w \{dst}, \{c}\n")
        Add(_, _, V128) => sb.write_string("  vadd.w $vr0, $vr0, $vr1\n")
        Sub(_, _, V128) => sb.write_string("  vsub.w $vr0, $vr0, $vr1\n")
        Mul(_, _, V128) => sb.write_string("  vmul.w $vr0, $vr0, $vr1\n")
        BitAnd(_, _, V128) => sb.write_string("  vand.v $vr0, $vr0, $vr1\n")
        BitOr(_, _, V128) => sb.write_string("  vor.v $vr0, $vr0, $vr1\n")
        BitXor(_, _, V128) => sb.write_string("  vxor.v $vr0, $vr0, $vr1\n")
        VecPack4(_, _, _, _) =>
          sb.write_string("  vinsgr2vr.w $vr0, \{dst}, 0\n")
        VecLane(_, lane) =>
          sb.write_string("  vpickve2gr.w \{dst}, $vr0, \{lane}\n")
        Add(a, b, _) => sb.write_string("  add.w \{dst}, \{r(a)}, \{r(b)}\n")
        Sub(a, b, _) => sb.write_string("  sub.w \{dst}, \{r(a)}, \{r(b)}\n")
        Mul(a, b, _) => sb.write_string("  mul.w \{dst}, \{r(a)}, \{r(b)}\n")
        Div(a, b, _) => sb.write_string("  div.w \{dst}, \{r(a)}, \{r(b)}\n")
        BitAnd(a, b, _) => sb.write_string("  and \{dst}, \{r(a)}, \{r(b)}\n")
        BitOr(a, b, _) => sb.write_string("  or \{dst}, \{r(a)}, \{r(b)}\n")
        BitXor(a, b, _) => sb.write_string("  xor \{dst}, \{r(a)}, \{r(b)}\n")
        Shl(a, b, _) => sb.write_string("  sll.w \{dst}, \{r(a)}, \{r(b)}\n")
        Shr(a, b, _) => sb.write_string("  sra.w \{dst}, \{r(a)}, \{r(b)}\n")
        CmpLt(a, b, _) => sb.write_string("  slt \{dst}, \{r(a)}, \{r(b)}\n")
        CmpEq(a, b, _) =>
          sb.write_string(
            "  xor \{dst}, \{r(a)}, \{r(b)}\n  sltui \{dst}, \{dst}, 1\n",
          )
        CmpLe(a, b, _) =>
          sb.write_string(
            "  slt \{dst}, \{r(b)}, \{r(a)}\n  xori \{dst}, \{dst}, 1\n",
          )
        CmpGt(a, b, _) => sb.write_string("  slt \{dst}, \{r(b)}, \{r(a)}\n")
        CmpNe(a, b, _) =>
          sb.write_string(
            "  xor \{dst}, \{r(a)}, \{r(b)}\n  sltu \{dst}, $zero, \{dst}\n",
          )
        Select(c, a, b, _) =>
          sb.write_string(
            "  maskeqz $t0, \{r(a)}, \{r(c)}\n  masknez $t1, \{r(b)}, \{r(c)}\n  or \{dst}, $t0, $t1\n",
          )
        Load(p, _) => sb.write_string("  ld.w \{dst}, \{r(p)}, 0\n")
        Store(p, v) => sb.write_string("  st.w \{r(v)}, \{r(p)}, 0\n")
        Call(callee~, ..) => sb.write_string("  bl \{callee}\n")
        TailCall(callee~, ..) => sb.write_string("  b \{callee}\n")
        Invoke(callee~, normal~, unwind~, ..) =>
          sb.write_string(
            "  bl \{callee}\n  b .\{func.blocks[normal].name} # unwind: .\{func.blocks[unwind].name}\n",
          )
        LandingPad(..) => sb.write_string("  move \{dst}, $a0 # landingpad\n")
        Br(t) | BrArgs(t, _) => sb.write_string("  b .\{func.blocks[t].name}\n")
        CondBr(c, t1, t2) | CondBrArgs(c, t1, _, t2, _) =>
          sb.write_string(
            "  bnez \{r(c)}, .\{func.blocks[t1].name}\n  b .\{func.blocks[t2].name}\n",
          )
        Ret(Some(v)) => {
          let src = r(v)
          if src != "$a0" {
            sb.write_string("  move $a0, \{src}\n")
          }
          sb.write_string("  jr $ra\n")
        }
        Ret(None) => sb.write_string("  jr $ra\n")
        _ => ()
      }
    }
  }
  peephole_optimize(sb.to_string())
}

///|
/// Emit real LoongArch64 32-bit machine code encoding for a single IR instruction.
fn encode_la64_inst(
  buf : @buffer.Buffer,
  relocs : Array[Reloc],
  inst : @ir.Inst,
  vid : @ir.ValueId,
  ra : RegAlloc,
) -> Unit {
  let rd = (4 + reg_idx(ra, vid, 7)).reinterpret_as_uint() // $a0..$a7
  let r = fn(v : @ir.ValueId) -> UInt32 {
    (4 + reg_idx(ra, v, 7)).reinterpret_as_uint()
  }
  let r3 = fn(op : UInt32, rk : UInt32, rj : UInt32) {
    (op << 15) | (rk << 10) | (rj << 5) | rd
  }
  match inst {
    ConstI32(c) => {
      let si12 = (c & 0xFFF).reinterpret_as_uint()
      write_u32_le(buf, 0x02800000U | (si12 << 10) | rd) // addi.w rd, $zero, si12
    }
    Add(a, b, _) => write_u32_le(buf, r3(0x20U, r(b), r(a))) // add.w
    Sub(a, b, _) => write_u32_le(buf, r3(0x22U, r(b), r(a))) // sub.w
    Mul(a, b, _) => write_u32_le(buf, r3(0x38U, r(b), r(a))) // mul.w
    Div(a, b, _) => write_u32_le(buf, r3(0x40U, r(b), r(a))) // div.w
    UDiv(a, b, _) => write_u32_le(buf, r3(0x42U, r(b), r(a))) // div.wu
    BitAnd(a, b, _) => write_u32_le(buf, r3(0x29U, r(b), r(a))) // and
    BitOr(a, b, _) => write_u32_le(buf, r3(0x2AU, r(b), r(a))) // or
    BitXor(a, b, _) => write_u32_le(buf, r3(0x2BU, r(b), r(a))) // xor
    Shl(a, b, _) => write_u32_le(buf, r3(0x2EU, r(b), r(a))) // sll.w
    Shr(a, b, _) => write_u32_le(buf, r3(0x30U, r(b), r(a))) // sra.w
    CmpLt(a, b, _) => write_u32_le(buf, r3(0x24U, r(b), r(a))) // slt
    CmpGt(a, b, _) => write_u32_le(buf, r3(0x24U, r(a), r(b))) // slt b, a
    CmpEq(a, b, _) => {
      write_u32_le(buf, r3(0x2BU, r(b), r(a))) // xor rd, a, b
      write_u32_le(buf, 0x02400400U | (rd << 5) | rd) // sltui rd, rd, 1
    }
    CmpLe(a, b, _) => {
      write_u32_le(buf, r3(0x24U, r(a), r(b)))
      write_u32_le(buf, 0x03C00400U | (rd << 5) | rd) // xori rd, rd, 1
    }
    CmpNe(a, b, _) => {
      write_u32_le(buf, r3(0x2BU, r(b), r(a)))
      write_u32_le(buf, r3(0x25U, rd, 0U)) // sltu rd, $zero, rd
    }
    Load(p, _) | AtomicLoad(ptr=p, ..) =>
      write_u32_le(buf, 0x28800000U | (r(p) << 5) | rd) // ld.w
    Store(p, v) | AtomicStore(ptr=p, val=v) =>
      write_u32_le(buf, 0x29800000U | (r(p) << 5) | r(v)) // st.w
    Call(callee~, ..) | Invoke(callee~, ..) => {
      let off = buf.length()
      write_u32_le(buf, 0x54000000U) // bl 0
      relocs.push({ offset: off, symbol: callee, kind: "CALL26", })
    }
    TailCall(callee~, ..) => {
      let off = buf.length()
      write_u32_le(buf, 0x50000000U) // b 0
      relocs.push({ offset: off, symbol: callee, kind: "JUMP26", })
    }
    Br(_) | BrArgs(_, _) => write_u32_le(buf, 0x50000000U)
    CondBr(c, _, _) | CondBrArgs(c, _, _, _, _) =>
      write_u32_le(buf, 0x44000000U | (r(c) << 5)) // bnez rj, 0
    Ret(Some(v)) => {
      if r(v) != 4U {
        write_u32_le(buf, 0x00150000U | (r(v) << 5) | 4U) // move $a0, v
      }
      write_u32_le(buf, 0x4C000020U) // jirl $zero, $ra, 0
    }
    Ret(None) => write_u32_le(buf, 0x4C000020U)
    _ => ()
  }
}
