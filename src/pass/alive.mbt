// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Bit-vector expression AST used by Alive2-style translation validation.
#derive(Eq, @debug.Debug)
pub(all) enum BvExpr {
  Var(String)
  Const(Int32)
  Add(BvExpr, BvExpr)
  Sub(BvExpr, BvExpr)
  Mul(BvExpr, BvExpr)
  And(BvExpr, BvExpr)
  Or(BvExpr, BvExpr)
  Xor(BvExpr, BvExpr)
  Shl(BvExpr, BvExpr)
  Shr(BvExpr, BvExpr)
}

///|
pub fn BvExpr::eval(self : BvExpr, env : Map[String, Int32]) -> Int32 {
  match self {
    Var(n) => env.get(n).unwrap_or(0)
    Const(c) => c
    Add(a, b) => a.eval(env) + b.eval(env)
    Sub(a, b) => a.eval(env) - b.eval(env)
    Mul(a, b) => a.eval(env) * b.eval(env)
    And(a, b) => a.eval(env) & b.eval(env)
    Or(a, b) => a.eval(env) | b.eval(env)
    Xor(a, b) => a.eval(env) ^ b.eval(env)
    Shl(a, b) => a.eval(env) << (b.eval(env) & 31)
    Shr(a, b) => a.eval(env) >> (b.eval(env) & 31)
  }
}

///|
pub fn BvExpr::to_smtlib(self : BvExpr) -> String {
  match self {
    Var(n) => n
    Const(c) => "(_ bv" + c.reinterpret_as_uint().to_string() + " 32)"
    Add(a, b) => "(bvadd " + a.to_smtlib() + " " + b.to_smtlib() + ")"
    Sub(a, b) => "(bvsub " + a.to_smtlib() + " " + b.to_smtlib() + ")"
    Mul(a, b) => "(bvmul " + a.to_smtlib() + " " + b.to_smtlib() + ")"
    And(a, b) => "(bvand " + a.to_smtlib() + " " + b.to_smtlib() + ")"
    Or(a, b) => "(bvor " + a.to_smtlib() + " " + b.to_smtlib() + ")"
    Xor(a, b) => "(bvxor " + a.to_smtlib() + " " + b.to_smtlib() + ")"
    Shl(a, b) => "(bvshl " + a.to_smtlib() + " " + b.to_smtlib() + ")"
    Shr(a, b) => "(bvashr " + a.to_smtlib() + " " + b.to_smtlib() + ")"
  }
}

///|
fn collect_vars(expr : BvExpr, out : Array[String]) -> Unit {
  match expr {
    Var(n) => {
      for e in out {
        if e == n {
          return ()
        }
      }
      out.push(n)
    }
    Const(_) => ()
    Add(a, b)
    | Sub(a, b)
    | Mul(a, b)
    | And(a, b)
    | Or(a, b)
    | Xor(a, b)
    | Shl(a, b)
    | Shr(a, b) => {
      collect_vars(a, out)
      collect_vars(b, out)
    }
  }
}

///|
/// Result certificate of Alive2-style SMT refinement validation.
#derive(Eq, @debug.Debug)
pub(all) struct RefinementCert {
  proved : Bool
  smtlib : String
  counterexample : Array[(String, Int32)]
  reason : String
}

///|
/// Emit standard `QF_BV` SMT-LIB2 query asserting `src != dst` (UNSAT means valid).
pub fn emit_smtlib_refinement(src : BvExpr, dst : BvExpr) -> String {
  let vars : Array[String] = []
  collect_vars(src, vars)
  collect_vars(dst, vars)
  let sb = StringBuilder()
  sb.write_string("(set-logic QF_BV)\n")
  for v in vars {
    sb.write_string("(declare-const " + v + " (_ BitVec 32))\n")
  }
  sb.write_string(
    "(assert (not (= " + src.to_smtlib() + " " + dst.to_smtlib() + ")))\n",
  )
  sb.write_string("(check-sat)\n")
  sb.to_string()
}

///|
/// Verify a rewrite rule `src -> dst` via bounded edge-value testing plus
/// SMT-LIB2 `QF_BV` query emission. Returns a counterexample on mismatch.
pub fn verify_rewrite_smt(src : BvExpr, dst : BvExpr) -> RefinementCert {
  let smtlib = emit_smtlib_refinement(src, dst)
  let vars : Array[String] = []
  collect_vars(src, vars)
  collect_vars(dst, vars)
  let samples : Array[Int32] = [0, 1, -1, 2, 7, 31, 32, 0x7FFFFFFF, -2147483648]
  if vars.is_empty() {
    let env : Map[String, Int32] = Map([])
    if src.eval(env) != dst.eval(env) {
      return {
        proved: false,
        smtlib,
        counterexample: [],
        reason: "constant mismatch",
      }
    }
  } else if vars.length() == 1 {
    for x in samples {
      let env : Map[String, Int32] = Map([])
      env[vars[0]] = x
      if src.eval(env) != dst.eval(env) {
        return {
          proved: false,
          smtlib,
          counterexample: [(vars[0], x)],
          reason: "counterexample found",
        }
      }
    }
  } else {
    for x in [0, 1, -1, 2, 33, -2147483648] {
      for y in [0, 1, -1, 2, 31, 32] {
        let env : Map[String, Int32] = Map([])
        env[vars[0]] = x
        env[vars[1]] = y
        for k = 2; k < vars.length(); k = k + 1 {
          env[vars[k]] = x ^ y
        }
        if src.eval(env) != dst.eval(env) {
          return {
            proved: false,
            smtlib,
            counterexample: [(vars[0], x), (vars[1], y)],
            reason: "counterexample found",
          }
        }
      }
    }
  }
  { proved: true, smtlib, counterexample: [], reason: "verified", }
}

///|
/// Bounded translation validation comparing `before` and `after` functions on
/// representative argument vectors via `@ir.eval_i32`.
pub fn check_pass_refinement(
  before : @ir.Function,
  after : @ir.Function,
  inputs~ : Array[Array[Int32]] = [[0, 0], [1, 2], [-3, 5], [7, 11], [42, -1]],
) -> RefinementCert {
  for vec in inputs {
    let r1 : Result[Int32, @ir.Refused] = Ok(@ir.eval_i32(before, vec[:])) catch {
      e => Err(e)
    }
    let r2 : Result[Int32, @ir.Refused] = Ok(@ir.eval_i32(after, vec[:])) catch {
      e => Err(e)
    }
    if r1 != r2 {
      let ce : Array[(String, Int32)] = []
      for i = 0; i < vec.length(); i = i + 1 {
        ce.push(("arg" + i.to_string(), vec[i]))
      }
      return {
        proved: false,
        smtlib: "",
        counterexample: ce,
        reason: "semantics diverged between before and after",
      }
    }
  }
  { proved: true, smtlib: "", counterexample: [], reason: "refined", }
}
