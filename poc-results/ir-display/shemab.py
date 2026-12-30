"""shemab.py ROUNDS A.pdf B.pdf ... : interleaved `shem render` at 150 dpi, one job; instructions"""
import sys,os,re,subprocess,shutil
from statistics import median
SH=os.path.expanduser('~/.local/bin/shem');R={}
for _ in range(int(sys.argv[1])):
    for p in sys.argv[2:]:
        o='/private/tmp/claude-clones/ps-logs/ir-display/px/tmp-'+os.path.basename(p);shutil.rmtree(o,ignore_errors=True);os.makedirs(o)
        s=subprocess.run(['/usr/bin/time','-l',SH,'render','--jobs','1','--dpi','150',p,o],capture_output=True,text=True).stderr
        shutil.rmtree(o);R.setdefault(p,[]).append((int(re.search(r'(\d+)  instructions',s)[1])/1e9,float(re.search(r'([\d.]+) user',s)[1])))
for p,v in R.items(): print(os.path.basename(p),'Ginstr',[round(a,2) for a,_ in v],'median',round(median(a for a,_ in v),2),'user',round(median(b for _,b in v),2))
