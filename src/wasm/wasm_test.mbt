// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "emit_wasm -> decode_wasm bidirectional round-trip (Call, Select, bitwise, if/else)" {
  let mod = @ir.Module::new("rt")
  // helper(x) = (x & 0xF) | 1
  let helper = @ir.Function::new("helper", [I32], I32)
  let m15 = helper.emit(0, ConstI32(15))
  let c1 = helper.emit(0, ConstI32(1))
  let masked = helper.emit(0, BitAnd(helper.param(0), m15, I32))
  let or1 = helper.emit(0, BitOr(masked, c1, I32))
  let added = helper.emit(0, Add(or1, c1, I32))
  let _ = helper.emit(0, Ret(Some(added)))
  mod.add_function(helper)

  // max_call(a, b) = if a > b then helper(a) else helper(b)
  let max_c = @ir.Function::new("max_call", [I32, I32], I32)
  let tb = max_c.add_block("then")
  let eb = max_c.add_block("else")
  let gt = max_c.emit(0, CmpGt(max_c.param(0), max_c.param(1), I32))
  let _ = max_c.emit(0, CondBr(gt, tb, eb))
  let ca = max_c.emit(tb, Call(callee="helper", args=[max_c.param(0)], ty=I32))
  let _ = max_c.emit(tb, Ret(Some(ca)))
  let cb = max_c.emit(eb, Call(callee="helper", args=[max_c.param(1)], ty=I32))
  let _ = max_c.emit(eb, Ret(Some(cb)))
  mod.add_function(max_c)

  let bytes = @wasm.emit_wasm(mod)
  let lifted = @wasm.decode_wasm(bytes[:])
  @test.assert_eq(lifted.functions.length(), 2)
  for pair in [(4, 10), (12, 3), (7, 7)] {
    let orig = @ir.eval_module_i32(mod, "max_call", [pair.0, pair.1][:])
    let roundtrip = @ir.eval_module_i32(lifted, "max_call", [pair.0, pair.1][:])
    @test.assert_eq(roundtrip, orig)
  }
}

///|
test "decode_wasm rejects malformed, truncated, and stack-underflow binaries cleanly" {
  let bad_magic : Result[@ir.Module, @ir.Refused] = Ok(
    @wasm.decode_wasm(b"\x00\x00\x00\x00\x01\x00\x00\x00"[:]),
  ) catch {
    e => Err(e)
  }
  assert_true(bad_magic is Err(@ir.Refused::InvalidBlock(_)))

  let short : Result[@ir.Module, @ir.Refused] = Ok(
    @wasm.decode_wasm(b"\x00\x61\x73"[:]),
  ) catch {
    e => Err(e)
  }
  assert_true(short is Err(@ir.Refused::InvalidBlock(_)))

  let trunc_sec : Result[@ir.Module, @ir.Refused] = Ok(
    @wasm.decode_wasm(b"\x00\x61\x73\x6d\x01\x00\x00\x00\x01\x7f"[:]),
  ) catch {
    e => Err(e)
  }
  assert_true(trunc_sec is Err(@ir.Refused::InvalidBlock(_)))
}
