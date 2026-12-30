"""rounds.py TIMINGS.json : CPU seconds of each round and stage"""
import json,sys
for f in sys.argv[1:]:
    r=json.load(open(f))['root'];print(f,'total cpu',round(r['cpuNs']/1e9,2));n=0
    def w(x):
        global n
        if x['phase']=='layout.round':
            n+=1;print('  round',n,round(x['cpuNs']/1e9,2),{c['phase'][7:]:round(c['cpuNs']/1e9,2) for c in x['children']})
            return
        if x['phase'].count('.')==1:print('  ',x['phase'],round(x['cpuNs']/1e9,2))
        for c in x['children']:w(c)
    w(r)
