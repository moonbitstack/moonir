// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Horizontal semilattice protocol unifying constant propagation, interval
/// analysis, known-bits, and taint tracking under one Kildall fixpoint engine.
pub(open) trait Lattice {
  fn join(Self, Self) -> Self
  fn equals(Self, Self) -> Bool
  fn is_bottom(Self) -> Bool
}

///|
/// Kildall worklist monotone dataflow fixpoint solver over CFG adjacency lists.
pub fn[D : Lattice] solve_dataflow(
  succs : Array[Array[Int32]],
  init : Array[D],
  transfer : (Int32, D) -> D,
  max_iters~ : Int32 = 1024,
) -> Array[D] {
  let n = succs.length()
  let states : Array[D] = init.copy()
  let worklist : Array[Int32] = []
  let in_queue : Array[Bool] = Array::make(n, true)
  for i in 0..<n {
    worklist.push(i)
  }
  let mut head = 0
  let mut iters = 0
  while head < worklist.length() && iters < max_iters {
    iters += 1
    let u = worklist[head]
    head += 1
    in_queue[u] = false
    let out_val = transfer(u, states[u])
    for v in succs[u] {
      if v >= 0 && v < n {
        let joined = D::join(states[v], out_val)
        if !D::equals(joined, states[v]) {
          states[v] = joined
          if !in_queue[v] {
            worklist.push(v)
            in_queue[v] = true
          }
        }
      }
    }
  }
  states
}

///|
/// Sparse constant propagation lattice (`Bottom | Const(Int64) | Top`).
#derive(Eq, @debug.Debug)
pub(all) enum ConstDomain {
  Bottom
  Const(Int64)
  Top
}

///|
pub impl Lattice for ConstDomain with fn join(self, other) {
  match (self, other) {
    (Bottom, x) | (x, Bottom) => x
    (Const(a), Const(b)) => if a == b { Const(a) } else { Top }
    _ => Top
  }
}

///|
pub impl Lattice for ConstDomain with fn equals(self, other) {
  self == other
}

///|
pub impl Lattice for ConstDomain with fn is_bottom(self) {
  self == Bottom
}

///|
pub fn ConstDomain::eval_add(
  self : ConstDomain,
  other : ConstDomain,
) -> ConstDomain {
  match (self, other) {
    (Bottom, _) | (_, Bottom) => Bottom
    (Const(a), Const(b)) => Const(a + b)
    _ => Top
  }
}

///|
pub fn ConstDomain::eval_mul(
  self : ConstDomain,
  other : ConstDomain,
) -> ConstDomain {
  match (self, other) {
    (Bottom, _) | (_, Bottom) => Bottom
    (Const(0L), _) | (_, Const(0L)) => Const(0L)
    (Const(a), Const(b)) => Const(a * b)
    _ => Top
  }
}

///|
/// Abstract interval domain (`[lo, hi]`) with widening.
#derive(Eq, @debug.Debug)
pub(all) enum IntervalDomain {
  Bottom
  Range(lo~ : Int64, hi~ : Int64)
  Top
}

///|
pub impl Lattice for IntervalDomain with fn join(self, other) {
  match (self, other) {
    (Bottom, x) | (x, Bottom) => x
    (Range(lo=a1, hi=b1), Range(lo=a2, hi=b2)) =>
      Range(lo=if a1 < a2 { a1 } else { a2 }, hi=if b1 > b2 { b1 } else { b2 })
    _ => Top
  }
}

///|
pub impl Lattice for IntervalDomain with fn equals(self, other) {
  self == other
}

///|
pub impl Lattice for IntervalDomain with fn is_bottom(self) {
  self == Bottom
}

///|
pub fn IntervalDomain::widen(
  self : IntervalDomain,
  other : IntervalDomain,
) -> IntervalDomain {
  match (self, other) {
    (Bottom, x) | (x, Bottom) => x
    (Range(lo=a1, hi=b1), Range(lo=a2, hi=b2)) =>
      if a2 < a1 || b2 > b1 {
        Top
      } else {
        Range(lo=a1, hi=b1)
      }
    _ => Top
  }
}

///|
pub fn IntervalDomain::add(
  self : IntervalDomain,
  other : IntervalDomain,
) -> IntervalDomain {
  match (self, other) {
    (Bottom, _) | (_, Bottom) => Bottom
    (Range(lo=a1, hi=b1), Range(lo=a2, hi=b2)) => Range(lo=a1 + a2, hi=b1 + b2)
    _ => Top
  }
}

///|
pub fn IntervalDomain::contains(self : IntervalDomain, x : Int64) -> Bool {
  match self {
    Bottom => false
    Top => true
    Range(lo~, hi~) => x >= lo && x <= hi
  }
}

///|
/// Known-bits abstract domain tracking definitely-zero and definitely-one bitmasks.
#derive(Eq, @debug.Debug)
pub(all) struct KnownBitsDomain {
  known_zeros : UInt64
  known_ones : UInt64
  bottom : Bool
}

///|
pub fn KnownBitsDomain::bottom() -> KnownBitsDomain {
  { known_zeros: 0UL, known_ones: 0UL, bottom: true, }
}

///|
pub fn KnownBitsDomain::from_const(v : UInt64) -> KnownBitsDomain {
  { known_zeros: UInt64::lnot(v), known_ones: v, bottom: false, }
}

///|
pub impl Lattice for KnownBitsDomain with fn join(self, other) {
  if self.bottom {
    return other
  }
  if other.bottom {
    return self
  }
  {
    known_zeros: self.known_zeros & other.known_zeros,
    known_ones: self.known_ones & other.known_ones,
    bottom: false,
  }
}

///|
pub impl Lattice for KnownBitsDomain with fn equals(self, other) {
  self == other
}

///|
pub impl Lattice for KnownBitsDomain with fn is_bottom(self) {
  self.bottom
}

///|
pub fn KnownBitsDomain::bit_and(
  self : KnownBitsDomain,
  other : KnownBitsDomain,
) -> KnownBitsDomain {
  if self.bottom || other.bottom {
    return KnownBitsDomain::bottom()
  }
  {
    known_zeros: self.known_zeros | other.known_zeros,
    known_ones: self.known_ones & other.known_ones,
    bottom: false,
  }
}

///|
pub fn KnownBitsDomain::bit_or(
  self : KnownBitsDomain,
  other : KnownBitsDomain,
) -> KnownBitsDomain {
  if self.bottom || other.bottom {
    return KnownBitsDomain::bottom()
  }
  {
    known_zeros: self.known_zeros & other.known_zeros,
    known_ones: self.known_ones | other.known_ones,
    bottom: false,
  }
}

///|
pub fn KnownBitsDomain::is_bit_known(
  self : KnownBitsDomain,
  bit : Int32,
) -> Bool {
  if self.bottom || bit < 0 || bit >= 64 {
    return false
  }
  let mask = 1UL << bit
  ((self.known_zeros | self.known_ones) & mask) != 0UL
}

///|
/// Security taint-tracking semilattice (`Untainted | Tainted`).
#derive(Eq, @debug.Debug)
pub(all) enum TaintDomain {
  Untainted
  Tainted
}

///|
pub impl Lattice for TaintDomain with fn join(self, other) {
  if self == Tainted || other == Tainted {
    Tainted
  } else {
    Untainted
  }
}

///|
pub impl Lattice for TaintDomain with fn equals(self, other) {
  self == other
}

///|
pub impl Lattice for TaintDomain with fn is_bottom(self) {
  self == Untainted
}
