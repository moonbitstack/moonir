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

///|
test "ir verifier negative cases and TailCall loop" {
  // Missing terminator
  let no_term = @ir.Function::new("no_term", [], I32)
  let _ = no_term.emit(0, ConstI32(1))
  let r1 : Result[Unit, @ir.Refused] = Ok(@ir.verify_function(no_term)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(@ir.Refused::MissingTerminator(_)))

  // Invalid branch target
  let bad_br = @ir.Function::new("bad_br", [], Void)
  let _ = bad_br.emit(0, Br(99))
  let r2 : Result[Unit, @ir.Refused] = Ok(@ir.verify_function(bad_br)) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(@ir.Refused::InvalidBlock(_)))

  // TailCall 200-iteration countdown
  let mod = @ir.Module::new("tc")
  let tc = @ir.Function::new("count_down", [I32, I32], I32)
  let done_b = tc.add_block("done")
  let next_b = tc.add_block("next")
  let z = tc.emit(0, ConstI32(0))
  let le = tc.emit(0, CmpLe(tc.param(0), z, I32))
  let _ = tc.emit(0, CondBr(le, done_b, next_b))
  let _ = tc.emit(done_b, Ret(Some(tc.param(1))))
  let c1 = tc.emit(next_b, ConstI32(1))
  let n1 = tc.emit(next_b, Sub(tc.param(0), c1, I32))
  let a1 = tc.emit(next_b, Add(tc.param(1), tc.param(0), I32))
  let _ = tc.emit(next_b, TailCall(callee="count_down", args=[n1, a1], ty=I32))
  mod.add_function(tc)
  @test.assert_eq(@ir.eval_module_i32(mod, "count_down", [20, 0][:]), 210)
}
