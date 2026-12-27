// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open mid-end IR optimisation pass contract.
pub(open) trait Pass {
  fn name(Self) -> String
  fn run(Self, @ir.Function) -> @ir.Function
}

///|
/// Open mid-end analysis contract keyed by name for cache invalidation.
pub(open) trait Analysis {
  fn analysis_name(Self) -> String
  fn analyze(Self, @ir.Function) -> Int32
}

///|
/// Typed analysis cache entry invalidated when a pass mutates a function.
pub(all) struct AnalysisKey {
  name : String
  version : Int32
  value : Int32
}

///|
pub struct PassPipeline {
  passes : Array[&Pass]
}

///|
pub fn PassPipeline::new(passes~ : Array[&Pass] = []) -> PassPipeline {
  { passes, }
}

///|
pub fn PassPipeline::run(
  self : PassPipeline,
  func : @ir.Function,
) -> @ir.Function {
  let mut cur = func
  for p in self.passes {
    cur = p.run(cur)
  }
  cur
}

///|
pub fn PassPipeline::o0() -> PassPipeline {
  PassPipeline::new(passes=[])
}

///|
pub fn PassPipeline::o1() -> PassPipeline {
  PassPipeline::new(passes=[
    Mem2RegPass::new(),
    ConstFoldPass::new(),
    DcePass::new(),
  ])
}

///|
pub fn PassPipeline::o2() -> PassPipeline {
  PassPipeline::new(passes=[
    Mem2RegPass::new(),
    ConstFoldPass::new(),
    SccpPass::new(),
    GvnPass::new(),
    EGraphOptPass::new(),
    LicmPass::new(),
    DsePass::new(),
    AdcePass::new(),
    DcePass::new(),
  ])
}

///|
pub fn PassPipeline::o3() -> PassPipeline {
  PassPipeline::new(passes=[
    SroaPass::new(),
    Mem2RegPass::new(),
    ConstFoldPass::new(),
    SccpPass::new(),
    GvnPass::new(),
    EGraphOptPass::new(),
    LicmPass::new(),
    IvsrPass::new(),
    LoopUnrollPass::new(),
    SlpPass::new(),
    TcoPass::new(),
    ConstFoldPass::new(),
    DsePass::new(),
    AdcePass::new(),
    DcePass::new(),
  ])
}

///|
/// Declarative pass pipeline configuration resolved via `@moonknob`.
#derive(Eq, @debug.Debug)
pub(all) struct PassConfig {
  mem2reg : Bool
  const_fold : Bool
  sccp : Bool
  gvn : Bool
  egraph : Bool
  licm : Bool
  dce : Bool
}

///|
pub fn PassConfig::default() -> PassConfig {
  {
    mem2reg: true,
    const_fold: true,
    sccp: true,
    gvn: true,
    egraph: true,
    licm: true,
    dce: true,
  }
}

///|
#callsite(autofill(loc))
pub fn PassConfig::resolve(
  config~ : PassConfig = PassConfig::default(),
  mem2reg? : Bool,
  const_fold? : Bool,
  sccp? : Bool,
  gvn? : Bool,
  egraph? : Bool,
  licm? : Bool,
  dce? : Bool,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[PassConfig] = Ignore,
  loc~ : SourceLoc,
) -> PassConfig {
  let names : Array[String] = []
  let pick = fn(name : String, base_v : Bool, over : Bool?) -> Bool {
    match over {
      Some(v) => {
        names.push(name)
        match wins {
          Extra => v
          Base => base_v
        }
      }
      None => base_v
    }
  }
  let merged : PassConfig = {
    mem2reg: pick("mem2reg", config.mem2reg, mem2reg),
    const_fold: pick("const_fold", config.const_fold, const_fold),
    sccp: pick("sccp", config.sccp, sccp),
    gvn: pick("gvn", config.gvn, gvn),
    egraph: pick("egraph", config.egraph, egraph),
    licm: pick("licm", config.licm, licm),
    dce: pick("dce", config.dce, dce),
  }
  clash.settle(
    config,
    merged,
    names,
    "PassConfig::resolve: config and arguments",
    loc~,
  )
}

///|
pub fn PassPipeline::from_config(cfg : PassConfig) -> PassPipeline {
  let passes : Array[&Pass] = []
  if cfg.mem2reg {
    passes.push(Mem2RegPass::new())
  }
  if cfg.const_fold {
    passes.push(ConstFoldPass::new())
  }
  if cfg.sccp {
    passes.push(SccpPass::new())
  }
  if cfg.gvn {
    passes.push(GvnPass::new())
  }
  if cfg.egraph {
    passes.push(EGraphOptPass::new())
  }
  if cfg.licm {
    passes.push(LicmPass::new())
  }
  if cfg.dce {
    passes.push(DcePass::new())
  }
  PassPipeline::new(passes~)
}
