// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Function bracket index and PassConfig::resolve" {
  let f = @moonir.Function::new("add_one", [I32], I32)
  let b = 0
  let p = f.param(0)
  let c1 = f.emit(b, ConstI32(1))
  let sum = f.emit(b, Add(p, c1, I32))
  let _ = f.emit(b, Ret(Some(sum)))
  assert_eq(f[c1], ConstI32(1))
  assert_eq(f[sum], Add(p, c1, I32))

  let cfg = @moonir.PassConfig::resolve(egraph=false, licm=false)
  assert_eq(cfg.egraph, false)
  assert_eq(cfg.const_fold, true)
  let cfg_base = @moonir.PassConfig::resolve(config=cfg, egraph=true, wins=Base)
  assert_eq(cfg_base.egraph, false)
  let opt = @moonir.PassPipeline::from_config(cfg).run(f)
  assert_eq(@moonir.eval_i32(opt, [41]), 42)
}
