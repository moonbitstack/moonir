// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, @debug.Debug)
pub(all) suberror VmError {
  OutOfFuel
  DivisionByZero
  InvalidMemory(String)
  UnknownFunction(String)
  HostFault(String)
  Trap(String)
}

///|
pub impl Show for VmError with fn output(self, logger) {
  match self {
    OutOfFuel => logger.write_string("VmError::OutOfFuel")
    DivisionByZero => logger.write_string("VmError::DivisionByZero")
    InvalidMemory(m) => logger.write_string("VmError::InvalidMemory(\{m})")
    UnknownFunction(m) => logger.write_string("VmError::UnknownFunction(\{m})")
    HostFault(m) => logger.write_string("VmError::HostFault(\{m})")
    Trap(m) => logger.write_string("VmError::Trap(\{m})")
  }
}

///|
/// Horizontal host-environment protocol shared between `vm` and native JIT.
pub(open) trait HostEnv {
  fn call_host(Self, String, ArrayView[Int64]) -> Int64 raise VmError
  fn on_safepoint(Self, Int32) -> Unit
}

///|
/// Default host environment supporting registered host callbacks and safepoint
/// counting.
struct DefaultHostEnv {
  fns : Map[String, (ArrayView[Int64]) -> Int64 raise VmError]
  mut safepoints : Int32
}

///|
pub fn DefaultHostEnv::new() -> DefaultHostEnv {
  { fns: Map([]), safepoints: 0, }
}

///|
pub fn DefaultHostEnv::register(
  self : DefaultHostEnv,
  name : String,
  f : (ArrayView[Int64]) -> Int64 raise VmError,
) -> Unit {
  self.fns[name] = f
}

///|
pub fn DefaultHostEnv::safepoint_hits(self : DefaultHostEnv) -> Int32 {
  self.safepoints
}

///|
pub impl HostEnv for DefaultHostEnv with fn call_host(self, name, args) {
  match self.fns.get(name) {
    Some(f) => f(args)
    None => raise VmError::UnknownFunction("host function not found: " + name)
  }
}

///|
pub impl HostEnv for DefaultHostEnv with fn on_safepoint(self, _pc) {
  self.safepoints += 1
}

///|
pub struct VmConfig {
  fuel : Int64
  safepoint_interval : Int32
  mem_words : Int32
}

///|
pub fn VmConfig::new(
  fuel~ : Int64 = 1_000_000L,
  safepoint_interval~ : Int32 = 64,
  mem_words~ : Int32 = 4096,
) -> VmConfig {
  { fuel, safepoint_interval, mem_words, }
}

