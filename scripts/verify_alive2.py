"""Alive2-style Z3 bitvector + integer translation validation for moonir/pass.

Verifies over all 2^32 32-bit values that every algebraic/bitwise rewrite in
`EGraphOptPass` and Granlund-Montgomery magic division (`div3`, `div5`) is
sound (`unsat`), with per-solver 5s timeout and a negative non-vacuity check.
"""

from z3 import And, BitVec, BitVecVal, Int, Not, Solver, sat, unsat


def prove_bv_eq(name: str, lhs, rhs) -> None:
    s = Solver()
    s.set("timeout", 5000)
    s.add(lhs != rhs)
    res = s.check()
    assert res == unsat, f"Rewrite {name} failed: {res}"
    print(f"[PROVED] {name}")


def prove_granlund_montgomery(divisor: int, magic: int, shift: int) -> None:
    """Proves floor((x * magic) / 2^shift) == floor(x / divisor) for all x in [0, 2^32-1]."""
    s = Solver()
    s.set("timeout", 5000)
    x = Int("x")
    q = (x * magic) / (1 << shift)
    s.add(x >= 0, x < (1 << 32))
    s.add(Not(And(divisor * q <= x, x < divisor * (q + 1))))
    res = s.check()
    assert res == unsat, f"Granlund-Montgomery div{divisor} failed: {res}"
    print(f"[PROVED] granlund_montgomery_udiv{divisor} (all 2^32 inputs)")


def main() -> int:
    x = BitVec("x", 32)
    zero = BitVecVal(0, 32)
    one = BitVecVal(1, 32)
    two = BitVecVal(2, 32)

    prove_bv_eq("add_zero", x + zero, x)
    prove_bv_eq("mul_one", x * one, x)
    prove_bv_eq("mul_zero", x * zero, zero)
    prove_bv_eq("mul_two_shl1", x * two, x << one)
    prove_bv_eq("sub_self", x - x, zero)
    prove_bv_eq("div_one", x / one, x)
    prove_bv_eq("and_self", x & x, x)
    prove_bv_eq("and_zero", x & zero, zero)
    prove_bv_eq("or_self", x | x, x)
    prove_bv_eq("or_zero", x | zero, x)
    prove_bv_eq("xor_self", x ^ x, zero)
    prove_bv_eq("shl_zero", x << zero, x)
    prove_bv_eq("shr_zero", x >> zero, x)

    prove_granlund_montgomery(3, 0xAAAAAAAB, 33)
    prove_granlund_montgomery(5, 0xCCCCCCCD, 34)

    # Negative non-vacuity check: signed x / 2 != x >> 1 (for x = -1: 0 != -1)
    s_neg = Solver()
    s_neg.set("timeout", 5000)
    s_neg.add((x / two) != (x >> one))
    assert s_neg.check() == sat, "Expected counterexample for signed x/2 vs x>>1!"
    print(f"[NON-VACUOUS] signed x/2 != x>>1 witness: {s_neg.model()}")
    print("All Alive2 Z3 translation validation checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
