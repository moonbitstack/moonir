// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
  peephole_optimize(sb.to_string())
}

///|
/// Emit real AArch64 32-bit machine code encoding for a single IR instruction.
fn encode_arm64_inst(
  buf : @buffer.Buffer,
  relocs : Array[Reloc],
  inst : @ir.Inst,
  vid : @ir.ValueId,
  ra : RegAlloc,
) -> Unit {
  let rd = reg_idx(ra, vid, 31).reinterpret_as_uint()
  let r = fn(v : @ir.ValueId) -> UInt32 {
    reg_idx(ra, v, 31).reinterpret_as_uint()
  }
  match inst {
    ConstI32(c) => {
      let imm16 = (c & 0xFFFF).reinterpret_as_uint()
      write_u32_le(buf, 0x52800000U | (imm16 << 5) | rd) // movz wRd, #imm16
    }
    Add(a, b, _) =>
      write_u32_le(buf, 0x0B000000U | (r(b) << 16) | (r(a) << 5) | rd)
    Sub(a, b, _) =>
      write_u32_le(buf, 0x4B000000U | (r(b) << 16) | (r(a) << 5) | rd)
    Mul(a, b, _) =>
      write_u32_le(buf, 0x1B007C00U | (r(b) << 16) | (r(a) << 5) | rd)
    Div(a, b, _) =>
      write_u32_le(buf, 0x1AC00C00U | (r(b) << 16) | (r(a) << 5) | rd)
    UDiv(a, b, _) =>
      write_u32_le(buf, 0x1AC00800U | (r(b) << 16) | (r(a) << 5) | rd)
    BitAnd(a, b, _) =>
      write_u32_le(buf, 0x0A000000U | (r(b) << 16) | (r(a) << 5) | rd)
    BitOr(a, b, _) =>
      write_u32_le(buf, 0x2A000000U | (r(b) << 16) | (r(a) << 5) | rd)
    BitXor(a, b, _) =>
      write_u32_le(buf, 0x4A000000U | (r(b) << 16) | (r(a) << 5) | rd)
    Shl(a, b, _) =>
      write_u32_le(buf, 0x1AC02000U | (r(b) << 16) | (r(a) << 5) | rd)
    Shr(a, b, _) =>
      write_u32_le(buf, 0x1AC02800U | (r(b) << 16) | (r(a) << 5) | rd)
    CmpLt(a, b, _)
    | CmpEq(a, b, _)
    | CmpLe(a, b, _)
    | CmpGt(a, b, _)
    | CmpNe(a, b, _) => {
      write_u32_le(buf, 0x6B00001FU | (r(b) << 16) | (r(a) << 5)) // cmp wA, wB
      let cond_inv = match inst {
        CmpEq(_, _, _) => 1U
        CmpNe(_, _, _) => 0U
        CmpLt(_, _, _) => 10U
        CmpLe(_, _, _) => 12U
        _ => 13U
      }
      write_u32_le(buf, 0x1A9F07E0U | (cond_inv << 12) | rd) // cset wRd, cond
    }
    Load(p, _) | AtomicLoad(ptr=p, ..) =>
      write_u32_le(buf, 0xB9400000U | (r(p) << 5) | rd) // ldr wRd, [xP]
    Store(p, v) | AtomicStore(ptr=p, val=v) =>
      write_u32_le(buf, 0xB9000000U | (r(p) << 5) | r(v)) // str wV, [xP]
    Call(callee~, ..) | Invoke(callee~, ..) => {
      let off = buf.length()
      write_u32_le(buf, 0x94000000U) // bl #0
      relocs.push({ offset: off, symbol: callee, kind: "CALL26", })
    }
    TailCall(callee~, ..) => {
      let off = buf.length()
      write_u32_le(buf, 0x14000000U) // b #0
      relocs.push({ offset: off, symbol: callee, kind: "JUMP26", })
    }
    Br(_) | BrArgs(_, _) => write_u32_le(buf, 0x14000000U)
    CondBr(c, _, _) | CondBrArgs(c, _, _, _, _) =>
      write_u32_le(buf, 0x35000000U | r(c)) // cbnz wC, #0
    Ret(Some(v)) => {
      if r(v) != 0U {
        write_u32_le(buf, 0x2A0003E0U | (r(v) << 16)) // mov w0, wV
      }
      write_u32_le(buf, 0xD65F03C0U) // ret
    }
    Ret(None) => write_u32_le(buf, 0xD65F03C0U)
    _ => ()
  }
}
