// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Polonius-style borrow loan identifier attached to a source place.
#derive(Eq, @debug.Debug)
pub(all) struct Loan {
  id : Int32
  place : String
  mutable : Bool
  issued_at : String
}

///|
/// Borrow region variable representing a non-lexical lifetime (NLL) point set.
#derive(Eq, @debug.Debug)
pub(all) struct RegionVar {
  id : Int32
  name : String
}

///|
/// Borrow conflict diagnostic produced by Polonius Datalog analysis.
#derive(Eq, @debug.Debug)
pub(all) struct BorrowConflict {
  kind : String
  place : String
  point : String
  loan_id : Int32
}

///|
/// Polonius-style Datalog borrow & affine ownership analyzer.
pub struct BorrowGraph {
  db : DatalogDb
  loans : Array[Loan]
  regions : Array[RegionVar]
  mut next_loan_id : Int32
  mut next_region_id : Int32
  moves : Array[(String, String)]
  uses : Array[(String, String)]
  mut_borrows : Array[(Int32, String, String)]
  invalidations : Array[(String, String)]
  escapes : Array[(Int32, String)]
}

///|
pub fn BorrowGraph::new() -> BorrowGraph {
  let db = DatalogDb::new()
  db.add_transitive_rule("subset", "subset_edge", "subset_edge")
  db.add_copy_rule("subset", "subset_edge")
  db.add_transitive_rule("loan_live_at", "loan_issued_at", "region_live_at")
  db.add_transitive_rule("cfg_reach", "cfg_edge", "cfg_edge")
  db.add_copy_rule("cfg_reach", "cfg_edge")
  {
    db,
    loans: [],
    regions: [],
    next_loan_id: 1,
    next_region_id: 1,
    moves: [],
    uses: [],
    mut_borrows: [],
    invalidations: [],
    escapes: [],
  }
}

///|
pub fn BorrowGraph::fresh_region(
  self : BorrowGraph,
  name : String,
) -> RegionVar {
  let id = self.next_region_id
  self.next_region_id += 1
  let rv = { id, name, }
  self.regions.push(rv)
  rv
}

///|
pub fn BorrowGraph::add_cfg_edge(
  self : BorrowGraph,
  from_pt : String,
  to_pt : String,
) -> Unit {
  let _ = self.db.add_fact("cfg_edge", from_pt, to_pt)
}

///|
pub fn BorrowGraph::add_subset(
  self : BorrowGraph,
  origin_a : RegionVar,
  origin_b : RegionVar,
) -> Unit {
  let _ = self.db.add_fact("subset_edge", origin_a.name, origin_b.name)
}

///|
pub fn BorrowGraph::issue_loan(
  self : BorrowGraph,
  place : String,
  region : RegionVar,
  issued_at : String,
  mutable~ : Bool = false,
) -> Loan {
  let id = self.next_loan_id
  self.next_loan_id += 1
  let loan = { id, place, mutable, issued_at, }
  self.loans.push(loan)
  let _ = self.db.add_fact("loan_issued_at", "L" + id.to_string(), region.name)
  if mutable {
    self.mut_borrows.push((id, place, issued_at))
  }
  loan
}

///|
pub fn BorrowGraph::mark_region_live(
  self : BorrowGraph,
  region : RegionVar,
  point : String,
) -> Unit {
  let _ = self.db.add_fact("region_live_at", region.name, point)
}

///|
pub fn BorrowGraph::record_move(
  self : BorrowGraph,
  place : String,
  point : String,
) -> Unit {
  self.moves.push((place, point))
}

///|
pub fn BorrowGraph::record_use(
  self : BorrowGraph,
  place : String,
  point : String,
) -> Unit {
  self.uses.push((place, point))
}

///|
pub fn BorrowGraph::invalidate_place(
  self : BorrowGraph,
  place : String,
  point : String,
) -> Unit {
  self.invalidations.push((place, point))
}

///|
pub fn BorrowGraph::mark_escape(
  self : BorrowGraph,
  loan : Loan,
  point : String,
) -> Unit {
  self.escapes.push((loan.id, point))
}

