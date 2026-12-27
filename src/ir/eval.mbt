// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Portable SSA interpreter for single i32 functions (reference execution baseline).
pub fn eval_i32(
  func : Function,
  args : ArrayView[Int32],
) -> Int32 raise Refused {
  let mod = Module::new(func.name)
  mod.add_function(func)
  eval_module_i32(mod, func.name, args)
}

///|
/// Interprets `entry` in `mod` with full support for recursive `Call`/`TailCall`,
/// `BrArgs`/`CondBrArgs`/`BlockParam`, `Switch`, `Alloca`/`Load`/`Store`,
/// `GetElemPtr`, `Atomic*`, `Cast`, `Select`, and vector/bitwise instructions.
pub fn eval_module_i32(
  mod : Module,
  entry : String,
  args : ArrayView[Int32],
  max_steps~ : Int32 = 100000,
) -> Int32 raise Refused {
  for f in mod.functions {
    verify_function(f)
  }
  let mem : Array[Int32] = []
  let mut steps_left = max_steps

  fn eval_binop(inst : Inst, a : Int32, b : Int32) -> Int32 {
    match inst {
      Add(_, _, _) => a + b
      Sub(_, _, _) => a - b
      Mul(_, _, _) => a * b
      Div(_, _, _) => if b == 0 { 0 } else { a / b }
      UDiv(_, _, _) => {
        let ub = b.reinterpret_as_uint()
        if ub == 0U {
          0
        } else {
          (a.reinterpret_as_uint() / ub).reinterpret_as_int()
        }
      }
      Rem(_, _, _) => if b == 0 { 0 } else { a % b }
      URem(_, _, _) => {
        let ub = b.reinterpret_as_uint()
        if ub == 0U {
          0
        } else {
          (a.reinterpret_as_uint() % ub).reinterpret_as_int()
        }
      }
      BitAnd(_, _, _) => a & b
      BitOr(_, _, _) => a | b
      BitXor(_, _, _) => a ^ b
      Shl(_, _, _) => a << (b & 31)
      Shr(_, _, _) => a >> (b & 31)
      LShr(_, _, _) =>
        (a.reinterpret_as_uint() >> (b & 31)).reinterpret_as_int()
      CmpLt(_, _, _) => if a < b { 1 } else { 0 }
      CmpEq(_, _, _) => if a == b { 1 } else { 0 }
      CmpLe(_, _, _) => if a <= b { 1 } else { 0 }
      CmpGt(_, _, _) => if a > b { 1 } else { 0 }
      CmpNe(_, _, _) => if a != b { 1 } else { 0 }
      CmpULt(_, _, _) =>
        if a.reinterpret_as_uint() < b.reinterpret_as_uint() {
          1
        } else {
          0
        }
      CmpULe(_, _, _) =>
        if a.reinterpret_as_uint() <= b.reinterpret_as_uint() {
          1
        } else {
          0
        }
      _ => 0
    }
  }

  fn run_func(fname : String, fargs : ArrayView[Int32]) -> Int32 raise Refused {
    let mut cur_name = fname
    let mut cur_args : Array[Int32] = []
    for x in fargs {
      cur_args.push(x)
    }
    while true {
      let func = match mod.find_function(cur_name) {
        Some(f) => f
        None => raise Refused::InvalidOperand("unknown function: " + cur_name)
      }
      let vals : Map[ValueId, Int32] = Map([])
      let vecs : Map[ValueId, FixedArray[Int32]] = Map([])
      let mut pending_exc : Int32 = 0
      let v4 = fn(id : ValueId) -> FixedArray[Int32] {
        vecs.get(id).unwrap_or([0, 0, 0, 0])
      }
      let gv = fn(id : ValueId) -> Int32 { vals.get(id).unwrap_or(0) }
      for i = 0; i < func.param_values.length(); i = i + 1 {
        vals[func.param_values[i]] = if i < cur_args.length() {
          cur_args[i]
        } else {
          0
        }
      }
      let blk_args : Array[Int32] = []
      let mut cur_blk : BlockId = 0
      let mut tail_called = false
      while !tail_called {
        if steps_left <= 0 {
          raise Refused::InvalidBlock("eval_module_i32 step limit exceeded")
        }
        steps_left -= 1
        let blk = func.blocks[cur_blk]
        for vid in blk.insts {
          let inst = func.inst_at(vid)
          match inst {
            Param(..) | MemDef(..) | MemUse(..) | MemPhi(..) => ()
            BlockParam(index~, ..) =>
              vals[vid] = if index >= 0 && index < blk_args.length() {
                blk_args[index]
              } else {
                0
              }
            ConstI32(c) => vals[vid] = c
            ConstI64(c) => vals[vid] = c.to_int()
            ConstF32(c) => vals[vid] = c.to_int()
            ConstF64(c) => vals[vid] = c.to_int()
            VecPack4(a, b, c, d) => vecs[vid] = [gv(a), gv(b), gv(c), gv(d)]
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
            Add(a, b, _)
            | Sub(a, b, _)
            | Mul(a, b, _)
            | Div(a, b, _)
            | UDiv(a, b, _)
            | Rem(a, b, _)
            | URem(a, b, _)
            | BitAnd(a, b, _)
            | BitOr(a, b, _)
            | BitXor(a, b, _)
            | Shl(a, b, _)
            | Shr(a, b, _)
            | LShr(a, b, _)
            | CmpLt(a, b, _)
            | CmpEq(a, b, _)
            | CmpLe(a, b, _)
            | CmpGt(a, b, _)
            | CmpNe(a, b, _)
            | CmpULt(a, b, _)
            | CmpULe(a, b, _) => vals[vid] = eval_binop(inst, gv(a), gv(b))
            Cast(_, v, _) => vals[vid] = gv(v)
            Select(c, a, b, _) =>
              vals[vid] = if gv(c) != 0 { gv(a) } else { gv(b) }
            Alloca(_) => {
              let addr = mem.length()
              mem.push(0)
              vals[vid] = addr
            }
            GetElemPtr(base~, index~, ..) => vals[vid] = gv(base) + gv(index)
            Load(ptr, _) | AtomicLoad(ptr~, ..) => {
              let addr = gv(ptr)
              vals[vid] = if addr >= 0 && addr < mem.length() {
                mem[addr]
              } else {
                0
              }
            }
            Store(ptr, v) | AtomicStore(ptr~, val=v) => {
              let addr = gv(ptr)
              if addr >= 0 && addr < mem.length() {
                mem[addr] = gv(v)
              }
            }
            AtomicRmw(op~, ptr~, val=v, ..) => {
              let addr = gv(ptr)
              let old = if addr >= 0 && addr < mem.length() {
                mem[addr]
              } else {
                0
              }
              let rhs = gv(v)
              let next = match op {
                Add => old + rhs
                Sub => old - rhs
                And => old & rhs
                Or => old | rhs
                Xor => old ^ rhs
                Xchg => rhs
              }
              if addr >= 0 && addr < mem.length() {
                mem[addr] = next
              }
              vals[vid] = old
            }
            GlobalAddr(..) | Custom(..) => vals[vid] = 0
            Call(callee~, args~, ..) => {
              let cargs : Array[Int32] = args.map(gv)
              vals[vid] = run_func(callee, cargs[:])
            }
            CallIndirect(callee~, ..) => vals[vid] = gv(callee)
            TailCall(callee~, args~, ..) => {
              cur_name = callee
              cur_args = args.map(gv)
              tail_called = true
              break
            }
            Invoke(callee~, args~, normal~, unwind~, ..) => {
              let cargs : Array[Int32] = args.map(gv)
              let outcome : Result[Int32, Refused] = Ok(
                run_func(callee, cargs[:]),
              ) catch {
                err => Err(err)
              }
              blk_args.clear()
              match outcome {
                Ok(v) => {
                  vals[vid] = v
                  cur_blk = normal
                }
                Err(_) => {
                  pending_exc = 1
                  cur_blk = unwind
                }
              }
              break
            }
            LandingPad(..) => vals[vid] = pending_exc
            Br(t) => {
              blk_args.clear()
              cur_blk = t
              break
            }
            BrArgs(t, args) => {
              let next_bargs = args.map(gv)
              blk_args.clear()
              for x in next_bargs {
                blk_args.push(x)
              }
              cur_blk = t
              break
            }
            CondBr(c, t1, t2) => {
              blk_args.clear()
              cur_blk = if gv(c) != 0 { t1 } else { t2 }
              break
            }
            CondBrArgs(c, t1, a1, t2, a2) => {
              let chosen = if gv(c) != 0 { a1 } else { a2 }
              let next_bargs = chosen.map(gv)
              blk_args.clear()
              for x in next_bargs {
                blk_args.push(x)
              }
              cur_blk = if gv(c) != 0 { t1 } else { t2 }
              break
            }
            Switch(val~, cases~, default~) => {
              let v = gv(val)
              let mut target = default
              for c in cases {
                if c.0 == v {
                  target = c.1
                  break
                }
              }
              blk_args.clear()
              cur_blk = target
              break
            }
            Ret(Some(v)) => return gv(v)
            Ret(None) => return 0
          }
        }
      }
    }
    0
  }

  run_func(entry, args)
}
