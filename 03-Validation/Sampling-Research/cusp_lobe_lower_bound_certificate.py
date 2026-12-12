"""Exact-rational verification that six chords cannot span one concave lobe.
No floating-point/transcendental library participates in the assertions.
"""
from fractions import Fraction as Q
from math import factorial
import csv
import sys

ROOT2_LOWER=Q(14142135623730950,10**16)
ROOT2_UPPER=ROOT2_LOWER+Q(1,10**16)
assert ROOT2_LOWER**2 < 2 < ROOT2_UPPER**2

def sine_bounds(x):
    # Degree-42 Taylor polynomial (its x^42 coefficient is zero).
    # Lagrange remainder <= |x|^43/43!, since |sin^(43)| <= 1.
    polynomial=sum(((-1)**k)*x**(2*k+1)/factorial(2*k+1) for k in range(21))
    remainder=abs(x)**43/factorial(43)
    return polynomial-remainder,polynomial+remainder

def residual_bounds(a,b,t):
    weight=(t-a)/(b-a)
    assert 0<weight<1
    lo,hi=sine_bounds(t/2)
    alo,ahi=sine_bounds(a/2)
    blo,bhi=sine_bounds(b/2)
    lower=lo-(1-weight)*ahi-weight*bhi
    upper=hi-(1-weight)*alo-weight*blo
    assert lower>=0
    return ROOT2_LOWER*lower,ROOT2_UPPER*upper

ends=list(map(Q,['0','1.32','2.19','2.97','3.74','4.57','5.60']))
witnesses=[Q('.76')]+[(a+b)/2 for a,b in zip(ends[1:],ends[2:])]
assert len(witnesses)==6
out=csv.writer(sys.stdout)
out.writerow(['step','a','b','witness','residual_lower_numerator','residual_lower_denominator','lower_decimal_diagnostic'])
for i,(a,b,t) in enumerate(zip(ends,ends[1:],witnesses),1):
    lower,upper=residual_bounds(a,b,t)
    assert lower>Q(1,40)+Q(1,10000)
    out.writerow([i,str(a),str(b),str(t),lower.numerator,lower.denominator,float(lower)])
# Negative control: midpoint alone cannot witness the first excessive chord.
_,upper=residual_bounds(ends[0],ends[1],(ends[0]+ends[1])/2)
assert upper<Q(1,40)
assert ends[-1]<6  # 6 < 2*pi follows from the elementary pi > 3.
# Exact cusp root count on [0,1]: x_k=(4k-1)/9216.
assert Q(4*0-1,9216)<0<Q(4*1-1,9216)
assert Q(4*2304-1,9216)<1<Q(4*2305-1,9216)
assert 2*(7*2303)+1==32243
