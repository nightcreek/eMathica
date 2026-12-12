"""Exact-rational seven-edge full-lobe interpolation certificate.
No floating-point comparison participates in acceptance.
"""
from fractions import Fraction as Q
from math import factorial
import csv
import sys

def add(a,b):return (a[0]+b[0],a[1]+b[1])
def neg(a):return (-a[1],-a[0])
def sub(a,b):return add(a,neg(b))
def mul(a,b):
    v=[x*y for x in a for y in b]
    return min(v),max(v)
def scale(a,x):return mul(a,(x,x))
def atan_bounds(x):
    s=sum((-1)**k*x**(2*k+1)/(2*k+1) for k in range(25))
    return s-x**51/51,s
pi=sub(scale(atan_bounds(Q(1,5)),16),scale(atan_bounds(Q(1,239)),4))
root=(Q(14142135623730950,10**16),Q(14142135623730951,10**16))
assert root[0]**2<2<root[1]**2
assert 3<pi[0]<pi[1]<Q(22,7)

def trig(q,cosine=False):
    x=scale(pi,q)
    c=(x[0]+x[1])/2
    radius=(x[1]-x[0])/2
    if cosine:
        s=sum((-1)**k*c**(2*k)/factorial(2*k) for k in range(22))
        remainder=abs(c)**44/factorial(44)
    else:
        s=sum((-1)**k*c**(2*k+1)/factorial(2*k+1) for k in range(21))
        remainder=abs(c)**43/factorial(43)
    return s-remainder-radius,s+remainder+radius

def value(q):return mul(root,trig(q))
def derivative(q):return mul(mul(root,pi),trig(q,True))
def bound(a,b):
    fa,fb=value(a),value(b)
    slope=scale(sub(fb,fa),1/(b-a))
    maximum=Q(0)
    # A concave residual lies below its tangent at each subcell center.
    for i in range(64):
        center=a+(b-a)*Q(2*i+1,128)
        weight=(center-a)/(b-a)
        residual=sub(value(center),add(scale(fa,1-weight),scale(fb,weight)))
        d=sub(derivative(center),slope)
        upper=residual[1]+max(abs(d[0]),abs(d[1]))*(b-a)/128
        maximum=max(maximum,upper)
    return maximum

nodes=list(map(Q,['0','.2063','.3412','.4615','.5791','.7027','.8485','1']))
out=csv.writer(sys.stdout)
out.writerow(['edge','a','b','upper_numerator','upper_denominator','upper_decimal_diagnostic','reserved_margin_decimal_diagnostic'])
for i,(a,b) in enumerate(zip(nodes,nodes[1:]),1):
    exact_upper=bound(a,b)
    # Outward rounding to a compact rational changes no acceptance guarantee.
    denominator=10**12
    upper=Q((exact_upper.numerator*denominator+exact_upper.denominator-1)//exact_upper.denominator,denominator)
    assert upper>=exact_upper
    assert upper<Q('0.0241')
    # Example perturbation reservation: normalized knot displacement <=1e-5,
    # endpoint value error <=1e-4; mapped endpoints remain ordered.
    assert upper+2*root[1]*pi[1]*Q('0.00001')+Q('0.0001')<Q('0.025')
    out.writerow([i,str(a),str(b),upper.numerator,upper.denominator,float(upper),float(Q('.025')-upper)])
assert len(nodes)-1==7
assert min(b-a for a,b in zip(nodes,nodes[1:]))>2*Q('0.00001')
