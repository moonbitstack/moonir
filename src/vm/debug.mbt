// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
    Cast(dst~, src~) => {
      self.regs[dst] = self.regs[src]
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
      let tmp_vals : Array[Int64] = moves.map(m => self.regs[m.1])
      for i = 0; i < moves.length(); i = i + 1 {
        self.regs[moves[i].0] = tmp_vals[i]
      }
      self.pc = target
    }
    JumpIf(cond~, t_pc~, t_moves~, f_pc~, f_moves~) => {
      let take_t = self.regs[cond] != 0L
      let moves = if take_t { t_moves } else { f_moves }
      let tmp_vals : Array[Int64] = moves.map(m => self.regs[m.1])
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
