"""verify33.py: every kept unit of the books composed a second time with only what its trace has (GOLEM_POC_VERIFY); a unit that read more stops the build."""
src=open("/private/tmp/claude-clones/ps-logs/edits33.py").read(); exec(src[:src.index("phase = sys.argv")])
os.environ["STAT"]=D+"/vstat"
for bk in ["manual"]+sys.argv[1:]:
    rm(W,X,F); cp(BOOK if bk=="manual" else f"{P}/reading/src/{bk}",W); rm(W+"/build",W+"/.golem"); os.makedirs(X); os.environ["GOLEM_POC_VERIFY"]="1"; run("nocarry","verify-"+bk); r=open(D+"/runs.tsv").readlines()[-1]
    del os.environ["GOLEM_POC_VERIFY"]; run("base","verify-"+bk); b=open(D+"/runs.tsv").readlines()[-1]
    print("==",bk,"SAME" if r.split("\t")[10]==b.split("\t")[10] else "DIFFERENT",r.split("\t")[3],flush=True)
    if "exit=0" not in r: print(open(f"{D}/diag-verify-{bk}-nocarry.txt").read()[-600:])
