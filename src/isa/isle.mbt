// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Declarative ISLE-style instruction-selection pattern matching IR ops.
#derive(Eq, @debug.Debug)
pub(all) enum IslePattern {
  Op(String)
  AddConst
  MulPow2
  LoadOffset
  Vec4Op(String)
}

///|
/// Rewrite rule mapping a high-level `IslePattern` to a target lowering action.
#derive(Eq, @debug.Debug)
pub(all) struct IsleRule {
  name : String
  pattern : IslePattern
  priority : Int32
  action : String
}

///|
/// Compiled ISLE rule table with static exhaustiveness and overlap diagnostics.
#derive(Eq, @debug.Debug)
pub(all) struct IsleTable {
  rules : Array[IsleRule]
  missing_ops : Array[String]
  overlaps : Array[(String, String)]
}

///|
/// Required core IR opcodes that every complete ISLE selector must cover.
pub fn core_isle_ops() -> Array[String] {
  [
    "const", "add", "sub", "mul", "div", "and", "or", "xor", "shl", "shr", "cmp",
    "load", "store", "call", "br", "condbr", "ret",
  ]
}

///|
/// Canonical built-in ISLE rule set shared by all four native ISA backends.
pub fn default_isle_rules() -> Array[IsleRule] {
  let out : Array[IsleRule] = []
  for op in core_isle_ops() {
    out.push({
      name: "lower_" + op,
      pattern: Op(op),
      priority: 10,
      action: "emit_" + op,
    })
  }
  out.push({
    name: "fold_add_imm",
    pattern: AddConst,
    priority: 20,
    action: "emit_add_imm",
  })
  out.push({
    name: "mul_to_shift",
    pattern: MulPow2,
    priority: 25,
    action: "emit_shl_imm",
  })
  out.push({
    name: "load_disp",
    pattern: LoadOffset,
    priority: 20,
    action: "emit_load_disp",
  })
  out.push({
    name: "vec4_add",
    pattern: Vec4Op("add"),
    priority: 30,
    action: "emit_vadd4",
  })
  out
}

///|
/// Compile and statically verify an ISLE rule set for priority order,
/// exhaustiveness against `required_ops`, and duplicate-priority overlaps.
pub fn compile_isle(
  rules : Array[IsleRule],
  required_ops~ : Array[String] = core_isle_ops(),
) -> IsleTable {
  let sorted = rules.copy()
  // Sort descending by priority (simple insertion sort for deterministic order).
  for i = 1; i < sorted.length(); i = i + 1 {
    let key = sorted[i]
    let mut j = i - 1
    while j >= 0 && sorted[j].priority < key.priority {
      sorted[j + 1] = sorted[j]
      j -= 1
    }
    sorted[j + 1] = key
  }
  let covered : Map[String, Bool] = Map([])
  for r in sorted {
    match r.pattern {
      Op(op) => covered[op] = true
      _ => ()
    }
  }
  let missing_ops : Array[String] = []
  for req in required_ops {
    if !covered.contains(req) {
      missing_ops.push(req)
    }
  }
  let overlaps : Array[(String, String)] = []
  for i = 0; i < sorted.length(); i = i + 1 {
    for j = i + 1; j < sorted.length(); j = j + 1 {
      if sorted[i].pattern == sorted[j].pattern &&
        sorted[i].priority == sorted[j].priority {
        overlaps.push((sorted[i].name, sorted[j].name))
      }
    }
  }
  { rules: sorted, missing_ops, overlaps, }
}

///|
pub fn IsleTable::is_exhaustive(self : IsleTable) -> Bool {
  self.missing_ops.is_empty()
}

///|
pub fn IsleTable::select(self : IsleTable, op_name : String) -> String? {
  for r in self.rules {
    match r.pattern {
      Op(n) if n == op_name => return Some(r.action)
      _ => ()
    }
  }
  None
}
