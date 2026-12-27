// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
pub fn Type::byte_size(self : Type) -> Int32 {
  match self {
    I32 | F32 => 4
    I64 | F64 | Ptr => 8
    V128 => 16
    Struct(fields) => {
      let mut sum = 0
      for f in fields {
        sum += f.byte_size()
      }
      sum
    }
    Void => 0
  }
}

///|
pub type ValueId = Int32

///|
pub type BlockId = Int32

///|
/// Explicit MemorySSA version token identifying a memory state snapshot.
#derive(Eq, @debug.Debug)
pub(all) struct MemToken {
  version : Int32
  block : BlockId
}

///|
pub fn MemToken::new(version : Int32, block : BlockId) -> MemToken {
  { version, block, }
}

///|
/// Open cast/conversion kinds between scalar and pointer types.
#derive(Eq, @debug.Debug)
pub(all) enum CastKind {
  SExt
  ZExt
  Trunc
  SiToFp
  UiToFp
  FpToSi
  FpToUi
  FpExt
  FpTrunc
  Bitcast
  PtrToInt
  IntToPtr
}

///|
/// Atomic read-modify-write operation kinds.
#derive(Eq, @debug.Debug)
pub(all) enum AtomicOp {
  Add
  Sub
  And
  Or
  Xor
  Xchg
}

///|
/// Open dialect operation extension contract (MLIR-style custom op escape hatch).
pub(open) trait DialectOp {
  fn dialect_name(Self) -> String
  fn op_name(Self) -> String
  fn result_type(Self) -> Type
  fn verify_args(Self, ArrayView[Type]) -> Bool
  fn lower_to_ir(Self, Function, BlockId, ArrayView[ValueId]) -> ValueId
}

///|
/// Registry mapping `"dialect.op"` keys to open `DialectOp` implementations.
pub struct DialectRegistry {
  ops : Map[String, &DialectOp]
}

///|
pub fn DialectRegistry::new() -> DialectRegistry {
  { ops: Map([]), }
}

///|
pub fn DialectRegistry::register(
  self : DialectRegistry,
  op : &DialectOp,
) -> Unit {
  let key = op.dialect_name() + "." + op.op_name()
  self.ops[key] = op
}

///|
pub fn DialectRegistry::lookup(
  self : DialectRegistry,
  dialect : String,
  op : String,
) -> &DialectOp? {
  self.ops.get(dialect + "." + op)
}
