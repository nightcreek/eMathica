"""Analytic single-lobe partition probe; requires mpmath 1.3.0.
High precision comparisons are not interval certificates or production sampling.
"""
import csv
import sys
import mpmath as mp

out=csv.writer(sys.stdout)
out.writerow(['digits','epsilon','edges','uniform_curvature_edges','max_analytic_error','penultimate_knot','end','full_lobes','ideal_calls_floor_candidate'])
for digits in [80,120]:
    with mp.workdps(digits):
        root2=mp.sqrt(2)
        end=2*mp.pi
        def f(t):return root2*mp.sin(t/2)
        def error(a,b):
            slope=(f(b)-f(a))/(b-a)
            t=2*mp.acos(max(-1,min(1,root2*slope)))
            return f(t)-f(a)-slope*(t-a)
        for value in ['.45','.12','.025','.00625']:
            epsilon=mp.mpf(value)
            knots=[mp.mpf(0)]
            while knots[-1]<end:
                a=knots[-1]
                if error(a,end)<=epsilon:b=end
                else:
                    low,high=a,end
                    for _ in range(360):
                        middle=(low+high)/2
                        if error(a,middle)<=epsilon:low=middle
                        else:high=middle
                    b=low
                assert b>a
                knots.append(b)
            maximum=max(error(a,b) for a,b in zip(knots,knots[1:]))
            # Independent diagnostic points check the stationary-point formula.
            for a,b in zip(knots,knots[1:]):
                slope=(f(b)-f(a))/(b-a)
                for j in range(129):
                    t=a+(b-a)*j/128
                    assert f(t)-f(a)-slope*(t-a)<=maximum+mp.mpf('1e-65')
            n=len(knots)-1
            uniform=int(mp.ceil(mp.sqrt(root2*mp.pi**2/(8*epsilon))))
            out.writerow([digits,value,n,uniform,mp.nstr(maximum,30),mp.nstr(knots[-2],30),mp.nstr(end,30),2303,2*n*2303+1])
