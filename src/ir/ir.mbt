///|
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  InvalidBlock(String)
  MissingTerminator(String)
  InvalidOperand(String)
  TypeMismatch(String)
  DominanceViolation(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    InvalidBlock(m) => logger.write_string("Refused::InvalidBlock(\{m})")
    MissingTerminator(m) =>
      logger.write_string("Refused::MissingTerminator(\{m})")
    InvalidOperand(m) => logger.write_string("Refused::InvalidOperand(\{m})")
    TypeMismatch(m) => logger.write_string("Refused::TypeMismatch(\{m})")
    DominanceViolation(m) =>
      logger.write_string("Refused::DominanceViolation(\{m})")
  }
}

///|
/// Unified source location spine bridging `@moonpsec.Span` into `moonir`.
#derive(Eq, @debug.Debug)
pub(all) struct SourceSpan {
  file : String
  start : Int32
  end : Int32
}

///|
pub fn SourceSpan::new(file : String, start : Int32, end : Int32) -> SourceSpan {
  { file, start, end, }
}

///|
pub fn SourceSpan::from_psec(
  span : @psec.Span,
  file~ : String = "",
) -> SourceSpan {
  { file, start: span.start, end: span.end, }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum Type {
  I32
  I64
  F32
  F64
  Ptr
  V128
  Struct(Array[Type])
  Void
}

///|
pub type ValueId = Int32

///|
pub type BlockId = Int32

///|
#derive(Eq, @debug.Debug)
pub(all) enum Inst {
  Param(index~ : Int32, ty~ : Type)
  ConstI32(Int32)
  ConstI64(Int64)
  ConstF64(Double)
  Add(ValueId, ValueId, Type)
  Sub(ValueId, ValueId, Type)
  Mul(ValueId, ValueId, Type)
  Div(ValueId, ValueId, Type)
  BitAnd(ValueId, ValueId, Type)
  BitOr(ValueId, ValueId, Type)
  BitXor(ValueId, ValueId, Type)
  Shl(ValueId, ValueId, Type)
  Shr(ValueId, ValueId, Type)
  CmpLt(ValueId, ValueId, Type)
  CmpEq(ValueId, ValueId, Type)
  CmpLe(ValueId, ValueId, Type)
  CmpGt(ValueId, ValueId, Type)
  CmpNe(ValueId, ValueId, Type)
  Select(ValueId, ValueId, ValueId, Type)
  BlockParam(block~ : BlockId, index~ : Int32, ty~ : Type)
  Call(callee~ : String, args~ : Array[ValueId], ty~ : Type)
  TailCall(callee~ : String, args~ : Array[ValueId], ty~ : Type)
  Invoke(
    callee~ : String,
    args~ : Array[ValueId],
    normal~ : BlockId,
    unwind~ : BlockId,
    ty~ : Type,
  )
  LandingPad(ty~ : Type)
  VecPack4(ValueId, ValueId, ValueId, ValueId)
  VecLane(ValueId, Int32)
  GlobalAddr(name~ : String)
  Alloca(Type)
  Load(ValueId, Type)
  Store(ValueId, ValueId)
  Br(BlockId)
  BrArgs(BlockId, Array[ValueId])
  CondBr(ValueId, BlockId, BlockId)
  CondBrArgs(ValueId, BlockId, Array[ValueId], BlockId, Array[ValueId])
  Ret(ValueId?)
}

///|
pub fn Inst::result_type(self : Inst) -> Type {
  match self {
    Param(ty~, ..) | BlockParam(ty~, ..) => ty
    ConstI32(_) => I32
    ConstI64(_) => I64
    ConstF64(_) => F64
    Add(_, _, ty)
    | Sub(_, _, ty)
    | Mul(_, _, ty)
    | Div(_, _, ty)
    | BitAnd(_, _, ty)
    | BitOr(_, _, ty)
    | BitXor(_, _, ty)
    | Shl(_, _, ty)
    | Shr(_, _, ty)
    | Select(_, _, _, ty) => ty
    CmpLt(_, _, _)
    | CmpEq(_, _, _)
    | CmpLe(_, _, _)
    | CmpGt(_, _, _)
    | CmpNe(_, _, _) => I32
    Call(ty~, ..) | TailCall(ty~, ..) | Invoke(ty~, ..) | LandingPad(ty~) => ty
    VecPack4(_, _, _, _) => V128
    VecLane(_, _) => I32
    Alloca(_) | GlobalAddr(..) => Ptr
    Load(_, ty) => ty
    Store(_, _)
    | Br(_)
    | BrArgs(_, _)
    | CondBr(_, _, _)
    | CondBrArgs(_, _, _, _, _)
    | Ret(_) => Void
  }
}

///|
pub fn Inst::is_terminator(self : Inst) -> Bool {
  match self {
    Br(_)
    | BrArgs(_, _)
    | CondBr(_, _, _)
    | CondBrArgs(_, _, _, _, _)
    | TailCall(..)
    | Invoke(..)
    | Ret(_) => true
    _ => false
  }
}

///|
pub fn Inst::operands(self : Inst) -> Array[ValueId] {
  match self {
    Add(a, b, _)
    | Sub(a, b, _)
    | Mul(a, b, _)
    | Div(a, b, _)
    | BitAnd(a, b, _)
    | BitOr(a, b, _)
    | BitXor(a, b, _)
    | Shl(a, b, _)
    | Shr(a, b, _)
    | CmpLt(a, b, _)
    | CmpEq(a, b, _)
    | CmpLe(a, b, _)
    | CmpGt(a, b, _)
    | CmpNe(a, b, _)
    | Store(a, b) => [a, b]
    Select(c, a, b, _) => [c, a, b]
    Call(args~, ..) | TailCall(args~, ..) | Invoke(args~, ..) => args.copy()
    VecPack4(a, b, c, d) => [a, b, c, d]
    VecLane(v, _) => [v]
    BrArgs(_, args) => args.copy()
    CondBrArgs(c, _, a1, _, a2) => {
      let out : Array[ValueId] = [c]
      for x in a1 {
        out.push(x)
      }
      for x in a2 {
        out.push(x)
      }
      out
    }
    Load(a, _) | CondBr(a, _, _) => [a]
    Ret(Some(a)) => [a]
    _ => []
  }
}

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
/// Verify SSA well-formedness: block terminators, defined-before-use dominance, and operand types.
pub fn verify_function(func : Function) -> Unit raise Refused {
  if func.blocks.length() == 0 {
    raise Refused::InvalidBlock("function \{func.name} has no blocks")
  }
  let def_block : Map[ValueId, (BlockId, Int32)] = Map([])
  for pid in func.param_values {
    def_block[pid] = (0, -1)
  }
  let n_blocks = func.blocks.length()
  for b = 0; b < n_blocks; b = b + 1 {
    let blk = func.blocks[b]
    if blk.insts.length() == 0 {
      raise Refused::MissingTerminator("block \{blk.name} is empty")
    }
    for i = 0; i < blk.insts.length(); i = i + 1 {
      let vid = blk.insts[i]
      if vid < 0 || vid >= func.arena.length() {
        raise Refused::InvalidOperand("invalid value id \{vid}")
      }
      def_block[vid] = (b, i)
      let inst = func.inst_at(vid)
      let is_last = i == blk.insts.length() - 1
      if is_last && !inst.is_terminator() {
        raise Refused::MissingTerminator("block \{blk.name} lacks terminator")
      }
      if !is_last && inst.is_terminator() {
        raise Refused::InvalidBlock("terminator in middle of block \{blk.name}")
      }
      match inst {
        Br(t) | BrArgs(t, _) =>
          if t < 0 || t >= n_blocks {
            raise Refused::InvalidBlock("branch target \{t} out of bounds")
          }
        CondBr(_, t1, t2) | CondBrArgs(_, t1, _, t2, _) =>
          if t1 < 0 || t1 >= n_blocks || t2 < 0 || t2 >= n_blocks {
            raise Refused::InvalidBlock("cond branch target out of bounds")
          }
        Invoke(normal~, unwind~, ..) =>
          if normal < 0 ||
            normal >= n_blocks ||
            unwind < 0 ||
            unwind >= n_blocks {
            raise Refused::InvalidBlock("invoke target out of bounds")
          }
        _ => ()
      }
    }
  }
  for b = 0; b < n_blocks; b = b + 1 {
    let blk = func.blocks[b]
    for i = 0; i < blk.insts.length(); i = i + 1 {
      let vid = blk.insts[i]
      let inst = func.inst_at(vid)
      for op in inst.operands() {
        match def_block.get(op) {
          Some((db, di)) =>
            if db == b && di >= i {
              raise Refused::DominanceViolation(
                "value v\{op} used before definition in block \{b}",
              )
            }
          None => raise Refused::InvalidOperand("undefined value v\{op}")
        }
      }
      match inst {
        Add(a, b_op, ty)
        | Sub(a, b_op, ty)
        | Mul(a, b_op, ty)
        | Div(a, b_op, ty) => {
          let ta = func.inst_at(a).result_type()
          let tb = func.inst_at(b_op).result_type()
          if ta != ty || tb != ty {
            raise Refused::TypeMismatch("arithmetic operand type mismatch")
          }
        }
        VecPack4(a, b_op, c, d) =>
          for x in [a, b_op, c, d] {
            if func.inst_at(x).result_type() != Type::I32 {
              raise Refused::TypeMismatch("vec_pack4 expects i32 lanes")
            }
          }
        VecLane(v, lane) => {
          if func.inst_at(v).result_type() != Type::V128 {
            raise Refused::TypeMismatch("vec_lane expects v128 operand")
          }
          if lane < 0 || lane >= 4 {
            raise Refused::InvalidOperand("vec_lane index out of range 0..3")
          }
        }
        Ret(Some(v)) => {
          let tv = func.inst_at(v).result_type()
          if tv != func.ret_type {
            raise Refused::TypeMismatch("return type mismatch")
          }
        }
        Ret(None) =>
          if func.ret_type != Type::Void {
            raise Refused::TypeMismatch("void return in non-void function")
          }
        _ => ()
      }
    }
  }
}

///|
/// Portable SSA interpreter for i32 functions (reference execution baseline).
pub fn eval_i32(
  func : Function,
  args : ArrayView[Int32],
) -> Int32 raise Refused {
  verify_function(func)
  let vals : Map[ValueId, Int32] = Map([])
  let vecs : Map[ValueId, FixedArray[Int32]] = Map([])
  let mem : Array[Int32] = []
  fn v4(id : ValueId) -> FixedArray[Int32] {
    vecs.get(id).unwrap_or([0, 0, 0, 0])
  }
  for i = 0; i < func.param_values.length(); i = i + 1 {
    vals[func.param_values[i]] = if i < args.length() { args[i] } else { 0 }
  }
  let mut cur_blk : BlockId = 0
  let mut steps = 0
  while steps < 10000 {
    steps = steps + 1
    let blk = func.blocks[cur_blk]
    for vid in blk.insts {
      match func.inst_at(vid) {
        ConstI32(c) => vals[vid] = c
        VecPack4(a, b, c, d) =>
          vecs[vid] = [
            vals.get(a).unwrap_or(0),
            vals.get(b).unwrap_or(0),
            vals.get(c).unwrap_or(0),
            vals.get(d).unwrap_or(0),
          ]
        VecLane(v, lane) => vals[vid] = v4(v)[lane & 3]
        Add(a, b, V128) => {
          let va = v4(a)
          let vb = v4(b)
          vecs[vid] = [
            va[0] + vb[0],
            va[1] + vb[1],
            va[2] + vb[2],
            va[3] + vb[3],
          ]
        }
        Sub(a, b, V128) => {
          let va = v4(a)
          let vb = v4(b)
          vecs[vid] = [
            va[0] - vb[0],
            va[1] - vb[1],
            va[2] - vb[2],
            va[3] - vb[3],
          ]
        }
        Mul(a, b, V128) => {
          let va = v4(a)
          let vb = v4(b)
          vecs[vid] = [
            va[0] * vb[0],
            va[1] * vb[1],
            va[2] * vb[2],
            va[3] * vb[3],
          ]
        }
        BitAnd(a, b, V128) => {
          let va = v4(a)
          let vb = v4(b)
          vecs[vid] = [
            va[0] & vb[0],
            va[1] & vb[1],
            va[2] & vb[2],
            va[3] & vb[3],
          ]
        }
        BitOr(a, b, V128) => {
          let va = v4(a)
          let vb = v4(b)
          vecs[vid] = [
            va[0] | vb[0],
            va[1] | vb[1],
            va[2] | vb[2],
            va[3] | vb[3],
          ]
        }
        BitXor(a, b, V128) => {
          let va = v4(a)
          let vb = v4(b)
          vecs[vid] = [
            va[0] ^ vb[0],
            va[1] ^ vb[1],
            va[2] ^ vb[2],
            va[3] ^ vb[3],
          ]
        }
        Add(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) + vals.get(b).unwrap_or(0)
        Sub(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) - vals.get(b).unwrap_or(0)
        Mul(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) * vals.get(b).unwrap_or(0)
        Div(a, b, _) => {
          let denom = vals.get(b).unwrap_or(1)
          vals[vid] = if denom == 0 {
            0
          } else {
            vals.get(a).unwrap_or(0) / denom
          }
        }
        CmpLt(a, b, _) =>
          vals[vid] = if vals.get(a).unwrap_or(0) < vals.get(b).unwrap_or(0) {
            1
          } else {
            0
          }
        CmpEq(a, b, _) =>
          vals[vid] = if vals.get(a).unwrap_or(0) == vals.get(b).unwrap_or(0) {
            1
          } else {
            0
          }
        CmpLe(a, b, _) =>
          vals[vid] = if vals.get(a).unwrap_or(0) <= vals.get(b).unwrap_or(0) {
            1
          } else {
            0
          }
        CmpGt(a, b, _) =>
          vals[vid] = if vals.get(a).unwrap_or(0) > vals.get(b).unwrap_or(0) {
            1
          } else {
            0
          }
        CmpNe(a, b, _) =>
          vals[vid] = if vals.get(a).unwrap_or(0) != vals.get(b).unwrap_or(0) {
            1
          } else {
            0
          }
        BitAnd(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) & vals.get(b).unwrap_or(0)
        BitOr(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) | vals.get(b).unwrap_or(0)
        BitXor(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) ^ vals.get(b).unwrap_or(0)
        Shl(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) <<
            (vals.get(b).unwrap_or(0) & 31)
        Shr(a, b, _) =>
          vals[vid] = vals.get(a).unwrap_or(0) >>
            (vals.get(b).unwrap_or(0) & 31)
        Select(c, a, b, _) =>
          vals[vid] = if vals.get(c).unwrap_or(0) != 0 {
            vals.get(a).unwrap_or(0)
          } else {
            vals.get(b).unwrap_or(0)
          }
        Alloca(_) => {
          let addr = mem.length()
          mem.push(0)
          vals[vid] = addr
        }
        Load(ptr, _) => {
          let addr = vals.get(ptr).unwrap_or(0)
          vals[vid] = if addr >= 0 && addr < mem.length() {
            mem[addr]
          } else {
            0
          }
        }
        Store(ptr, v) => {
          let addr = vals.get(ptr).unwrap_or(0)
          if addr >= 0 && addr < mem.length() {
            mem[addr] = vals.get(v).unwrap_or(0)
          }
        }
        Br(t) => {
          cur_blk = t
          break
        }
        CondBr(cond, t1, t2) => {
          cur_blk = if vals.get(cond).unwrap_or(0) != 0 { t1 } else { t2 }
          break
        }
        Ret(Some(v)) => return vals.get(v).unwrap_or(0)
        Ret(None) => return 0
        _ => ()
      }
    }
  }
  0
}
