// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Interprets `entry` in `mod` with full support for recursive `Call`/`TailCall`,
/// `BrArgs`/`CondBrArgs`/`BlockParam`, `Alloca`/`Load`/`Store`, `Select`, and
/// bitwise/comparison instructions.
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
          match func.inst_at(vid) {
            Param(..) => ()
            BlockParam(index~, ..) =>
              vals[vid] = if index >= 0 && index < blk_args.length() {
                blk_args[index]
              } else {
                0
              }
            ConstI32(c) => vals[vid] = c
            ConstI64(c) => vals[vid] = c.to_int()
            ConstF64(c) => vals[vid] = c.to_int()
            Add(a, b, _) =>
              vals[vid] = vals.get(a).unwrap_or(0) + vals.get(b).unwrap_or(0)
            Sub(a, b, _) =>
              vals[vid] = vals.get(a).unwrap_or(0) - vals.get(b).unwrap_or(0)
            Mul(a, b, _) =>
              vals[vid] = vals.get(a).unwrap_or(0) * vals.get(b).unwrap_or(0)
            Div(a, b, _) => {
              let d = vals.get(b).unwrap_or(1)
              vals[vid] = if d == 0 { 0 } else { vals.get(a).unwrap_or(0) / d }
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
            CmpLt(a, b, _) =>
              vals[vid] = if vals.get(a).unwrap_or(0) < vals.get(b).unwrap_or(0) {
                1
              } else {
                0
              }
            CmpEq(a, b, _) =>
              vals[vid] = if vals.get(a).unwrap_or(0) ==
                vals.get(b).unwrap_or(0) {
                1
              } else {
                0
              }
            CmpLe(a, b, _) =>
              vals[vid] = if vals.get(a).unwrap_or(0) <=
                vals.get(b).unwrap_or(0) {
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
              vals[vid] = if vals.get(a).unwrap_or(0) !=
                vals.get(b).unwrap_or(0) {
                1
              } else {
                0
              }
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
            GlobalAddr(..) => vals[vid] = 0
            Call(callee~, args~, ..) => {
              let cargs : Array[Int32] = Array(capacity=args.length())
              for a in args {
                cargs.push(vals.get(a).unwrap_or(0))
              }
              vals[vid] = run_func(callee, cargs[:])
            }
            TailCall(callee~, args~, ..) => {
              let next_args : Array[Int32] = Array(capacity=args.length())
              for a in args {
                next_args.push(vals.get(a).unwrap_or(0))
              }
              cur_name = callee
              cur_args = next_args
              tail_called = true
              break
            }
            Br(t) => {
              blk_args.clear()
              cur_blk = t
              break
            }
            BrArgs(t, args) => {
              let next_bargs : Array[Int32] = Array(capacity=args.length())
              for a in args {
                next_bargs.push(vals.get(a).unwrap_or(0))
              }
              blk_args.clear()
              for x in next_bargs {
                blk_args.push(x)
              }
              cur_blk = t
              break
            }
            CondBr(c, t1, t2) => {
              blk_args.clear()
              cur_blk = if vals.get(c).unwrap_or(0) != 0 { t1 } else { t2 }
              break
            }
            CondBrArgs(c, t1, a1, t2, a2) => {
              let chosen = if vals.get(c).unwrap_or(0) != 0 { a1 } else { a2 }
              let next_bargs : Array[Int32] = Array(capacity=chosen.length())
              for a in chosen {
                next_bargs.push(vals.get(a).unwrap_or(0))
              }
              blk_args.clear()
              for x in next_bargs {
                blk_args.push(x)
              }
              cur_blk = if vals.get(c).unwrap_or(0) != 0 { t1 } else { t2 }
              break
            }
            Ret(Some(v)) => return vals.get(v).unwrap_or(0)
            Ret(None) => return 0
          }
        }
      }
    }
    0
  }

  run_func(entry, args)
}
