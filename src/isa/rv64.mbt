// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
  peephole_optimize(sb.to_string())
}

///|
/// Emit real RISC-V 64IM 32-bit machine code encoding for a single IR instruction.
fn encode_rv64_inst(
  buf : @buffer.Buffer,
  relocs : Array[Reloc],
  inst : @ir.Inst,
  vid : @ir.ValueId,
  ra : RegAlloc,
) -> Unit {
  let rd = (10 + reg_idx(ra, vid, 7)).reinterpret_as_uint() // a0..a7
  let r = fn(v : @ir.ValueId) -> UInt32 {
    (10 + reg_idx(ra, v, 7)).reinterpret_as_uint()
  }
  let rtype = fn(
    f7 : UInt32,
    rs2 : UInt32,
    rs1 : UInt32,
    f3 : UInt32,
    op : UInt32,
  ) {
    (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op
  }
  match inst {
    ConstI32(c) => {
      let imm12 = (c & 0xFFF).reinterpret_as_uint()
      write_u32_le(buf, (imm12 << 20) | (rd << 7) | 0x13U) // addi rd, x0, imm12
    }
    Add(a, b, _) => write_u32_le(buf, rtype(0x00U, r(b), r(a), 0U, 0x3BU)) // addw
    Sub(a, b, _) => write_u32_le(buf, rtype(0x20U, r(b), r(a), 0U, 0x3BU)) // subw
    Mul(a, b, _) => write_u32_le(buf, rtype(0x01U, r(b), r(a), 0U, 0x3BU)) // mulw
    Div(a, b, _) => write_u32_le(buf, rtype(0x01U, r(b), r(a), 4U, 0x3BU)) // divw
    UDiv(a, b, _) => write_u32_le(buf, rtype(0x01U, r(b), r(a), 5U, 0x3BU)) // divuw
    BitAnd(a, b, _) => write_u32_le(buf, rtype(0x00U, r(b), r(a), 7U, 0x33U)) // and
    BitOr(a, b, _) => write_u32_le(buf, rtype(0x00U, r(b), r(a), 6U, 0x33U)) // or
    BitXor(a, b, _) => write_u32_le(buf, rtype(0x00U, r(b), r(a), 4U, 0x33U)) // xor
    Shl(a, b, _) => write_u32_le(buf, rtype(0x00U, r(b), r(a), 1U, 0x3BU)) // sllw
    Shr(a, b, _) => write_u32_le(buf, rtype(0x20U, r(b), r(a), 5U, 0x3BU)) // sraw
    CmpLt(a, b, _) => write_u32_le(buf, rtype(0x00U, r(b), r(a), 2U, 0x33U)) // slt
    CmpGt(a, b, _) => write_u32_le(buf, rtype(0x00U, r(a), r(b), 2U, 0x33U)) // slt b, a
    CmpEq(a, b, _) => {
      write_u32_le(buf, rtype(0x20U, r(b), r(a), 0U, 0x3BU)) // subw rd, a, b
      write_u32_le(
        buf,
        (1U << 20) | (rd << 15) | (3U << 12) | (rd << 7) | 0x13U,
      ) // sltiu rd, rd, 1
    }
    CmpLe(a, b, _) => {
      write_u32_le(buf, rtype(0x00U, r(a), r(b), 2U, 0x33U)) // slt rd, b, a
      write_u32_le(
        buf,
        (1U << 20) | (rd << 15) | (4U << 12) | (rd << 7) | 0x13U,
      ) // xori rd, rd, 1
    }
    CmpNe(a, b, _) => {
      write_u32_le(buf, rtype(0x20U, r(b), r(a), 0U, 0x3BU))
      write_u32_le(buf, (rd << 20) | (3U << 12) | (rd << 7) | 0x33U) // sltu rd, x0, rd
    }
    Load(p, _) | AtomicLoad(ptr=p, ..) =>
      write_u32_le(buf, (r(p) << 15) | (2U << 12) | (rd << 7) | 0x03U) // lw
    Store(p, v) | AtomicStore(ptr=p, val=v) =>
      write_u32_le(buf, (r(v) << 20) | (r(p) << 15) | (2U << 12) | 0x23U) // sw
    Call(callee~, ..) | Invoke(callee~, ..) => {
      let off = buf.length()
      write_u32_le(buf, 0x000000EFU) // jal ra, 0
      relocs.push({ offset: off, symbol: callee, kind: "CALL26", })
    }
    TailCall(callee~, ..) => {
      let off = buf.length()
      write_u32_le(buf, 0x0000006FU) // jal x0, 0
      relocs.push({ offset: off, symbol: callee, kind: "JUMP26", })
    }
    Br(_) | BrArgs(_, _) => write_u32_le(buf, 0x0000006FU)
    CondBr(c, _, _) | CondBrArgs(c, _, _, _, _) =>
      write_u32_le(buf, (r(c) << 15) | (1U << 12) | 0x63U) // bne rs1, x0, 0
    Ret(Some(v)) => {
      if r(v) != 10U {
        write_u32_le(buf, (r(v) << 15) | (10U << 7) | 0x13U) // mv a0, v
      }
      write_u32_le(buf, 0x00008067U) // ret
    }
    Ret(None) => write_u32_le(buf, 0x00008067U)
    _ => ()
  }
}