///|
/// Register-VM bytecode instruction lowered from `@ir.Inst`.
priv enum VmOp {
  Nop
  LoadConst(dst~ : Int32, val~ : Int64)
  Add(dst~ : Int32, a~ : Int32, b~ : Int32)
  Sub(dst~ : Int32, a~ : Int32, b~ : Int32)
  Mul(dst~ : Int32, a~ : Int32, b~ : Int32)
  Div(dst~ : Int32, a~ : Int32, b~ : Int32)
  BitAnd(dst~ : Int32, a~ : Int32, b~ : Int32)
  BitOr(dst~ : Int32, a~ : Int32, b~ : Int32)
  BitXor(dst~ : Int32, a~ : Int32, b~ : Int32)
  Shl(dst~ : Int32, a~ : Int32, b~ : Int32)
  Shr(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpLt(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpEq(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpLe(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpGt(dst~ : Int32, a~ : Int32, b~ : Int32)
  CmpNe(dst~ : Int32, a~ : Int32, b~ : Int32)
  Select(dst~ : Int32, cond~ : Int32, a~ : Int32, b~ : Int32)
  Alloca(dst~ : Int32)
  LoadMem(dst~ : Int32, ptr~ : Int32)
  StoreMem(ptr~ : Int32, val~ : Int32)
  Call(dst~ : Int32, callee~ : String, args~ : Array[Int32])
  TailCall(callee~ : String, args~ : Array[Int32])
  Invoke(
    dst~ : Int32,
    callee~ : String,
    args~ : Array[Int32],
    normal_pc~ : Int32,
    unwind_pc~ : Int32,
  )
  LandingPad(dst~ : Int32)
  VecPack4(dst~ : Int32, a~ : Int32, b~ : Int32, c~ : Int32, d~ : Int32)
  VecLane(dst~ : Int32, vec~ : Int32, lane~ : Int32)
  VecBin(dst~ : Int32, kind~ : Int32, a~ : Int32, b~ : Int32)
  Jump(pc~ : Int32, moves~ : Array[(Int32, Int32)])
  JumpIf(
    cond~ : Int32,
    t_pc~ : Int32,
    t_moves~ : Array[(Int32, Int32)],
    f_pc~ : Int32,
    f_moves~ : Array[(Int32, Int32)],
  )
  Ret(src~ : Int32?)
}

///|
priv struct CompiledFunc {
  param_regs : Array[Int32]
  num_regs : Int32
  block_start : Array[Int32]
  code : Array[VmOp]
}

///|
fn compile_ir_func(func : @ir.Function) -> CompiledFunc {
  let block_params : Array[Array[Int32]] = Array::makei(func.blocks.length(), fn(
    _,
  ) {
    []
  })
  for b = 0; b < func.blocks.length(); b = b + 1 {
    for vid in func.blocks[b].insts {
      match func.inst_at(vid) {
        BlockParam(index~, ..) => {
          while block_params[b].length() <= index {
            block_params[b].push(0)
          }
          block_params[b][index] = vid
        }
        _ => ()
      }
    }
  }
  let block_start : Array[Int32] = Array::make(func.blocks.length(), 0)
  let code : Array[VmOp] = []
  for b = 0; b < func.blocks.length(); b = b + 1 {
    block_start[b] = code.length()
    for vid in func.blocks[b].insts {
      let op = match func.inst_at(vid) {
        Param(..) | BlockParam(..) => Nop
        ConstI32(c) => LoadConst(dst=vid, val=c.to_int64())
        ConstI64(c) => LoadConst(dst=vid, val=c)
        ConstF64(c) => LoadConst(dst=vid, val=c.to_int64())
        Add(a, b2, V128) => VecBin(dst=vid, kind=0, a~, b=b2)
        Sub(a, b2, V128) => VecBin(dst=vid, kind=1, a~, b=b2)
        Mul(a, b2, V128) => VecBin(dst=vid, kind=2, a~, b=b2)
        BitAnd(a, b2, V128) => VecBin(dst=vid, kind=3, a~, b=b2)
        BitOr(a, b2, V128) => VecBin(dst=vid, kind=4, a~, b=b2)
        BitXor(a, b2, V128) => VecBin(dst=vid, kind=5, a~, b=b2)
        Add(a, b2, _) => Add(dst=vid, a~, b=b2)
        Sub(a, b2, _) => Sub(dst=vid, a~, b=b2)
        Mul(a, b2, _) => Mul(dst=vid, a~, b=b2)
        Div(a, b2, _) => Div(dst=vid, a~, b=b2)
        BitAnd(a, b2, _) => BitAnd(dst=vid, a~, b=b2)
        BitOr(a, b2, _) => BitOr(dst=vid, a~, b=b2)
        BitXor(a, b2, _) => BitXor(dst=vid, a~, b=b2)
        Shl(a, b2, _) => Shl(dst=vid, a~, b=b2)
        Shr(a, b2, _) => Shr(dst=vid, a~, b=b2)
        CmpLt(a, b2, _) => CmpLt(dst=vid, a~, b=b2)
        CmpEq(a, b2, _) => CmpEq(dst=vid, a~, b=b2)
        CmpLe(a, b2, _) => CmpLe(dst=vid, a~, b=b2)
        CmpGt(a, b2, _) => CmpGt(dst=vid, a~, b=b2)
        CmpNe(a, b2, _) => CmpNe(dst=vid, a~, b=b2)
        Select(c, a, b2, _) => Select(dst=vid, cond=c, a~, b=b2)
        Alloca(_) => Alloca(dst=vid)
        Load(p, _) => LoadMem(dst=vid, ptr=p)
        Store(p, v) => StoreMem(ptr=p, val=v)
        GlobalAddr(..) => LoadConst(dst=vid, val=0L)
        Call(callee~, args~, ..) => Call(dst=vid, callee~, args~)
        TailCall(callee~, args~, ..) => TailCall(callee~, args~)
        Invoke(callee~, args~, normal~, unwind~, ..) =>
          Invoke(dst=vid, callee~, args~, normal_pc=normal, unwind_pc=unwind)
        LandingPad(..) => LandingPad(dst=vid)
        VecPack4(a, b2, c, d) => VecPack4(dst=vid, a~, b=b2, c~, d~)
        VecLane(v, lane) => VecLane(dst=vid, vec=v, lane~)
        Br(t) => Jump(pc=t, moves=[])
        BrArgs(t, args) => {
          let moves : Array[(Int32, Int32)] = []
          for i = 0; i < args.length(); i = i + 1 {
            if i < block_params[t].length() {
              moves.push((block_params[t][i], args[i]))
            }
          }
          Jump(pc=t, moves~)
        }
        CondBr(c, t1, t2) =>
          JumpIf(cond=c, t_pc=t1, t_moves=[], f_pc=t2, f_moves=[])
        CondBrArgs(c, t1, a1, t2, a2) => {
          let m1 : Array[(Int32, Int32)] = []
          for i = 0; i < a1.length(); i = i + 1 {
            if i < block_params[t1].length() {
              m1.push((block_params[t1][i], a1[i]))
            }
          }
          let m2 : Array[(Int32, Int32)] = []
          for i = 0; i < a2.length(); i = i + 1 {
            if i < block_params[t2].length() {
              m2.push((block_params[t2][i], a2[i]))
            }
          }
          JumpIf(cond=c, t_pc=t1, t_moves=m1, f_pc=t2, f_moves=m2)
        }
        Ret(src) => Ret(src~)
      }
      code.push(op)
    }
  }
  // Patch block ids to instruction PCs
  for i = 0; i < code.length(); i = i + 1 {
    code[i] = match code[i] {
      Jump(pc=b, moves~) => Jump(pc=block_start[b], moves~)
      JumpIf(cond~, t_pc=b1, t_moves~, f_pc=b2, f_moves~) =>
        JumpIf(
          cond~,
          t_pc=block_start[b1],
          t_moves~,
          f_pc=block_start[b2],
          f_moves~,
        )
      Invoke(dst~, callee~, args~, normal_pc=bn, unwind_pc=bu) =>
        Invoke(
          dst~,
          callee~,
          args~,
          normal_pc=block_start[bn],
          unwind_pc=block_start[bu],
        )
      other => other
    }
  }
  {
    param_regs: func.param_values.copy(),
    num_regs: func.arena.length() + 1,
    block_start,
    code,
  }
}

///|
/// Embeddable deterministic 64-bit register VM executing `@ir.Module`.
struct RegisterVm {
  funcs : Map[String, CompiledFunc]
  config : VmConfig
  mem : Array[Int64]
  mut alloc_ptr : Int32
  mut fuel_left : Int64
  mut ticks : Int32
}

///|
pub fn RegisterVm::new(
  mod : @ir.Module,
  config~ : VmConfig = VmConfig::new(),
) -> RegisterVm raise VmError {
  for f in mod.functions {
    @ir.verify_function(f) catch {
      err => raise VmError::Trap(Show::to_string(err))
    }
  }
  let funcs : Map[String, CompiledFunc] = Map([])
  for f in mod.functions {
    funcs[f.name] = compile_ir_func(f)
  }
  {
    funcs,
    config,
    mem: Array::make(config.mem_words, 0L),
    alloc_ptr: 0,
    fuel_left: config.fuel,
    ticks: 0,
  }
}

///|
pub fn RegisterVm::remaining_fuel(self : RegisterVm) -> Int64 {
  self.fuel_left
}

///|
fn RegisterVm::exec_loop(
  self : RegisterVm,
  start_name : String,
  init_regs : Array[Int64],
  start_pc : Int32,
  host : &HostEnv,
) -> Int64 raise VmError {
  let mut cur_name = start_name
  let mut regs = init_regs
  let mut pc = start_pc
  while true {
    let cf = match self.funcs.get(cur_name) {
      Some(f) => f
      None => raise VmError::UnknownFunction(cur_name)
    }
    let vecs : Map[Int32, FixedArray[Int32]] = Map([])
    let mut exc_code : Int64 = 0L
    fn v4(id : Int32) -> FixedArray[Int32] {
      vecs.get(id).unwrap_or([0, 0, 0, 0])
    }

    let mut tail_called = false
    while !tail_called {
      if self.fuel_left <= 0L {
        raise VmError::OutOfFuel
      }
      self.fuel_left -= 1L
      self.ticks += 1
      if self.config.safepoint_interval > 0 &&
        self.ticks % self.config.safepoint_interval == 0 {
        host.on_safepoint(pc)
      }
      match cf.code[pc] {
        Nop => pc += 1
        LoadConst(dst~, val~) => {
          regs[dst] = val
          pc += 1
        }
        VecPack4(dst~, a~, b~, c~, d~) => {
          vecs[dst] = [
            regs[a].to_int(),
            regs[b].to_int(),
            regs[c].to_int(),
            regs[d].to_int(),
          ]
          pc += 1
        }
        VecLane(dst~, vec~, lane~) => {
          regs[dst] = v4(vec)[lane & 3].to_int64()
          pc += 1
        }
        VecBin(dst~, kind~, a~, b~) => {
          let va = v4(a)
          let vb = v4(b)
          vecs[dst] = match kind {
            0 => [va[0] + vb[0], va[1] + vb[1], va[2] + vb[2], va[3] + vb[3]]
            1 => [va[0] - vb[0], va[1] - vb[1], va[2] - vb[2], va[3] - vb[3]]
            2 => [va[0] * vb[0], va[1] * vb[1], va[2] * vb[2], va[3] * vb[3]]
            3 => [va[0] & vb[0], va[1] & vb[1], va[2] & vb[2], va[3] & vb[3]]
            4 => [va[0] | vb[0], va[1] | vb[1], va[2] | vb[2], va[3] | vb[3]]
            _ => [va[0] ^ vb[0], va[1] ^ vb[1], va[2] ^ vb[2], va[3] ^ vb[3]]
          }
          pc += 1
        }
        Add(dst~, a~, b~) => {
          regs[dst] = regs[a] + regs[b]
          pc += 1
        }
        Sub(dst~, a~, b~) => {
          regs[dst] = regs[a] - regs[b]
          pc += 1
        }
        Mul(dst~, a~, b~) => {
          regs[dst] = regs[a] * regs[b]
          pc += 1
        }
        Div(dst~, a~, b~) => {
          if regs[b] == 0L {
            raise VmError::DivisionByZero
          }
          regs[dst] = regs[a] / regs[b]
          pc += 1
        }
        BitAnd(dst~, a~, b~) => {
          regs[dst] = regs[a] & regs[b]
          pc += 1
        }
        BitOr(dst~, a~, b~) => {
          regs[dst] = regs[a] | regs[b]
          pc += 1
        }
        BitXor(dst~, a~, b~) => {
          regs[dst] = regs[a] ^ regs[b]
          pc += 1
        }
        Shl(dst~, a~, b~) => {
          regs[dst] = regs[a] << (regs[b].to_int() & 63)
          pc += 1
        }
        Shr(dst~, a~, b~) => {
          regs[dst] = regs[a] >> (regs[b].to_int() & 63)
          pc += 1
        }
        CmpLt(dst~, a~, b~) => {
          regs[dst] = if regs[a] < regs[b] { 1L } else { 0L }
          pc += 1
        }
        CmpEq(dst~, a~, b~) => {
          regs[dst] = if regs[a] == regs[b] { 1L } else { 0L }
          pc += 1
        }
        CmpLe(dst~, a~, b~) => {
          regs[dst] = if regs[a] <= regs[b] { 1L } else { 0L }
          pc += 1
        }
        CmpGt(dst~, a~, b~) => {
          regs[dst] = if regs[a] > regs[b] { 1L } else { 0L }
          pc += 1
        }
        CmpNe(dst~, a~, b~) => {
          regs[dst] = if regs[a] != regs[b] { 1L } else { 0L }
          pc += 1
        }
        Select(dst~, cond~, a~, b~) => {
          regs[dst] = if regs[cond] != 0L { regs[a] } else { regs[b] }
          pc += 1
        }
        Alloca(dst~) => {
          if self.alloc_ptr >= self.mem.length() {
            raise VmError::InvalidMemory("VM alloca out of memory")
          }
          regs[dst] = self.alloc_ptr.to_int64()
          self.alloc_ptr += 1
          pc += 1
        }
        LoadMem(dst~, ptr~) => {
          let addr = regs[ptr].to_int()
          if addr < 0 || addr >= self.mem.length() {
            raise VmError::InvalidMemory("load out of bounds")
          }
          regs[dst] = self.mem[addr]
          pc += 1
        }
        StoreMem(ptr~, val~) => {
          let addr = regs[ptr].to_int()
          if addr < 0 || addr >= self.mem.length() {
            raise VmError::InvalidMemory("store out of bounds")
          }
          self.mem[addr] = regs[val]
          pc += 1
        }
        Call(dst~, callee~, args~) => {
          let cargs : Array[Int64] = Array(capacity=args.length())
          for a in args {
            cargs.push(regs[a])
          }
          let res = if self.funcs.contains(callee) {
            self.exec_func(callee, cargs[:], host)
          } else {
            host.call_host(callee, cargs[:])
          }
          regs[dst] = res
          pc += 1
        }
        Invoke(dst~, callee~, args~, normal_pc~, unwind_pc~) => {
          let cargs : Array[Int64] = Array(capacity=args.length())
          for a in args {
            cargs.push(regs[a])
          }
          let outcome : Result[Int64, VmError] = Ok(
            if self.funcs.contains(callee) {
              self.exec_func(callee, cargs[:], host)
            } else {
              host.call_host(callee, cargs[:])
            },
          ) catch {
            err => Err(err)
          }
          match outcome {
            Ok(res) => {
              regs[dst] = res
              pc = normal_pc
            }
            Err(VmError::OutOfFuel) => raise VmError::OutOfFuel
            Err(VmError::DivisionByZero) => {
              exc_code = 1L
              pc = unwind_pc
            }
            Err(VmError::Trap(_)) => {
              exc_code = 2L
              pc = unwind_pc
            }
            Err(VmError::HostFault(_)) => {
              exc_code = 3L
              pc = unwind_pc
            }
            Err(VmError::UnknownFunction(_)) => {
              exc_code = 4L
              pc = unwind_pc
            }
            Err(VmError::InvalidMemory(_)) => {
              exc_code = 5L
              pc = unwind_pc
            }
          }
        }
        LandingPad(dst~) => {
          regs[dst] = exc_code
          pc += 1
        }
        TailCall(callee~, args~) => {
          let next_args : Array[Int64] = Array(capacity=args.length())
          for a in args {
            next_args.push(regs[a])
          }
          if self.funcs.contains(callee) {
            let next_cf = self.funcs[callee]
            let next_regs : Array[Int64] = Array::make(next_cf.num_regs, 0L)
            for i = 0; i < next_cf.param_regs.length(); i = i + 1 {
              next_regs[next_cf.param_regs[i]] = if i < next_args.length() {
                next_args[i]
              } else {
                0L
              }
            }
            cur_name = callee
            regs = next_regs
            pc = 0
            tail_called = true
          } else {
            return host.call_host(callee, next_args[:])
          }
        }
        Jump(pc=target, moves~) => {
          let tmp_vals : Array[Int64] = Array(capacity=moves.length())
          for m in moves {
            tmp_vals.push(regs[m.1])
          }
          for i = 0; i < moves.length(); i = i + 1 {
            regs[moves[i].0] = tmp_vals[i]
          }
          pc = target
        }
        JumpIf(cond~, t_pc~, t_moves~, f_pc~, f_moves~) => {
          let take_t = regs[cond] != 0L
          let moves = if take_t { t_moves } else { f_moves }
          let tmp_vals : Array[Int64] = Array(capacity=moves.length())
          for m in moves {
            tmp_vals.push(regs[m.1])
          }
          for i = 0; i < moves.length(); i = i + 1 {
            regs[moves[i].0] = tmp_vals[i]
          }
          pc = if take_t { t_pc } else { f_pc }
        }
        Ret(src=Some(src)) => return regs[src]
        Ret(src=None) => return 0L
      }
    }
  }
  0L
}

///|
fn RegisterVm::exec_func(
  self : RegisterVm,
  entry : String,
  args : ArrayView[Int64],
  host : &HostEnv,
) -> Int64 raise VmError {
  let cf = match self.funcs.get(entry) {
    Some(f) => f
    None => raise VmError::UnknownFunction(entry)
  }
  let regs : Array[Int64] = Array::make(cf.num_regs, 0L)
  for i = 0; i < cf.param_regs.length(); i = i + 1 {
    regs[cf.param_regs[i]] = if i < args.length() { args[i] } else { 0L }
  }
  self.exec_loop(entry, regs, 0, host)
}

///|
/// Resume execution of `entry` at basic block `block` with pre-populated SSA
/// register values `locals` (used by tiered JIT deoptimization and OSR).
pub fn RegisterVm::resume_from(
  self : RegisterVm,
  entry : String,
  block : @ir.BlockId,
  locals : Map[@ir.ValueId, Int64],
  host~ : &HostEnv = DefaultHostEnv::new(),
) -> Int64 raise VmError {
  self.fuel_left = self.config.fuel
  let cf = match self.funcs.get(entry) {
    Some(f) => f
    None => raise VmError::UnknownFunction(entry)
  }
  if block < 0 || block >= cf.block_start.length() {
    raise VmError::Trap("resume_from: invalid block id \{block}")
  }
  let regs : Array[Int64] = Array::make(cf.num_regs, 0L)
  for entry_kv in locals {
    let vid = entry_kv.0
    if vid >= 0 && vid < regs.length() {
      regs[vid] = entry_kv.1
    }
  }
  self.exec_loop(entry, regs, cf.block_start[block], host)
}

///|
pub fn RegisterVm::call_i64(
  self : RegisterVm,
  entry : String,
  args : ArrayView[Int64],
  host~ : &HostEnv = DefaultHostEnv::new(),
) -> Int64 raise VmError {
  self.fuel_left = self.config.fuel
  self.exec_func(entry, args, host)
}

///|
pub fn RegisterVm::call_i32(
  self : RegisterVm,
  entry : String,
  args : ArrayView[Int32],
  host~ : &HostEnv = DefaultHostEnv::new(),
) -> Int32 raise VmError {
  let i64_args : Array[Int64] = Array(capacity=args.length())
  for a in args {
    i64_args.push(a.to_int64())
  }
  self.call_i64(entry, i64_args[:], host~).to_int()
}

///|
/// DAP-compatible single-step breakpoint debugger over a compiled IR function.
struct DebugSession {
  cf : CompiledFunc
  regs : Array[Int64]
  mut pc : Int32
  mut finished : Bool
  breakpoints : Map[Int32, Bool]
}

///|
pub fn DebugSession::new(
  vm : RegisterVm,
  entry : String,
  args : ArrayView[Int64],
) -> DebugSession raise VmError {
  let cf = match vm.funcs.get(entry) {
    Some(f) => f
    None => raise VmError::UnknownFunction(entry)
  }
  let regs : Array[Int64] = Array::make(cf.num_regs, 0L)
  for i = 0; i < cf.param_regs.length(); i = i + 1 {
    regs[cf.param_regs[i]] = if i < args.length() { args[i] } else { 0L }
  }
  { cf, regs, pc: 0, finished: false, breakpoints: Map([]), }
}

///|
pub fn DebugSession::add_breakpoint(self : DebugSession, pc : Int32) -> Unit {
  self.breakpoints[pc] = true
}

///|
pub fn DebugSession::pc(self : DebugSession) -> Int32 {
  self.pc
}

///|
pub fn DebugSession::is_finished(self : DebugSession) -> Bool {
  self.finished
}

///|
pub fn DebugSession::reg(self : DebugSession, r : Int32) -> Int64 {
  if r >= 0 && r < self.regs.length() {
    self.regs[r]
  } else {
    0L
  }
}

///|
pub fn DebugSession::step(self : DebugSession) -> Bool {
  if self.finished || self.pc < 0 || self.pc >= self.cf.code.length() {
    self.finished = true
    return false
  }
  match self.cf.code[self.pc] {
    Nop => self.pc += 1
    LoadConst(dst~, val~) => {
      self.regs[dst] = val
      self.pc += 1
    }
    Add(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] + self.regs[b]
      self.pc += 1
    }
    Sub(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] - self.regs[b]
      self.pc += 1
    }
    Mul(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] * self.regs[b]
      self.pc += 1
    }
    Div(dst~, a~, b~) => {
      self.regs[dst] = if self.regs[b] == 0L {
        0L
      } else {
        self.regs[a] / self.regs[b]
      }
      self.pc += 1
    }
    BitAnd(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] & self.regs[b]
      self.pc += 1
    }
    BitOr(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] | self.regs[b]
      self.pc += 1
    }
    BitXor(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] ^ self.regs[b]
      self.pc += 1
    }
    Shl(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] << (self.regs[b].to_int() & 63)
      self.pc += 1
    }
    Shr(dst~, a~, b~) => {
      self.regs[dst] = self.regs[a] >> (self.regs[b].to_int() & 63)
      self.pc += 1
    }
    CmpLt(dst~, a~, b~) => {
      self.regs[dst] = if self.regs[a] < self.regs[b] { 1L } else { 0L }
      self.pc += 1
    }
    CmpEq(dst~, a~, b~) => {
      self.regs[dst] = if self.regs[a] == self.regs[b] { 1L } else { 0L }
      self.pc += 1
    }
    CmpLe(dst~, a~, b~) => {
      self.regs[dst] = if self.regs[a] <= self.regs[b] { 1L } else { 0L }
      self.pc += 1
    }
    CmpGt(dst~, a~, b~) => {
      self.regs[dst] = if self.regs[a] > self.regs[b] { 1L } else { 0L }
      self.pc += 1
    }
    CmpNe(dst~, a~, b~) => {
      self.regs[dst] = if self.regs[a] != self.regs[b] { 1L } else { 0L }
      self.pc += 1
    }
    Select(dst~, cond~, a~, b~) => {
      self.regs[dst] = if self.regs[cond] != 0L {
        self.regs[a]
      } else {
        self.regs[b]
      }
      self.pc += 1
    }
    Jump(pc=target, moves~) => {
      let tmp_vals : Array[Int64] = Array(capacity=moves.length())
      for m in moves {
        tmp_vals.push(self.regs[m.1])
      }
      for i = 0; i < moves.length(); i = i + 1 {
        self.regs[moves[i].0] = tmp_vals[i]
      }
      self.pc = target
    }
    JumpIf(cond~, t_pc~, t_moves~, f_pc~, f_moves~) => {
      let take_t = self.regs[cond] != 0L
      let moves = if take_t { t_moves } else { f_moves }
      let tmp_vals : Array[Int64] = Array(capacity=moves.length())
      for m in moves {
        tmp_vals.push(self.regs[m.1])
      }
      for i = 0; i < moves.length(); i = i + 1 {
        self.regs[moves[i].0] = tmp_vals[i]
      }
      self.pc = if take_t { t_pc } else { f_pc }
    }
    Ret(_) => {
      self.finished = true
      return false
    }
    _ => self.pc += 1
  }
  true
}

///|
pub fn DebugSession::continue_run(self : DebugSession) -> Int32 {
  let mut steps = 0
  while !self.finished {
    if steps > 0 && self.breakpoints.contains(self.pc) {
      break
    }
    if !self.step() {
      break
    }
    steps += 1
  }
  steps
}