///|
/// Solve Polonius borrow constraints and return detected conflicts (empty if safe).
pub fn BorrowGraph::check(self : BorrowGraph) -> Array[BorrowConflict] {
  let _ = self.db.run_fixpoint()
  let conflicts : Array[BorrowConflict] = []
  // 1. Use-after-move along CFG reachability.
  for mv in self.moves {
    for us in self.uses {
      if mv.0 == us.0 &&
        (mv.1 == us.1 || self.db.has_fact("cfg_reach", mv.1, us.1)) {
        conflicts.push({
          kind: "use_after_move",
          place: mv.0,
          point: us.1,
          loan_id: 0,
        })
      }
    }
  }
  // 2. Dangling loan escaping scope.
  for esc in self.escapes {
    for loan in self.loans {
      if loan.id == esc.0 {
        conflicts.push({
          kind: "dangling_borrow",
          place: loan.place,
          point: esc.1,
          loan_id: loan.id,
        })
      }
    }
  }
  // 3. Double mutable borrow while first loan is live.
  for i = 0; i < self.mut_borrows.length(); i = i + 1 {
    let (id1, p1, pt1) = self.mut_borrows[i]
    for j = i + 1; j < self.mut_borrows.length(); j = j + 1 {
      let (id2, p2, pt2) = self.mut_borrows[j]
      if p1 == p2 &&
        self.db.has_fact("loan_live_at", "L" + id1.to_string(), pt2) {
        conflicts.push({
          kind: "double_mut_borrow",
          place: p1,
          point: pt2,
          loan_id: id2,
        })
      } else if p1 == p2 && pt1 == pt2 {
        conflicts.push({
          kind: "double_mut_borrow",
          place: p1,
          point: pt2,
          loan_id: id2,
        })
      }
    }
  }
  // 4. Invalidation of borrowed place while a loan is live at that point.
  for inv in self.invalidations {
    for loan in self.loans {
      if loan.place == inv.0 &&
        self.db.has_fact("loan_live_at", "L" + loan.id.to_string(), inv.1) {
        conflicts.push({
          kind: "borrow_invalidated",
          place: inv.0,
          point: inv.1,
          loan_id: loan.id,
        })
      }
    }
  }
  conflicts
}

///|
/// Row-polymorphic algebraic effect set with optional tail row variable.
#derive(Eq, @debug.Debug)
pub(all) struct EffectSet {
  effects : Array[String]
  row_var : String?
}

///|
pub fn EffectSet::pure() -> EffectSet {
  { effects: [], row_var: None, }
}

///|
pub fn EffectSet::of(effects : Array[String], row_var? : String) -> EffectSet {
  let dedup : Array[String] = []
  for e in effects {
    let mut found = false
    for d in dedup {
      if d == e {
        found = true
        break
      }
    }
    if !found {
      dedup.push(e)
    }
  }
  { effects: dedup, row_var, }
}

///|
pub fn EffectSet::has(self : EffectSet, eff : String) -> Bool {
  for e in self.effects {
    if e == eff {
      return true
    }
  }
  false
}

///|
pub fn EffectSet::union(self : EffectSet, other : EffectSet) -> EffectSet {
  let merged = self.effects.copy()
  for e in other.effects {
    merged.push(e)
  }
  let rv = match self.row_var {
    Some(r) => Some(r)
    None => other.row_var
  }
  EffectSet::of(merged, row_var?=rv)
}

///|
/// Unify two row-polymorphic effect sets; fails when a closed row lacks an effect.
pub fn EffectSet::unify(
  self : EffectSet,
  other : EffectSet,
) -> EffectSet raise SemaError {
  if self.row_var is None && other.row_var is None {
    for e in self.effects {
      if !other.has(e) {
        raise SemaError::TypeMismatch("effect mismatch: missing " + e)
      }
    }
    for e in other.effects {
      if !self.has(e) {
        raise SemaError::TypeMismatch("effect mismatch: unexpected " + e)
      }
    }
    return self
  }
  self.union(other)
}
