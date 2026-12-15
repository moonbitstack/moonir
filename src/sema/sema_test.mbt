// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Lattice Kildall fixpoint across Const, Interval, KnownBits, and Taint" {
  // 2-node CFG: 0 -> 1
  let succs = [[1], []]
  let const_res = @sema.solve_dataflow(
    succs,
    [@sema.ConstDomain::Const(5L), @sema.ConstDomain::Bottom],
    fn(_node, d) { d.eval_add(@sema.ConstDomain::Const(2L)) },
  )
  @test.assert_eq(const_res[1], @sema.ConstDomain::Const(7L))

  let iv_res = @sema.solve_dataflow(
    succs,
    [@sema.IntervalDomain::Range(lo=0L, hi=10L), @sema.IntervalDomain::Bottom],
    fn(_node, d) { d.add(@sema.IntervalDomain::Range(lo=1L, hi=2L)) },
  )
  @test.assert_eq(iv_res[1].contains(12L), true)

  let kb = @sema.KnownBitsDomain::from_const(0xFF00UL).bit_and(
    @sema.KnownBitsDomain::from_const(0x0FF0UL),
  )
  @test.assert_eq(kb.is_bit_known(0), true)
  @test.assert_eq(kb.known_ones, 0x0F00UL)

  let taint_res = @sema.solve_dataflow(
    succs,
    [@sema.TaintDomain::Tainted, @sema.TaintDomain::Untainted],
    fn(_node, d) { d },
  )
  @test.assert_eq(taint_res[1], @sema.TaintDomain::Tainted)
}

///|
test "ScopeGraph, Unifier HM rollback/occurs-check, and Maranget exhaustiveness" {
  let sg = @sema.ScopeGraph::new()
  let mod_a = sg.new_scope()
  let _ = sg.bind(mod_a, "helper", @sema.SymbolKind::Func, ty_id=1)
  let main_sc = sg.new_scope()
  sg.add_import(main_sc, mod_a)
  @test.assert_eq(sg.resolve(main_sc, "helper") is Some(_), true)

  let dup = try {
    let _ = sg.bind(mod_a, "helper", @sema.SymbolKind::Func)
    false
  } catch {
    @sema.SemaError::DuplicateSymbol(_) => true
    _ => false
  }
  @test.assert_eq(dup, true)

  let u = @sema.Unifier::new()
  let tv = u.fresh_var()
  let mark = u.snapshot()
  u.unify(
    @sema.SemaType::TFunc([tv], @sema.SemaType::TInt),
    @sema.SemaType::TFunc([@sema.SemaType::TBool], @sema.SemaType::TInt),
  )
  @test.assert_eq(u.resolve(tv), @sema.SemaType::TBool)
  u.rollback(mark)
  @test.assert_eq(u.resolve(tv), tv)

  let occurs = try {
    u.unify(tv, @sema.SemaType::TPtr(tv))
    false
  } catch {
    @sema.SemaError::OccursCheck(_) => true
    _ => false
  }
  @test.assert_eq(occurs, true)

  let missing = @sema.check_exhaustive(
    ["Red", "Green", "Blue"][:],
    ["Red", "Blue"][:],
    false,
  )
  @test.assert_eq(missing, ["Green"])
}

///|
test "DatalogDb fixpoint and QueryDb incremental invalidation" {
  let db = @sema.DatalogDb::new()
  let _ = db.add_fact("edge", "a", "b")
  let _ = db.add_fact("edge", "b", "c")
  db.add_copy_rule("reach", "edge")
  db.add_transitive_rule("reach", "reach", "edge")
  let added = db.run_fixpoint()
  @test.assert_eq(added, 3)
  @test.assert_eq(db.has_fact("reach", "a", "c"), true)

  let qdb : @sema.QueryDb[Int32] = @sema.QueryDb::new()
  qdb.set_input("src", "x=1")
  let (v1, hit1) = qdb.query("ast", fn() { 10 })
  let (v2, hit2) = qdb.query("ast", fn() { 99 })
  @test.assert_eq((v1, hit1, v2, hit2), (10, false, 10, true))
  qdb.set_input("src", "x=2")
  let (v3, hit3) = qdb.query("ast", fn() { 20 })
  @test.assert_eq((v3, hit3), (20, false))
}

///|
test "ScopeGraph shadowing/cyclic imports, cyclic DatalogDb, and Lattice laws" {
  let sg = @sema.ScopeGraph::new()
  let parent = sg.new_scope()
  let child = sg.new_scope(parent=Some(parent))
  let _ = sg.bind(parent, "x", @sema.SymbolKind::Var, ty_id=1)
  let _ = sg.bind(child, "x", @sema.SymbolKind::Var, ty_id=2)
  @test.assert_eq(sg.resolve(child, "x").map(fn(s) { s.ty_id }), Some(2))

  let imp_a = sg.new_scope()
  let imp_b = sg.new_scope()
  sg.add_import(imp_a, imp_b)
  sg.add_import(imp_b, imp_a)
  @test.assert_eq(sg.resolve(imp_a, "missing"), None)

  // Cyclic DatalogDb converges cleanly
  let db = @sema.DatalogDb::new()
  let _ = db.add_fact("edge", "a", "b")
  let _ = db.add_fact("edge", "b", "a")
  db.add_copy_rule("reach", "edge")
  db.add_transitive_rule("reach", "reach", "edge")
  let _ = db.run_fixpoint()
  @test.assert_eq(db.has_fact("reach", "a", "a"), true)
  @test.assert_eq(db.has_fact("reach", "b", "b"), true)

  // Lattice idempotence & commutativity
  let c5 = @sema.ConstDomain::Const(5L)
  let c9 = @sema.ConstDomain::Const(9L)
  @test.assert_eq(@sema.Lattice::equals(@sema.Lattice::join(c5, c5), c5), true)
  test_eq_lattice_comm(c5, c9)
  let iv1 = @sema.IntervalDomain::Range(lo=1L, hi=3L)
  let iv2 = @sema.IntervalDomain::Range(lo=5L, hi=8L)
  @test.assert_eq(
    @sema.Lattice::equals(@sema.Lattice::join(iv1, iv1), iv1),
    true,
  )
  test_eq_lattice_comm(iv1, iv2)
  let kb1 = @sema.KnownBitsDomain::from_const(0x0FUL)
  let kb2 = @sema.KnownBitsDomain::from_const(0xF0UL)
  @test.assert_eq(
    @sema.Lattice::equals(@sema.Lattice::join(kb1, kb1), kb1),
    true,
  )
  test_eq_lattice_comm(kb1, kb2)
  @test.assert_eq(
    @sema.Lattice::equals(
      @sema.Lattice::join(
        @sema.TaintDomain::Untainted,
        @sema.TaintDomain::Tainted,
      ),
      @sema.TaintDomain::Tainted,
    ),
    true,
  )
}

///|
fn[D : @sema.Lattice] test_eq_lattice_comm(a : D, b : D) -> Unit raise {
  let ab = @sema.Lattice::join(a, b)
  let ba = @sema.Lattice::join(b, a)
  @test.assert_eq(@sema.Lattice::equals(ab, ba), true)
}
