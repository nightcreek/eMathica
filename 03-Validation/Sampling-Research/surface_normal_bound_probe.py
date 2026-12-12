"""Independent analytic-patch probe; not a Space sampler or proof."""
import csv
import math
import sys

def norm(x):
    return math.sqrt(sum(t*t for t in x))

def eigenvalues(a, b, c):
    radius = math.hypot(a-c, 2*b)
    return ((a+c-radius)/2, (a+c+radius)/2)

def unit_normal(x, y):
    length = math.sqrt(1+x*x+y*y)
    return (-x/length, -y/length, 1/length)

out = csv.writer(sys.stdout)
out.writerow(['family','h','aspect','skew','M','eta','max_sine_error','informative'])
count = 0
for a,b,c in [(0,0,0),(1,0,1),(0,2,0),(3,-1,.5)]:
    M = max(abs(v) for v in eigenvalues(2*a,b,2*c))
    for h in [.01,.05,.1]:
        for aspect in [.1,.5,1]:
            for skew in [0,.3]:
                # Triangle vertices (0,0), (h,0), (skew*h,aspect*h).
                v = (skew*h, aspect*h)
                diameter = max(h,norm(v),norm((v[0]-h,v[1])))
                # B inverse = [[1/h,-skew/(aspect*h)],[0,1/(aspect*h)]].
                x,y,z = 1/h, -skew/(aspect*h), 1/(aspect*h)
                inverse_norm = math.sqrt(max(eigenvalues(x*x,x*y,y*y+z*z)))
                eta = M*diameter + M/2*math.sqrt(h**4+norm(v)**4)*inverse_norm
                # Exact affine interpolant gradient for z=a*u²+b*u*v+c*v².
                gu = a*h
                gv = (a*v[0]**2+b*v[0]*v[1]+c*v[1]**2-gu*v[0])/v[1]
                face = unit_normal(gu,gv)
                maximum = 0
                for i in range(41):
                    for j in range(41-i):
                        u = h*i/40+v[0]*j/40
                        w = v[1]*j/40
                        exact = unit_normal(2*a*u+b*w,b*u+2*c*w)
                        cross = (exact[1]*face[2]-exact[2]*face[1],exact[2]*face[0]-exact[0]*face[2],exact[0]*face[1]-exact[1]*face[0])
                        maximum=max(maximum,norm(cross))
                # Graph differential has smallest singular value >= 1.
                assert maximum <= eta+1e-12
                out.writerow([f'{a}:{b}:{c}',h,aspect,skew,M,eta,maximum,eta<1])
                count+=1
assert count==72
