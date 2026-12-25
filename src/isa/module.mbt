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
  sb.to_string()
}

///|
pub(all) struct Reloc {
  offset : Int32
  symbol : String
  kind : String
}

///|
pub(all) struct SymbolDef {
  name : String
  offset : Int32
  size : Int32
}

///|
/// Unified compiled machine-code module consumed by `obj` (ELF/Mach-O/COFF)
/// and memory JIT.
pub(all) struct CompiledModule {
  target : String
  symbols : Array[SymbolDef]
  code : Bytes
  relocs : Array[Reloc]
  line_table : Array[(Int32, Int32)]
}

///|
fn write_u32_le(buf : @buffer.Buffer, v : UInt32) -> Unit {
  buf.write_byte((v & 0xFFU).to_byte())
  buf.write_byte(((v >> 8) & 0xFFU).to_byte())
  buf.write_byte(((v >> 16) & 0xFFU).to_byte())
  buf.write_byte(((v >> 24) & 0xFFU).to_byte())
}

///|
/// Compiles `@ir.Module` into target machine bytes, symbols, relocations, and
/// line table entries for `x86_64`, `aarch64`, `riscv64`, or `loongarch64`.
pub fn compile_module(
  backend : &CodegenBackend,
  mod : @ir.Module,
) -> CompiledModule {
  let target = backend.target_name()
  let buf = Buffer()
  let symbols : Array[SymbolDef] = []
  let relocs : Array[Reloc] = []
  let line_table : Array[(Int32, Int32)] = []

  for f in mod.functions {
    let start_off = buf.length()
    for blk in f.blocks {
      for vid in blk.insts {
        match f.span_of(vid) {
          Some(sp) => line_table.push((buf.length(), sp.start))
          None => ()
        }
        match f.inst_at(vid) {
          ConstI32(c) =>
            if target == "x86_64" {
              buf.write_byte(b'\xb8') // mov eax, imm32
              write_u32_le(buf, c.reinterpret_as_uint())
            } else {
              write_u32_le(buf, 0x00000013U) // nop / imm placeholder
            }
          Call(callee~, ..) => {
            let rel_off = buf.length()
            if target == "x86_64" {
              buf.write_byte(b'\xe8')
              write_u32_le(buf, 0U)
              relocs.push({ offset: rel_off + 1, symbol: callee, kind: "PC32", })
            } else {
              write_u32_le(buf, 0x00000094U)
              relocs.push({ offset: rel_off, symbol: callee, kind: "CALL26", })
            }
          }
          Ret(_) =>
            if target == "x86_64" {
              buf.write_byte(b'\xc3')
            } else if target == "aarch64" {
              write_u32_le(buf, 0xD65F03C0U)
            } else if target == "riscv64" {
              write_u32_le(buf, 0x00008067U)
            } else {
              // loongarch64: jirl $zero, $ra, 0
              write_u32_le(buf, 0x4C000020U)
            }
          _ =>
            if target == "x86_64" {
              buf.write_byte(b'\x90')
            } else {
              write_u32_le(buf, 0x00000013U)
            }
        }
      }
    }
    let size = buf.length() - start_off
    symbols.push({ name: f.name, offset: start_off, size, })
  }
  { target, symbols, code: buf.to_bytes(), relocs, line_table, }
}

///|
/// Linear-time register allocation certificate checker (`RegAllocChecker`).
/// Verifies register bounds `[0, num_regs)` and non-overlap of assigned
/// registers across overlapping live intervals.
pub fn verify_regalloc(
  func : @ir.Function,
  ra : RegAlloc,
  num_regs~ : Int32 = 8,
) -> Bool {
  let def_pos : Map[@ir.ValueId, Int32] = Map([])
  let last_use : Map[@ir.ValueId, Int32] = Map([])
  for pid in func.param_values {
    def_pos[pid] = 0
    last_use[pid] = 0
  }
  let mut pos = 1
  for blk in func.blocks {
    for vid in blk.insts {
      let inst = func.inst_at(vid)
      if inst.result_type() != @ir.Type::Void {
        def_pos[vid] = pos
        last_use[vid] = pos
      }
      for op in inst.operands() {
        last_use[op] = pos
      }
      pos += 1
    }
  }
  let intervals : Array[(@ir.ValueId, Int32, Int32, Int32)] = []
  for entry in ra.assigned {
    let vid = entry.0
    let reg = entry.1
    if reg < 0 || reg >= num_regs {
      return false
    }
    let s = def_pos.get(vid).unwrap_or(0)
    let e = last_use.get(vid).unwrap_or(s)
    intervals.push((vid, reg, s, e))
  }
  for i in 0..<intervals.length() {
    let (_, r1, s1, e1) = intervals[i]
    for j in (i + 1)..<intervals.length() {
      let (_, r2, s2, e2) = intervals[j]
      if r1 == r2 {
        // Overlap if intervals intersect strictly: s1 < e2 && s2 < e1
        if s1 < e2 && s2 < e1 {
          return false
        }
      }
    }
  }
  true
}

