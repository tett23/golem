import json,sys,re
from collections import Counter
p=sys.argv[1];raw=open(p,'rb').read();d=json.loads(raw);R=d['runs'];n=len(R)
c=Counter();prev=None;seg=0;segs=0;runlen=Counter()
same={k:0 for k in('page','column','lineId','role','file','line')}
for r in R:
    c['role '+r['role']]+=1; s=r['sources']; c['sources=%d'%min(len(s),2)]+=1
    if len(s)==1:
        b=s[0]['end']['byte']-s[0]['start']['byte'];c['bytes 0' if b==0 else 'bytes>0']+=1
    if prev:
        ps=prev['sources']
        for k in('page','column','lineId','role'): same[k]+=prev[k]==r[k]
        if s and ps:
            same['file']+=s[0]['file']==ps[-1]['file'];same['line']+=s[0]['start']['line']==ps[-1]['end']['line']
        base=all(prev[k]==r[k] for k in('page','column','lineId','role'))
        if base and s and ps and len(s)==1 and len(ps)==1:
            a,b=ps[0],s[0]
            horiz=prev['rect'][1]==r['rect'][1] and prev['rect'][3]==r['rect'][3]
            vert=prev['rect'][0]==r['rect'][0] and prev['rect'][2]==r['rect'][2]
            if a['file']==b['file'] and a['end']['byte']==b['start']['byte']:
                c['adjacent source']+=1
                if horiz or vert:
                    c['adjacent source + same band']+=1
                    if (horiz and prev['rect'][2]==r['rect'][0]) or (vert and prev['rect'][1]==r['rect'][3]): c['.. + touching rects']+=1
                    elif (horiz and abs(prev['rect'][2]-r['rect'][0])<=2) or (vert and abs(prev['rect'][1]-r['rect'][3])<=2): c['.. + within 2sp']+=1
            elif a['file']==b['file'] and a==b: c['identical source as previous']+=1
        elif base and not s and not ps: c['both without source']+=1
    prev=r
print('bytes',len(raw),'runs',n,'bytes/run',len(raw)/n,'pages',len(d['pages']))
print('runs with sources end.line==start.line',sum(all(x['start']['line']==x['end']['line'] for x in r['sources']) for r in R))
for k,v in same.items():print('same as previous',k,v,f'{100*v/n:.1f}%')
for k,v in c.most_common():print(k,v,f'{100*v/n:.1f}%')
sz=len(json.dumps(R[1000],separators=(',',':')));print(json.dumps(R[1000]))
