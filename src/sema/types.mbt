// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, @debug.Debug)
pub(all) suberror SemaError {
  DuplicateSymbol(String)
  UnresolvedSymbol(String)
  TypeMismatch(String)
  OccursCheck(String)
}

///|
pub impl Show for SemaError with fn output(self, logger) {
  match self {
    DuplicateSymbol(s) =>
      logger.write_string("SemaError::DuplicateSymbol(\{s})")
    UnresolvedSymbol(s) =>
      logger.write_string("SemaError::UnresolvedSymbol(\{s})")
    TypeMismatch(s) => logger.write_string("SemaError::TypeMismatch(\{s})")
    OccursCheck(s) => logger.write_string("SemaError::OccursCheck(\{s})")
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum SemaType {
  TInt
  TInt64
  TFloat
  TBool
  TUnit
  TPtr(SemaType)
  TFunc(Array[SemaType], SemaType)
  TRecord(Array[(String, SemaType)])
  TVar(Int32)
}

///|
/// Hindley-Milner type unifier with occurs-check and rollback snapshots.
pub struct Unifier {
  priv mut next_var : Int32
  priv bindings : Map[Int32, SemaType]
  priv trail : Array[Int32]
}

///|
pub fn Unifier::new() -> Unifier {
  { next_var: 0, bindings: Map([]), trail: [], }
}

///|
pub fn Unifier::fresh_var(self : Unifier) -> SemaType {
  let id = self.next_var
  self.next_var += 1
  TVar(id)
}

///|
pub fn Unifier::snapshot(self : Unifier) -> Int32 {
  self.trail.length()
}

///|
pub fn Unifier::rollback(self : Unifier, mark : Int32) -> Unit {
  while self.trail.length() > mark {
    match self.trail.pop() {
      Some(v) => self.bindings.remove(v)
      None => break
    }
  }
}

///|
pub fn Unifier::resolve(self : Unifier, ty : SemaType) -> SemaType {
  match ty {
    TVar(id) =>
      match self.bindings.get(id) {
        Some(bound) => {
          let r = self.resolve(bound)
          self.bindings[id] = r
          r
        }
        None => ty
      }
    TPtr(inner) => TPtr(self.resolve(inner))
    TFunc(ps, ret) => TFunc(ps.map(p => self.resolve(p)), self.resolve(ret))
    TRecord(fs) => TRecord(fs.map(pair => (pair.0, self.resolve(pair.1))))
    _ => ty
  }
}

///|
fn Unifier::occurs_in(self : Unifier, vid : Int32, ty : SemaType) -> Bool {
  match self.resolve(ty) {
    TVar(id) => id == vid
    TPtr(inner) => self.occurs_in(vid, inner)
    TFunc(ps, ret) => {
      for p in ps {
        if self.occurs_in(vid, p) {
          return true
        }
      }
      self.occurs_in(vid, ret)
    }
    TRecord(fs) => {
      for pair in fs {
        if self.occurs_in(vid, pair.1) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
pub fn Unifier::unify(
  self : Unifier,
  a : SemaType,
  b : SemaType,
) -> Unit raise SemaError {
  let ra = self.resolve(a)
  let rb = self.resolve(b)
  if ra == rb {
    return ()
  }
  match (ra, rb) {
    (TVar(id), other) | (other, TVar(id)) => {
      if self.occurs_in(id, other) {
        raise SemaError::OccursCheck(
          "infinite type for TVar(" + id.to_string() + ")",
        )
      }
      self.bindings[id] = other
      self.trail.push(id)
    }
    (TPtr(x), TPtr(y)) => self.unify(x, y)
    (TFunc(p1, r1), TFunc(p2, r2)) => {
      if p1.length() != p2.length() {
        raise SemaError::TypeMismatch("function arity mismatch")
      }
      for i in 0..<p1.length() {
        self.unify(p1[i], p2[i])
      }
      self.unify(r1, r2)
    }
    (TRecord(f1), TRecord(f2)) => {
      if f1.length() != f2.length() {
        raise SemaError::TypeMismatch("record field count mismatch")
      }
      for i in 0..<f1.length() {
        if f1[i].0 != f2[i].0 {
          raise SemaError::TypeMismatch("record field name mismatch")
        }
        self.unify(f1[i].1, f2[i].1)
      }
    }
    _ => raise SemaError::TypeMismatch("cannot unify types")
  }
}

///|
/// Maranget-style pattern exhaustiveness check returning uncovered constructor
/// witnesses.
pub fn check_exhaustive(
  all_ctors : ArrayView[String],
  covered : ArrayView[String],
  has_wildcard : Bool,
) -> Array[String] {
  if has_wildcard {
    return []
  }
  let missing : Array[String] = []
  for c in all_ctors {
    let mut found = false
    for cov in covered {
      if cov == c {
        found = true
        break
      }
    }
    if !found {
      missing.push(c)
    }
  }
  missing
}
