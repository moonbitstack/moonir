///|
/// Open ISA code generation backend contract.
pub(open) trait CodegenBackend {
  fn target_name(Self) -> String
  fn emit_assembly(Self, @ir.Function) -> String
}

///|
pub struct RegAlloc {
  assigned : Map[@ir.ValueId, Int32]
  spilled : Array[@ir.ValueId]
}

///|
/// Simple linear-scan register allocation over SSA values in `func`.
pub fn allocate_registers(
  func : @ir.Function,
  num_regs~ : Int32 = 8,
) -> RegAlloc {
  let assigned : Map[@ir.ValueId, Int32] = Map([])
  let spilled : Array[@ir.ValueId] = []
  let mut next_reg : Int32 = 0
  for pid in func.param_values {
    if next_reg < num_regs {
      assigned[pid] = next_reg
      next_reg = next_reg + 1
    } else {
      spilled.push(pid)
    }
  }
  for blk in func.blocks {
    for vid in blk.insts {
      let inst = func.inst_at(vid)
      if inst.result_type() != @ir.Type::Void {
        if next_reg < num_regs {
          assigned[vid] = next_reg
          next_reg = next_reg + 1
        } else {
          spilled.push(vid)
        }
      }
    }
  }
  { assigned, spilled, }
}

///|
pub struct X64Backend {}

///|
pub fn X64Backend::new() -> X64Backend {
  X64Backend::{ }
}

///|
pub impl CodegenBackend for X64Backend with fn target_name(_self) {
  "x86_64"
}

///|
pub impl CodegenBackend for X64Backend with fn emit_assembly(_self, func) {
  let sb = StringBuilder()
  sb.write_string(".globl \{func.name}\n\{func.name}:\n")
  for blk in func.blocks {
    sb.write_string(".\{blk.name}:\n")
    for vid in blk.insts {
      match func.inst_at(vid) {
        ConstI32(c) => sb.write_string("  movl $\{c}, %eax\n")
        Add(_, _, _) => sb.write_string("  addl %ecx, %eax\n")
        Sub(_, _, _) => sb.write_string("  subl %ecx, %eax\n")
        Mul(_, _, _) => sb.write_string("  imull %ecx, %eax\n")
        Ret(_) => sb.write_string("  ret\n")
        _ => ()
      }
    }
  }
  sb.to_string()
}

///|
pub struct AArch64Backend {}

///|
pub fn AArch64Backend::new() -> AArch64Backend {
  AArch64Backend::{ }
}

///|
pub impl CodegenBackend for AArch64Backend with fn target_name(_self) {
  "aarch64"
}

///|
pub impl CodegenBackend for AArch64Backend with fn emit_assembly(_self, func) {
  ".global \{func.name}\n\{func.name}:\n  ret\n"
}

///|
pub struct RiscV64Backend {}

///|
pub fn RiscV64Backend::new() -> RiscV64Backend {
  RiscV64Backend::{ }
}

///|
pub impl CodegenBackend for RiscV64Backend with fn target_name(_self) {
  "riscv64"
}

///|
pub impl CodegenBackend for RiscV64Backend with fn emit_assembly(_self, func) {
  ".globl \{func.name}\n\{func.name}:\n  ret\n"
}
