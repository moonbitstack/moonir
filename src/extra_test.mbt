// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "memory_ssa and MLIR region lower/lift" {
  let f = @ir.Function::new("mem_demo", [I32], I32)
  let slot = f.emit(0, Alloca(I32))
  let _ = f.emit(0, Store(slot, f.param(0)))
  let v = f.emit(0, Load(slot, I32))
  let _ = f.emit(0, Ret(Some(v)))
  let mssa = @ir.build_memory_ssa(f)
  @test.assert_eq(mssa.version_count >= 2, true)
  @test.assert_eq(mssa.uses.contains(v), true)

  let reg = @ir.Region::new(ops=[
    @ir.RegionOp::Leaf(ConstI32(7)),
    @ir.RegionOp::IfRegion(
      cond=0,
      then_body=@ir.Region::new(ops=[@ir.RegionOp::Leaf(ConstI32(1))]),
      else_body=@ir.Region::new(ops=[@ir.RegionOp::Leaf(ConstI32(2))]),
    ),
  ])
  let cfg_f = @ir.lower_regions_to_cfg("reg_fn", [I32], I32, reg)
  @ir.verify_function(cfg_f)
  let lifted = @ir.lift_cfg_to_regions(cfg_f)
  @test.assert_eq(lifted.ops.length() > 0, true)
}

///|
test "polonius borrow graph and row-polymorphic effects" {
  let bg = @sema.BorrowGraph::new()
  let r1 = bg.fresh_region("r1")
  let loan = bg.issue_loan("x", r1, "p1", mutable=true)
  bg.mark_region_live(r1, "p2")
  bg.add_cfg_edge("p1", "p2")
  bg.record_move("x", "p1")
  bg.record_use("x", "p2")
  bg.mark_escape(loan, "p3")
  let conflicts = bg.check()
  @test.assert_eq(conflicts.length() >= 2, true)

  let e1 = @sema.EffectSet::of(["io"], row_var="r")
  let e2 = @sema.EffectSet::of(["state"])
  let merged = e1.unify(e2)
  @test.assert_eq(merged.has("io"), true)
  @test.assert_eq(merged.has("state"), true)
}

///|
test "alive2 refinement validation catches buggy rewrites" {
  let src = @pass.BvExpr::Add(@pass.BvExpr::Var("x"), @pass.BvExpr::Const(0))
  let dst = @pass.BvExpr::Var("x")
  let ok_cert = @pass.verify_rewrite_smt(src, dst)
  @test.assert_eq(ok_cert.proved, true)
  @test.assert_eq(ok_cert.smtlib.contains("QF_BV"), true)

  let bad_dst = @pass.BvExpr::Add(
    @pass.BvExpr::Var("x"),
    @pass.BvExpr::Const(1),
  )
  let bad_cert = @pass.verify_rewrite_smt(src, bad_dst)
  @test.assert_eq(bad_cert.proved, false)
  @test.assert_eq(bad_cert.counterexample.length() > 0, true)
}

///|
test "wasm wat roundtrip and beyond-relooper" {
  let f = @ir.Function::new("add2", [I32, I32], I32)
  let s = f.emit(0, Add(f.param(0), f.param(1), I32))
  let _ = f.emit(0, Ret(Some(s)))
  let mod = @ir.Module::new("w")
  mod.add_function(f)
  let wat = @wasm.emit_wat(mod)
  @test.assert_eq(wat.contains("(module"), true)
  let parsed = @wasm.parse_wat(wat)
  @test.assert_eq(@ir.eval_module_i32(parsed, "add2", [19, 23][:]), 42)
  let flow = @wasm.reloop_function(f)
  @test.assert_eq(flow.length() > 0, true)
  @test.assert_eq(
    @wasm.encode_ext_op(@wasm.WasmExtOp::SimdI32x4Add).length() >= 2,
    true,
  )
}

///|
test "isle, list scheduler, peephole, wx page, and linker-free executable" {
  let tbl = @isa.compile_isle(@isa.default_isle_rules())
  @test.assert_eq(tbl.is_exhaustive(), true)
  @test.assert_eq(tbl.select("add"), Some("emit_add"))

  let f = @ir.Function::new("arith", [I32, I32], I32)
  let s = f.emit(0, Add(f.param(0), f.param(1), I32))
  let c = f.emit(0, ConstI32(3))
  let m = f.emit(0, Mul(s, c, I32))
  let _ = f.emit(0, Ret(Some(m)))
  let order = @isa.ListScheduler::new().schedule(f, 0)
  @test.assert_eq(order.length(), f.blocks[0].insts.length())
  let peep = @isa.peephole_optimize("  movl %eax, %eax\n  ret\n")
  @test.assert_eq(peep.contains("movl %eax, %eax"), false)

  let mod = @ir.Module::new("m")
  mod.add_function(f)
  let x64_cm = @isa.compile_module(@isa.X64Backend::new(), mod)
  @test.assert_eq(x64_cm.code.length() > 4, true)
  let page = @isa.wx_map_and_seal(x64_cm.code)
  @test.assert_eq(page.is_executable(), true)
  @test.assert_eq(page.is_writable(), false)

  let elf_exe = @obj.link_executable(
    x64_cm,
    format=@obj.ExecFormat::ElfExec,
    entry_symbol="arith",
  )
  @test.assert_eq(elf_exe.length() > 120, true)
  let macho_exe = @obj.link_executable(
    x64_cm,
    format=@obj.ExecFormat::MachOExec,
    entry_symbol="arith",
  )
  @test.assert_eq(macho_exe.length() > 100, true)
  let pe_exe = @obj.link_executable(
    x64_cm,
    format=@obj.ExecFormat::Pe32Plus,
    entry_symbol="arith",
  )
  @test.assert_eq(pe_exe.length() > 80, true)
  @test.assert_eq(@obj.emit_dwarf_info(x64_cm).length() > 8, true)
}

///|
test "vm config resolve via moonknob and inline cache" {
  let cfg = @vm.VmConfig::resolve(fuel=5000L, safepoint_interval=16)
  @test.assert_eq(cfg.fuel, 5000L)
  @test.assert_eq(cfg.safepoint_interval, 16)
  let ic = @vm.InlineCache::new()
  @test.assert_eq(ic.probe(7), None)
  ic.update(7, 42)
  @test.assert_eq(ic.probe(7), Some(42))
}
