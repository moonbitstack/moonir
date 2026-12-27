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
/// Polymorphic inline cache entry for dynamic dispatch fast paths.
#derive(Eq, @debug.Debug)
pub(all) struct InlineCache {
  mut shape_tag : Int32
  mut target_pc : Int32
  mut hits : Int32
  mut misses : Int32
}

///|
pub fn InlineCache::new() -> InlineCache {
  { shape_tag: -1, target_pc: -1, hits: 0, misses: 0, }
}

///|
pub fn InlineCache::probe(self : InlineCache, tag : Int32) -> Int32? {
  if self.shape_tag == tag && self.target_pc >= 0 {
    self.hits += 1
    Some(self.target_pc)
  } else {
    self.misses += 1
    None
  }
}

///|
pub fn InlineCache::update(
  self : InlineCache,
  tag : Int32,
  target_pc : Int32,
) -> Unit {
  self.shape_tag = tag
  self.target_pc = target_pc
}

///|
/// Precise GC shadow-stack root frame enumerated at VM safepoints.
#derive(Eq, @debug.Debug)
pub(all) struct ShadowFrame {
  func : String
  root_slots : Array[Int32]
}

///|
/// VM execution configuration resolved via `@moonknob`.
#derive(Eq, @debug.Debug)
pub(all) struct VmConfig {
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
pub fn VmConfig::default() -> VmConfig {
  VmConfig::new()
}

///|
#callsite(autofill(loc))
pub fn VmConfig::resolve(
  config~ : VmConfig = VmConfig::default(),
  fuel? : Int64,
  safepoint_interval? : Int32,
  mem_words? : Int32,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[VmConfig] = Ignore,
  loc~ : SourceLoc,
) -> VmConfig {
  let names : Array[String] = []
  let pick_i64 = fn(name : String, base_v : Int64, over : Int64?) -> Int64 {
    match over {
      Some(v) => {
        names.push(name)
        match wins {
          Extra => v
          Base => base_v
        }
      }
      None => base_v
    }
  }
  let pick_i32 = fn(name : String, base_v : Int32, over : Int32?) -> Int32 {
    match over {
      Some(v) => {
        names.push(name)
        match wins {
          Extra => v
          Base => base_v
        }
      }
      None => base_v
    }
  }
  let merged : VmConfig = {
    fuel: pick_i64("fuel", config.fuel, fuel),
    safepoint_interval: pick_i32(
      "safepoint_interval",
      config.safepoint_interval,
      safepoint_interval,
    ),
    mem_words: pick_i32("mem_words", config.mem_words, mem_words),
  }
  clash.settle(
    config,
    merged,
    names,
    "VmConfig::resolve: config and arguments",
    loc~,
  )
}
