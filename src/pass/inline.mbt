// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Inlines single-block pure leaf calls whose body has at most `max_insts`
/// instructions.
pub fn inline_small_functions(
  mod : @ir.Module,
  max_insts~ : Int32 = 16,
) -> @ir.Module {
  let small : Map[String, @ir.Function] = Map([])
  for f in mod.functions {
    if f.blocks.length() == 1 && f.blocks[0].insts.length() <= max_insts {
      let mut has_call = false
      for vid in f.blocks[0].insts {
        match f.inst_at(vid) {
          Call(..)
          | CallIndirect(..)
          | TailCall(..)
          | Invoke(..)
          | LandingPad(..)
          | Alloca(_)
          | Load(_, _)
          | Store(_, _)
          | AtomicLoad(..)
          | AtomicStore(..)
          | AtomicRmw(..) => has_call = true
          _ => ()
        }
      }
      if !has_call {
        small[f.name] = f
      }
    }
  }
  let out_mod = @ir.Module::new(mod.name)
  for e in mod.externs {
    out_mod.add_extern(e)
  }
  for g in mod.globals {
    out_mod.add_global(g)
  }
  for func in mod.functions {
    let (out, remap) = new_func_shell(func)
    for b = 0; b < func.blocks.length(); b = b + 1 {
      for vid in func.blocks[b].insts {
        let inst = remap_inst(func.inst_at(vid), remap)
        match inst {
          Call(callee~, args~, ..) =>
            match small.get(callee) {
              Some(cf) if callee != func.name => {
                let c_map : Map[Int32, Int32] = Map([])
                for i = 0; i < cf.param_values.length(); i = i + 1 {
                  if i < args.length() {
                    c_map[cf.param_values[i]] = args[i]
                  }
                }
                let mut ret_val = 0
                for cvid in cf.blocks[0].insts {
                  let cinst = remap_inst(cf.inst_at(cvid), c_map)
                  match cinst {
                    Ret(Some(rv)) => ret_val = rv
                    Ret(None) => ()
                    _ => c_map[cvid] = out.emit(b, cinst)
                  }
                }
                remap[vid] = ret_val
              }
              _ => remap[vid] = out.emit(b, inst)
            }
          _ => remap[vid] = out.emit(b, inst)
        }
      }
    }
    out_mod.add_function(out)
  }
  out_mod
}
