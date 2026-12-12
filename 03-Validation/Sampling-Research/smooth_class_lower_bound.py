#!/usr/bin/env python3
"""Exact rational checks for the C2 compact-bump interpolation lower bound."""

from fractions import Fraction
from math import ceil, pi, sqrt


def q(value: Fraction) -> Fraction:
    """Polynomial in psi''(t) = 4*pi**2*q(sin(pi*t)**2)."""
    return 3 * value - 4 * value * value


critical = Fraction(3, 8)
critical_value = q(critical)
endpoint_values = (q(Fraction(0)), q(Fraction(1)))
maximum_absolute_q = max(abs(critical_value), *(abs(value) for value in endpoint_values))

assert critical_value == Fraction(9, 16)
assert endpoint_values == (Fraction(0), Fraction(-1))
assert maximum_absolute_q == 1

# For psi(t)=sin(pi*t)^4 on [0,1], extended by zero, psi is C2,
# psi(1/2)=1, and sup|psi''|=4*pi^2.
print(f"bump_peak=1")
print(f"bump_second_derivative_bound={4 * pi * pi:.17g}")
print("smoothness=C2")
print("lower_error_constant=1/(8*pi^2)")
for epsilon in (1e-1, 1e-2, 1e-3, 1e-4):
    upper_n = 1 + ceil(sqrt(1 / (8 * epsilon)))
    lower_n_real = 1 / (sqrt(8) * pi * sqrt(epsilon))
    print(f"unit_L_M epsilon={epsilon:g} sufficient_N={upper_n} necessary_N_at_least={lower_n_real - 1:.9g}")