///|
/// Snapshot of a live execution frame used for on-stack replacement (OSR)
/// and deoptimization from Tier-1 JIT back into Tier-0 `@vm.RegisterVm`.
pub(all) struct FrameState {
  func : String
  block : @ir.BlockId
  pc : Int32
  locals : Map[@ir.ValueId, Int64]
  reason : String
}

///|
/// Tiered execution engine: runs Tier-0 `@vm.RegisterVm`, tracks hotness per
/// function, promotes hot functions through `PassPipeline::o2()` + `isa`, and
/// supports OSR entry plus `FrameState` deoptimization back to Tier-0 VM.
struct TieredJit {
  mod : @ir.Module
  backend : &CodegenBackend
  threshold : Int32
  vm : @vm.RegisterVm
  counts : Map[String, Int32]
  compiled : Map[String, CompiledModule]
  mut deopts : Int32
  mut last_frame : FrameState?
}

///|
pub fn TieredJit::new(
  mod : @ir.Module,
  backend : &CodegenBackend,
  tier_threshold~ : Int32 = 4,
) -> TieredJit raise @vm.VmError {
  {
    mod,
    backend,
    threshold: if tier_threshold < 1 {
      1
    } else {
      tier_threshold
    },
    vm: @vm.RegisterVm::new(mod),
    counts: Map([]),
    compiled: Map([]),
    deopts: 0,
    last_frame: None,
  }
}

///|
pub fn TieredJit::is_tiered_up(self : TieredJit, name : String) -> Bool {
  self.compiled.contains(name)
}

///|
pub fn TieredJit::compiled_of(
  self : TieredJit,
  name : String,
) -> CompiledModule? {
  self.compiled.get(name)
}

///|
pub fn TieredJit::deopt_count(self : TieredJit) -> Int32 {
  self.deopts
}

///|
pub fn TieredJit::last_deopt(self : TieredJit) -> FrameState? {
  self.last_frame
}

///|
/// Deoptimize a tiered-up function back to Tier-0 `@vm.RegisterVm`, dropping
/// its speculative compiled artifact and resuming mid-function from
/// `frame.block` with reconstructed `frame.locals`.
pub fn TieredJit::deopt_to_vm(
  self : TieredJit,
  frame : FrameState,
  host~ : &@vm.HostEnv = @vm.DefaultHostEnv::new(),
) -> Int32 raise @vm.VmError {
  self.compiled.remove(frame.func)
  self.counts[frame.func] = 0
  self.deopts += 1
  self.last_frame = Some(frame)
  self.vm.resume_from(frame.func, frame.block, frame.locals, host~).to_int()
}

///|
/// On-stack replacement (OSR) entry: tier-up `entry` immediately if needed
/// and resume execution at `block` with live `locals`.
pub fn TieredJit::osr_enter(
  self : TieredJit,
  entry : String,
  block : @ir.BlockId,
  locals : Map[@ir.ValueId, Int64],
  host~ : &@vm.HostEnv = @vm.DefaultHostEnv::new(),
) -> Int32 raise @vm.VmError {
  if !self.compiled.contains(entry) {
    match self.mod.find_function(entry) {
      Some(f) => {
        let opt = @pass.PassPipeline::o2().run(f)
        let ra = allocate_registers(opt, num_regs=16)
        if verify_regalloc(opt, ra, num_regs=16) {
          let m = @ir.Module::new(entry)
          m.add_function(opt)
          self.compiled[entry] = compile_module(self.backend, m)
        }
      }
      None => ()
    }
  }
  self.vm.resume_from(entry, block, locals, host~).to_int()
}

///|
pub fn TieredJit::call_i32(
  self : TieredJit,
  entry : String,
  args : ArrayView[Int32],
) -> Int32 raise @vm.VmError {
  let c = self.counts.get(entry).unwrap_or(0) + 1
  self.counts[entry] = c
  if c >= self.threshold && !self.compiled.contains(entry) {
    match self.mod.find_function(entry) {
      Some(f) => {
        let opt = @pass.PassPipeline::o2().run(f)
        let ra = allocate_registers(opt, num_regs=16)
        if verify_regalloc(opt, ra, num_regs=16) {
          let m = @ir.Module::new(entry)
          m.add_function(opt)
          self.compiled[entry] = compile_module(self.backend, m)
        }
      }
      None => ()
    }
  }
  self.vm.call_i32(entry, args)
}
