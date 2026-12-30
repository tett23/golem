"""ab.py BOOKSDIR XDG ROUNDS BOOK CONFIG...  CONFIG = label:binary[:ENV=VAL,...] ; interleaved, +RTS -N1 -s; appends ab.tsv"""
import sys,os,re,subprocess,hashlib,glob
P='/private/tmp/claude-clones/ps-logs/ir-counts/'
bk,xd,rounds,book,*cfg=sys.argv[1:];n=os.path.basename(book);cwd=P+bk+'/'+book
def sha(f):return hashlib.sha256(open(f,'rb').read()).hexdigest()[:12]
for i in range(int(rounds)):
    for c in cfg:
        l,b,*e=c.split(':');env={**os.environ,'XDG_CACHE_HOME':P+xd+'/'+n}
        for kv in (e[0].split(',') if e and e[0] else []):k,v=kv.split('=');env[k]=v
        r=subprocess.run(['/usr/bin/time','-l',P+'bin/'+b,'build','--target','pdf','--format','json','--no-notices','--source-map','+RTS','-N1','-s','-RTS'],cwd=cwd,env=env,capture_output=True,text=True)
        s=r.stderr
        def g(p,d='nan'):
            m=re.search(p,s);return (m.group(1) if m else d).replace(',','')
        pdf=glob.glob(cwd+'/build/pdf/*.pdf')[0]
        row=[l,n,str(r.returncode),f"instr={float(g(r'(\d+)  instructions'))/1e9:.1f}",f"alloc={float(g(r'([\d,]+) bytes allocated'))/1e9:.2f}",f"copied={float(g(r'([\d,]+) bytes copied'))/1e9:.2f}",'mut='+g(r'MUT +time +([\d.]+)s'),'gc='+g(r'GC +time +([\d.]+)s'),f"rss={float(g(r'(\d+)  maximum'))/1e6:.0f}",f"load={os.getloadavg()[0]:.0f}",'pdf='+sha(pdf),'map='+sha(cwd+'/build/pdf/layout-map.json'),'pdfbytes=%d'%os.path.getsize(pdf)]
        open(P+'ab.tsv','a').write('\t'.join(row)+'\n');print(*row,flush=True)
        if r.returncode:print(s[:500])
