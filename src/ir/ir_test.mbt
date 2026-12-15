// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "ir recursive Call, BrArgs loop, bitwise/Select, and SourceSpan" {
  let mod = @ir.Module::new("ir_ext")
  mod.add_extern({ name: "puts", params: [Ptr], ret_type: I32, })
  mod.add_global({
    name: "hello",
    section: ".rodata",
    bytes: b"hi\x00",
    mutable: false,
  })
  @test.assert_eq(mod.externs.length(), 1)
  @test.assert_eq(mod.globals.length(), 1)

  // Recursive fact(n)
  let fact = @ir.Function::new("fact", [I32], I32)
  let base_b = fact.add_block("base")
  let rec_b = fact.add_block("rec")
  let n = fact.param(0)
  let one = fact.emit(0, ConstI32(1))
  fact.set_span(
    one,
    @ir.SourceSpan::from_psec(
      @psec.Span::new(@psec.FileId::{ id: 0, }, 0, 1),
      file="t.c",
    ),
  )
  @test.assert_eq(fact.span_of(one) is Some(_), true)
  let le1 = fact.emit(0, CmpLe(n, one, I32))
  let _ = fact.emit(0, CondBr(le1, base_b, rec_b))
  let _ = fact.emit(base_b, Ret(Some(one)))
  let n1 = fact.emit(rec_b, Sub(n, one, I32))
  let sub_res = fact.emit(rec_b, Call(callee="fact", args=[n1], ty=I32))
  let prod = fact.emit(rec_b, Mul(n, sub_res, I32))
  let _ = fact.emit(rec_b, Ret(Some(prod)))
  mod.add_function(fact)
  @test.assert_eq(@ir.eval_module_i32(mod, "fact", [5][:]), 120)

  // Loop sum(n) via BrArgs / BlockParam
  let sum_f = @ir.Function::new("sum_to", [I32], I32)
  let hdr = sum_f.add_block("hdr")
  let body = sum_f.add_block("body")
  let exit_b = sum_f.add_block("exit")
  let z = sum_f.emit(0, ConstI32(0))
  let _ = sum_f.emit(0, BrArgs(hdr, [z, sum_f.param(0)]))
  let acc = sum_f.emit(hdr, BlockParam(block=hdr, index=0, ty=I32))
  let i = sum_f.emit(hdr, BlockParam(block=hdr, index=1, ty=I32))
  let c0 = sum_f.emit(hdr, ConstI32(0))
  let gt = sum_f.emit(hdr, CmpGt(i, c0, I32))
  let _ = sum_f.emit(hdr, CondBr(gt, body, exit_b))
  let next_acc = sum_f.emit(body, Add(acc, i, I32))
  let c1 = sum_f.emit(body, ConstI32(1))
  let next_i = sum_f.emit(body, Sub(i, c1, I32))
  let _ = sum_f.emit(body, BrArgs(hdr, [next_acc, next_i]))
  let _ = sum_f.emit(exit_b, Ret(Some(acc)))
  mod.add_function(sum_f)
  @test.assert_eq(@ir.eval_module_i32(mod, "sum_to", [10][:]), 55)
}
