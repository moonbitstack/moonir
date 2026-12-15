// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// `inkwell`-inspired lifetime-scoped LLVM Context.
pub struct LlvmContext {
  priv mut next_mod_id : Int32
}

///|
pub fn LlvmContext::create() -> LlvmContext {
  { next_mod_id: 1, }
}

///|
pub fn LlvmContext::module_count(self : LlvmContext) -> Int32 {
  self.next_mod_id - 1
}

///|
/// Typed LLVM Module backed by `@ir.Module` and verified LLVM IR `.ll` emission.
pub struct LlvmModule {
  priv ir_mod : @ir.Module
}

///|
pub fn LlvmContext::create_module(
  self : LlvmContext,
  name : String,
) -> LlvmModule {
  self.next_mod_id += 1
  { ir_mod: @ir.Module::new(name), }
}

///|
pub fn LlvmContext::from_moonir(
  self : LlvmContext,
  mod : @ir.Module,
) -> LlvmModule {
  let _ = self
  { ir_mod: mod, }
}

///|
pub fn LlvmModule::add_function(
  self : LlvmModule,
  name : String,
  params : Array[@ir.Type],
  ret_type : @ir.Type,
) -> @ir.Function {
  let f = @ir.Function::new(name, params, ret_type)
  self.ir_mod.add_function(f)
  f
}

///|
pub fn LlvmModule::verify(self : LlvmModule) -> Bool {
  for f in self.ir_mod.functions {
    @ir.verify_function(f) catch {
      _ => return false
    }
  }
  true
}

///|
pub fn LlvmModule::print_to_string(self : LlvmModule) -> String {
  @ll.emit_llvm_ir(self.ir_mod)
}

///|
/// Typed IRBuilder mirroring `inkwell::builder::Builder`.
pub struct LlvmBuilder {
  priv func : @ir.Function
  priv mut block : @ir.BlockId
}

///|
pub fn LlvmContext::create_builder(
  _self : LlvmContext,
  func : @ir.Function,
  block~ : @ir.BlockId = 0,
) -> LlvmBuilder {
  { func, block, }
}

///|
pub fn LlvmBuilder::position_at_end(
  self : LlvmBuilder,
  block : @ir.BlockId,
) -> Unit {
  self.block = block
}

///|
pub fn LlvmBuilder::build_const_i32(
  self : LlvmBuilder,
  v : Int32,
) -> @ir.ValueId {
  self.func.emit(self.block, ConstI32(v))
}

///|
pub fn LlvmBuilder::build_int_add(
  self : LlvmBuilder,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
) -> @ir.ValueId {
  self.func.emit(self.block, Add(lhs, rhs, I32))
}

///|
pub fn LlvmBuilder::build_int_sub(
  self : LlvmBuilder,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
) -> @ir.ValueId {
  self.func.emit(self.block, Sub(lhs, rhs, I32))
}

///|
pub fn LlvmBuilder::build_int_mul(
  self : LlvmBuilder,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
) -> @ir.ValueId {
  self.func.emit(self.block, Mul(lhs, rhs, I32))
}

///|
pub fn LlvmBuilder::build_int_sdiv(
  self : LlvmBuilder,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
) -> @ir.ValueId {
  self.func.emit(self.block, Div(lhs, rhs, I32))
}

///|
pub fn LlvmBuilder::build_icmp_lt(
  self : LlvmBuilder,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
) -> @ir.ValueId {
  self.func.emit(self.block, CmpLt(lhs, rhs, I32))
}

///|
pub fn LlvmBuilder::build_icmp_eq(
  self : LlvmBuilder,
  lhs : @ir.ValueId,
  rhs : @ir.ValueId,
) -> @ir.ValueId {
  self.func.emit(self.block, CmpEq(lhs, rhs, I32))
}

///|
pub fn LlvmBuilder::build_ret(
  self : LlvmBuilder,
  val : @ir.ValueId?,
) -> @ir.ValueId {
  self.func.emit(self.block, Ret(val))
}
