// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Embeddable deterministic 64-bit register VM executing `@ir.Module`.
struct RegisterVm {
  funcs : Map[String, CompiledFunc]
  config : VmConfig
  mem : Array[Int64]
  shadow_stack : Array[ShadowFrame]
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
    shadow_stack: [],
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
pub fn RegisterVm::gc_roots(self : RegisterVm) -> Array[ShadowFrame] {
  self.shadow_stack.copy()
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
    let v4 = fn(id : Int32) -> FixedArray[Int32] {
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
      let op = cf.code[pc]
      if exec_scalar_alu(op, regs) {
        pc += 1
        continue
      }
      match op {
        Nop => pc += 1
        LoadConst(dst~, val~) => {
          regs[dst] = val
          pc += 1
        }
        Cast(dst~, src~) => {
          regs[dst] = regs[src]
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
          vecs[dst] = exec_vec_bin(kind, v4(a), v4(b))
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
          let cargs = args.map(a => regs[a])
          regs[dst] = if self.funcs.contains(callee) {
            self.exec_func(callee, cargs[:], host)
          } else {
            host.call_host(callee, cargs[:])
          }
          pc += 1
        }
        Invoke(dst~, callee~, args~, normal_pc~, unwind_pc~) => {
          let cargs = args.map(a => regs[a])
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
          let next_args = args.map(a => regs[a])
          if self.funcs.contains(callee) {
            let next_cf = self.funcs[callee]
            let next_regs = Array::make(next_cf.num_regs, 0L)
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
          let tmp = moves.map(m => regs[m.1])
          for i = 0; i < moves.length(); i = i + 1 {
            regs[moves[i].0] = tmp[i]
          }
          pc = target
        }
        JumpIf(cond~, t_pc~, t_moves~, f_pc~, f_moves~) => {
          let take_t = regs[cond] != 0L
          let moves = if take_t { t_moves } else { f_moves }
          let tmp = moves.map(m => regs[m.1])
          for i = 0; i < moves.length(); i = i + 1 {
            regs[moves[i].0] = tmp[i]
          }
          pc = if take_t { t_pc } else { f_pc }
        }
        Switch(val~, cases~, default_pc~) => {
          let v = regs[val].to_int()
          let mut target = default_pc
          for c in cases {
            if c.0 == v {
              target = c.1
              break
            }
          }
          pc = target
        }
        Ret(src=Some(src)) => return regs[src]
        Ret(src=None) => return 0L
        _ => pc += 1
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
  let regs = Array::make(cf.num_regs, 0L)
  for i = 0; i < cf.param_regs.length(); i = i + 1 {
    regs[cf.param_regs[i]] = if i < args.length() { args[i] } else { 0L }
  }
  self.shadow_stack.push({ func: entry, root_slots: cf.param_regs.copy(), })
  let res = self.exec_loop(entry, regs, 0, host)
  let _ = self.shadow_stack.pop()
  res
}

///|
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
  let regs = Array::make(cf.num_regs, 0L)
  for kv in locals {
    if kv.0 >= 0 && kv.0 < regs.length() {
      regs[kv.0] = kv.1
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
  self.call_i64(entry, args.map(a => a.to_int64())[:], host~).to_int()
}
