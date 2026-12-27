// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub struct BasicBlock {
  id : BlockId
  name : String
  insts : Array[ValueId]
}

///|
pub fn BasicBlock::new(id : BlockId, name : String) -> BasicBlock {
  { id, name, insts: [], }
}

///|
pub struct Function {
  name : String
  params : Array[Type]
  ret_type : Type
  arena : @seq.Arena[Inst]
  blocks : Array[BasicBlock]
  param_values : Array[ValueId]
  spans : Map[ValueId, SourceSpan]
}

///|
pub fn Function::new(
  name : String,
  params : Array[Type],
  ret_type : Type,
) -> Function {
  let arena = @seq.Arena::new()
  let param_values : Array[ValueId] = []
  for i = 0; i < params.length(); i = i + 1 {
    let id = arena.alloc(Inst::Param(index=i, ty=params[i]))
    param_values.push(id.index)
  }
  let entry = BasicBlock::new(0, "entry")
  {
    name,
    params,
    ret_type,
    arena,
    blocks: [entry],
    param_values,
    spans: Map([]),
  }
}

///|
pub fn Function::set_span(
  self : Function,
  vid : ValueId,
  span : SourceSpan,
) -> Unit {
  self.spans[vid] = span
}

///|
pub fn Function::span_of(self : Function, vid : ValueId) -> SourceSpan? {
  self.spans.get(vid)
}

///|
pub fn Function::add_block(self : Function, name : String) -> BlockId {
  let id : BlockId = self.blocks.length()
  self.blocks.push(BasicBlock::new(id, name))
  id
}

///|
pub fn Function::emit(self : Function, block : BlockId, inst : Inst) -> ValueId {
  let id = self.arena.alloc(inst)
  self.blocks[block].insts.push(id.index)
  id.index
}

///|
#alias("_[_]")
pub fn Function::inst_at(self : Function, id : ValueId) -> Inst {
  self.arena.at(@seq.ArenaId::{ index: id, })
}

///|
pub fn Function::param(self : Function, index : Int32) -> ValueId {
  self.param_values[index]
}

///|
pub(all) struct ExternFunc {
  name : String
  params : Array[Type]
  ret_type : Type
}

///|
pub(all) struct GlobalData {
  name : String
  section : String
  bytes : Bytes
  mutable : Bool
}

///|
pub struct Module {
  name : String
  functions : Array[Function]
  externs : Array[ExternFunc]
  globals : Array[GlobalData]
}

///|
pub fn Module::new(name : String) -> Module {
  { name, functions: [], externs: [], globals: [], }
}

///|
pub fn Module::add_function(self : Module, func : Function) -> Unit {
  self.functions.push(func)
}

///|
pub fn Module::add_extern(self : Module, ext : ExternFunc) -> Unit {
  self.externs.push(ext)
}

///|
pub fn Module::add_global(self : Module, g : GlobalData) -> Unit {
  self.globals.push(g)
}

///|
pub fn Module::find_function(self : Module, name : String) -> Function? {
  for f in self.functions {
    if f.name == name {
      return Some(f)
    }
  }
  None
}

///|
/// Computed MemorySSA overlay mapping memory instructions to versioned tokens.
pub(all) struct MemorySsa {
  entry_token : MemToken
  block_live_in : Array[MemToken]
  block_live_out : Array[MemToken]
  defs : Map[ValueId, (MemToken, MemToken)]
  uses : Map[ValueId, MemToken]
  phis : Map[BlockId, (MemToken, Array[MemToken])]
  version_count : Int32
}

///|
/// Construct explicit MemorySSA def-use-phi chains for `func`.
pub fn build_memory_ssa(func : Function) -> MemorySsa {
  let n = func.blocks.length()
  let entry_token = MemToken::new(0, 0)
  let block_live_in : Array[MemToken] = Array::make(n, entry_token)
  let block_live_out : Array[MemToken] = Array::make(n, entry_token)
  let preds : Array[Array[BlockId]] = Array::makei(n, fn(_) { [] })
  for b = 0; b < n; b = b + 1 {
    let blk = func.blocks[b]
    if !blk.insts.is_empty() {
      let last = func.inst_at(blk.insts[blk.insts.length() - 1])
      for t in last.term_targets() {
        if t >= 0 && t < n {
          preds[t].push(b)
        }
      }
    }
  }
  let defs : Map[ValueId, (MemToken, MemToken)] = Map([])
  let uses : Map[ValueId, MemToken] = Map([])
  let phis : Map[BlockId, (MemToken, Array[MemToken])] = Map([])
  let mut next_ver = 1
  for b = 0; b < n; b = b + 1 {
    let mut cur = if b == 0 {
      entry_token
    } else if preds[b].length() == 1 {
      block_live_out[preds[b][0]]
    } else if preds[b].length() > 1 {
      let inputs : Array[MemToken] = []
      for p in preds[b] {
        inputs.push(block_live_out[p])
      }
      let phi_tok = MemToken::new(next_ver, b)
      next_ver += 1
      phis[b] = (phi_tok, inputs)
      phi_tok
    } else {
      entry_token
    }
    block_live_in[b] = cur
    for vid in func.blocks[b].insts {
      match func.inst_at(vid) {
        Store(_, _)
        | AtomicStore(..)
        | AtomicRmw(..)
        | Call(..)
        | CallIndirect(..)
        | Invoke(..) => {
          let def_tok = MemToken::new(next_ver, b)
          next_ver += 1
          defs[vid] = (def_tok, cur)
          cur = def_tok
        }
        Load(_, _) | AtomicLoad(..) => uses[vid] = cur
        _ => ()
      }
    }
    block_live_out[b] = cur
  }
  {
    entry_token,
    block_live_in,
    block_live_out,
    defs,
    uses,
    phis,
    version_count: next_ver,
  }
}
