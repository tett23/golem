"""pix.py BEFORE.pdf AFTER.pdf [DPI]: shem render of every page of both, the instructions of each, and the pages whose bytes differ (with the pixels and the largest difference)"""
import sys,os,re,subprocess,shutil,filecmp,struct
D='/private/tmp/claude-clones/ps-logs/ir-display/px/';dpi=sys.argv[3] if len(sys.argv)>3 else '150'
SH=os.path.expanduser('~/.local/bin/shem');dirs=[]
for i,p in enumerate(sys.argv[1:3]):
    o=D+os.path.basename(p)[:-4]+'-'+dpi;dirs.append(o);inf=o+'.txt'
    if i==0 and os.path.exists(inf): print(open(inf).read().strip());continue
    shutil.rmtree(o,ignore_errors=True);os.makedirs(o)
    r=subprocess.run(['/usr/bin/time','-l',SH,'render','--format','ppm','--jobs','2','--dpi',dpi,p,o],capture_output=True,text=True)
    if r.returncode: print(r.stdout[-300:],r.stderr[-600:]);sys.exit(1)
    s=r.stderr;t=f"{os.path.basename(p)} shem Ginstr={int(re.search(r'(\d+)  instructions',s)[1])/1e9:.2f} cpu={float(re.search(r'([\d.]+) user',s)[1])+float(re.search(r'([\d.]+) sys',s)[1]):.2f} pages={len(os.listdir(o))}"
    open(inf,'w').write(t);print(t)
print(subprocess.run(['/private/tmp/claude-clones/ps-logs/ir-display/pixdiff']+dirs,capture_output=True,text=True).stdout.strip())
