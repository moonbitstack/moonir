// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn exec_vec_bin(
  kind : Int32,
  va : FixedArray[Int32],
  vb : FixedArray[Int32],
) -> FixedArray[Int32] {
  match kind {
    0 => [va[0] + vb[0], va[1] + vb[1], va[2] + vb[2], va[3] + vb[3]]
    1 => [va[0] - vb[0], va[1] - vb[1], va[2] - vb[2], va[3] - vb[3]]
    2 => [va[0] * vb[0], va[1] * vb[1], va[2] * vb[2], va[3] * vb[3]]
    3 => [va[0] & vb[0], va[1] & vb[1], va[2] & vb[2], va[3] & vb[3]]
    4 => [va[0] | vb[0], va[1] | vb[1], va[2] | vb[2], va[3] | vb[3]]
    _ => [va[0] ^ vb[0], va[1] ^ vb[1], va[2] ^ vb[2], va[3] ^ vb[3]]
  }
}

///|
fn exec_scalar_alu(op : VmOp, regs : Array[Int64]) -> Bool raise VmError {
  match op {
    Add(dst~, a~, b~) => regs[dst] = regs[a] + regs[b]
    Sub(dst~, a~, b~) => regs[dst] = regs[a] - regs[b]
    Mul(dst~, a~, b~) => regs[dst] = regs[a] * regs[b]
    Div(dst~, a~, b~) => {
      if regs[b] == 0L {
        raise VmError::DivisionByZero
      }
      regs[dst] = regs[a] / regs[b]
    }
    UDiv(dst~, a~, b~) => {
      let ub = regs[b].reinterpret_as_uint64()
      if ub == 0UL {
        raise VmError::DivisionByZero
      }
      regs[dst] = (regs[a].reinterpret_as_uint64() / ub).reinterpret_as_int64()
    }
    Rem(dst~, a~, b~) => {
      if regs[b] == 0L {
        raise VmError::DivisionByZero
      }
      regs[dst] = regs[a] % regs[b]
    }
    BitAnd(dst~, a~, b~) => regs[dst] = regs[a] & regs[b]
    BitOr(dst~, a~, b~) => regs[dst] = regs[a] | regs[b]
    BitXor(dst~, a~, b~) => regs[dst] = regs[a] ^ regs[b]
    Shl(dst~, a~, b~) => regs[dst] = regs[a] << (regs[b].to_int() & 63)
    Shr(dst~, a~, b~) => regs[dst] = regs[a] >> (regs[b].to_int() & 63)
    LShr(dst~, a~, b~) =>
      regs[dst] = (regs[a].reinterpret_as_uint64() >> (regs[b].to_int() & 63)).reinterpret_as_int64()
    CmpLt(dst~, a~, b~) => regs[dst] = if regs[a] < regs[b] { 1L } else { 0L }
    CmpEq(dst~, a~, b~) => regs[dst] = if regs[a] == regs[b] { 1L } else { 0L }
    CmpLe(dst~, a~, b~) => regs[dst] = if regs[a] <= regs[b] { 1L } else { 0L }
    CmpGt(dst~, a~, b~) => regs[dst] = if regs[a] > regs[b] { 1L } else { 0L }
    CmpNe(dst~, a~, b~) => regs[dst] = if regs[a] != regs[b] { 1L } else { 0L }
    Select(dst~, cond~, a~, b~) =>
      regs[dst] = if regs[cond] != 0L { regs[a] } else { regs[b] }
    _ => return false
  }
  true
}
