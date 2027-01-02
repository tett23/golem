import subprocess,os,sys,time
P=os.path.dirname(os.path.abspath(__file__)); b=sys.argv[1]; n=int(sys.argv[2]); ext=sys.argv[3:]
d=P+"/books/manual"; bad=0
for i in range(n):
    x=subprocess.run([f"{P}/{b}","build","--target","pdf","--no-notices","--source-map",*ext],cwd=d,env={**os.environ,"XDG_CACHE_HOME":f"{P}/xdg-{b}"},capture_output=True,text=True)
    if x.returncode: bad+=1; print(time.strftime("%H:%M:%S"),i,"exit",x.returncode,x.stderr[-300:],flush=True)
print(b,ext,"runs",n,"failed",bad)
