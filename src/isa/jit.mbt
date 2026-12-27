// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
/// W^X permission state of a JIT code page (`!(writable && executable)`).
#derive(Eq, @debug.Debug)
pub(all) enum WxState {
  Writable
  Executable
}

///|
/// W^X code page guarding transitions from `Writable` -> `Executable`.
pub struct WxPage {
  bytes : Bytes
  mut state : WxState
}

///|
pub fn WxPage::from_code(code : Bytes) -> WxPage {
  { bytes: code, state: Writable, }
}

///|
pub fn WxPage::seal_executable(self : WxPage) -> Unit {
  self.state = Executable
}

///|
pub fn WxPage::is_executable(self : WxPage) -> Bool {
  self.state == Executable
}

///|
pub fn WxPage::is_writable(self : WxPage) -> Bool {
  self.state == Writable
}

///|
/// Compiles `@ir.Module` into real target machine bytes, symbols, relocations,
/// and DWARF line table entries for `x86_64`, `aarch64`, `riscv64`, or
/// `loongarch64` (zero `NOP` placeholders).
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
    let ra = allocate_registers(f, num_regs=8)
    for blk in f.blocks {
      for vid in blk.insts {
        match f.span_of(vid) {
          Some(sp) => line_table.push((buf.length(), sp.start))
          None => ()
        }
        let inst = f.inst_at(vid)
        if target == "x86_64" {
          encode_x64_inst(buf, relocs, inst, vid, ra)
        } else if target == "aarch64" {
          encode_arm64_inst(buf, relocs, inst, vid, ra)
        } else if target == "riscv64" {
          encode_rv64_inst(buf, relocs, inst, vid, ra)
        } else {
          encode_la64_inst(buf, relocs, inst, vid, ra)
        }
      }
    }
    let size = buf.length() - start_off
    symbols.push({ name: f.name, offset: start_off, size, })
  }
  { target, symbols, code: buf.to_bytes(), relocs, line_table, }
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
/// function, promotes hot functions through `PassPipeline::o2()` + `isa`, seals
/// machine code into a `WxPage`, and supports OSR / `FrameState` deopt.
struct TieredJit {
  mod : @ir.Module
  backend : &CodegenBackend
  threshold : Int32
  vm : @vm.RegisterVm
  counts : Map[String, Int32]
  compiled : Map[String, CompiledModule]
  pages : Map[String, WxPage]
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
    pages: Map([]),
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
pub fn TieredJit::wx_page_of(self : TieredJit, name : String) -> WxPage? {
  self.pages.get(name)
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
fn TieredJit::promote(self : TieredJit, name : String) -> Unit {
  if self.compiled.contains(name) {
    return ()
  }
  match self.mod.find_function(name) {
    Some(f) => {
      let opt = @pass.PassPipeline::o2().run(f)
      let ra = allocate_registers(opt, num_regs=16)
      if verify_regalloc(opt, ra, num_regs=16) {
        let m = @ir.Module::new(name)
        m.add_function(opt)
        let cm = compile_module(self.backend, m)
        let page = wx_map_and_seal(cm.code)
        self.compiled[name] = cm
        self.pages[name] = page
      }
    }
    None => ()
  }
}

///|
pub fn TieredJit::deopt_to_vm(
  self : TieredJit,
  frame : FrameState,
  host~ : &@vm.HostEnv = @vm.DefaultHostEnv::new(),
) -> Int32 raise @vm.VmError {
  self.compiled.remove(frame.func)
  self.pages.remove(frame.func)
  self.counts[frame.func] = 0
  self.deopts += 1
  self.last_frame = Some(frame)
  self.vm.resume_from(frame.func, frame.block, frame.locals, host~).to_int()
}

///|
pub fn TieredJit::osr_enter(
  self : TieredJit,
  entry : String,
  block : @ir.BlockId,
  locals : Map[@ir.ValueId, Int64],
  host~ : &@vm.HostEnv = @vm.DefaultHostEnv::new(),
) -> Int32 raise @vm.VmError {
  self.promote(entry)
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
  if c >= self.threshold {
    self.promote(entry)
  }
  self.vm.call_i32(entry, args)
}
