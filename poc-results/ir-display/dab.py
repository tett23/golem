"""dab.py ROUNDS BOOK CONFIG... ; CONFIG = label:binary[:ENV=VAL;...]. Interleaved golem builds of a private copy of the book, +RTS -N1 -s; appends dab.tsv, keeps the PDF of each label in out/"""
import sys,os,re,subprocess,hashlib,glob,shutil
P='/private/tmp/claude-clones/ps-logs/';D=P+'ir-display/'
rounds,book,*cfg=sys.argv[1:];n=os.path.basename(book)
src=P+('books20/manual' if n=='manual' else 'books/'+book);cwd=D+'books/'+book
if not os.path.exists(cwd):
    os.makedirs(os.path.dirname(cwd),exist_ok=True);subprocess.run(['cp','-Rc',src,cwd],check=True);shutil.rmtree(cwd+'/build',ignore_errors=True)
    shutil.copy('/private/tmp/claude-clones/golem-ir-display/VERSION',D+'books/')
os.makedirs(D+'out',exist_ok=True)
H=lambda b:hashlib.sha256(b).hexdigest()
for i in range(int(rounds)):
    for c in cfg:
        l,b,*e=c.split(':');env={**os.environ,'XDG_CACHE_HOME':D+'xdg/'+n};os.makedirs(env['XDG_CACHE_HOME'],exist_ok=True)
        for kv in (e[0].split(';') if e and e[0] else []):k,v=kv.split('=');env[k]=v
        shutil.rmtree(cwd+'/build/pdf',ignore_errors=True)
        tm=D+f'out/tm-{n}-{l}.json'
        if os.path.exists(tm): os.remove(tm)
        r=subprocess.run(['/usr/bin/time','-l',P+'bin20/'+b,'build','--target','pdf','--format','json','--no-notices','--source-map','--timings',tm,'--timings-detail','+RTS','-N1','-I0','-s','-RTS'],cwd=cwd,env=env,capture_output=True,text=True)
        s=r.stderr
        if r.returncode: print(l,'EXIT',r.returncode,r.stdout[-800:],s[:800]);continue
        g=lambda p:float((re.search(p,s).group(1)).replace(',',''))
        pdf=glob.glob(cwd+'/build/pdf/*.pdf')[0];pb=open(pdf,'rb').read();m=open(cwd+'/build/pdf/layout-map.json','rb').read().replace(H(pb).encode(),b'PDF');pg=open(cwd+'/build/pdf/pages.json','rb').read()
        shutil.copy(pdf,D+f'out/{n}-{l}.pdf')
        row=[l,n,f"instr={g(r'(\d+)  instructions')/1e9:.1f}",f"alloc={g(r'([\d,]+) bytes allocated')/1e9:.3f}",f"copied={g(r'([\d,]+) bytes copied')/1e9:.2f}",f"mut={g(r'MUT +time +([\d.]+)s')}",f"gc={g(r'GC +time +([\d.]+)s')}",f"rss={g(r'(\d+)  maximum')/1e6:.0f}",f"load={os.getloadavg()[0]:.0f}",'pdf='+H(pb)[:10],'map='+H(m)[:10],'pages='+H(pg)[:10],f'pdfbytes={len(pb)}']
        a={}
        def walk(x):
            a[x['phase']]=a.get(x['phase'],0)+x['cpuNs']/1e9
            for c in x.get('children',[]): walk(c)
        walk(__import__('json').load(open(tm))['root'])
        row+=[f"{k}={a.get('pdf.'+k,0):.2f}" for k in ('layout','draw','serialize','sourceMap')]+[f"build={a['build']:.2f}"]
        open(D+'dab.tsv','a').write('\t'.join(row)+'\n');print(*row,flush=True)
