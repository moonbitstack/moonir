// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv enum DatalogRule {
  Copy(out_rel~ : String, src_rel~ : String)
  Transitive(out_rel~ : String, rel_a~ : String, rel_b~ : String)
}

///|
/// Semi-naive binary-relation Datalog engine for points-to, alias, and taint
/// closure analysis.
pub struct DatalogDb {
  priv relations : Map[String, Array[(String, String)]]
  priv rules : Array[DatalogRule]
}

///|
pub fn DatalogDb::new() -> DatalogDb {
  { relations: Map([]), rules: [], }
}

///|
pub fn DatalogDb::has_fact(
  self : DatalogDb,
  rel : String,
  a : String,
  b : String,
) -> Bool {
  match self.relations.get(rel) {
    None => false
    Some(rows) => {
      for r in rows {
        if r.0 == a && r.1 == b {
          return true
        }
      }
      false
    }
  }
}

///|
pub fn DatalogDb::add_fact(
  self : DatalogDb,
  rel : String,
  a : String,
  b : String,
) -> Bool {
  if self.has_fact(rel, a, b) {
    return false
  }
  match self.relations.get(rel) {
    Some(rows) => rows.push((a, b))
    None => self.relations[rel] = [(a, b)]
  }
  true
}

///|
pub fn DatalogDb::add_copy_rule(
  self : DatalogDb,
  out_rel : String,
  src_rel : String,
) -> Unit {
  self.rules.push(Copy(out_rel~, src_rel~))
}

///|
pub fn DatalogDb::add_transitive_rule(
  self : DatalogDb,
  out_rel : String,
  rel_a : String,
  rel_b : String,
) -> Unit {
  self.rules.push(Transitive(out_rel~, rel_a~, rel_b~))
}

///|
pub fn DatalogDb::facts(
  self : DatalogDb,
  rel : String,
) -> Array[(String, String)] {
  match self.relations.get(rel) {
    Some(rows) => rows.copy()
    None => []
  }
}

///|
pub fn DatalogDb::run_fixpoint(self : DatalogDb) -> Int32 {
  let mut added_total = 0
  while true {
    let mut changed = false
    for rule in self.rules {
      match rule {
        Copy(out_rel~, src_rel~) =>
          for pair in self.facts(src_rel) {
            if self.add_fact(out_rel, pair.0, pair.1) {
              added_total += 1
              changed = true
            }
          }
        Transitive(out_rel~, rel_a~, rel_b~) => {
          let left = self.facts(rel_a)
          let right = self.facts(rel_b)
          for p1 in left {
            for p2 in right {
              if p1.1 == p2.0 {
                if self.add_fact(out_rel, p1.0, p2.1) {
                  added_total += 1
                  changed = true
                }
              }
            }
          }
        }
      }
    }
    if !changed {
      break
    }
  }
  added_total
}

///|
/// Salsa-style incremental memoizing query database keyed by global input
/// revision.
pub struct QueryDb[V] {
  priv mut rev : Int64
  priv inputs : Map[String, String]
  priv cache : Map[String, (Int64, V)]
}

///|
pub fn[V] QueryDb::new() -> QueryDb[V] {
  { rev: 1L, inputs: Map([]), cache: Map([]), }
}

///|
pub fn[V] QueryDb::revision(self : QueryDb[V]) -> Int64 {
  self.rev
}

///|
pub fn[V] QueryDb::set_input(
  self : QueryDb[V],
  key : String,
  val : String,
) -> Unit {
  match self.inputs.get(key) {
    Some(old) => if old == val { return () }
    None => ()
  }
  self.inputs[key] = val
  self.rev += 1L
}

///|
/// Returns `(value, cache_hit)`. Recomputes only when input revision advances.
pub fn[V] QueryDb::query(
  self : QueryDb[V],
  key : String,
  compute : () -> V,
) -> (V, Bool) {
  match self.cache.get(key) {
    Some((cached_rev, v)) => if cached_rev == self.rev { return (v, true) }
    None => ()
  }
  let v = compute()
  self.cache[key] = (self.rev, v)
  (v, false)
}
