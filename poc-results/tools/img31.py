import sys,subprocess
src=open("/private/tmp/claude-clones/ps-logs/edits31.py").read(); exec(src[:src.index("phase = sys.argv")])
EDITS["image-short"]=lambda: subprocess.run(["sips","-c","180","357",f"{W}/images/new-project.png"],check=True,capture_output=True)
for m in ["base","nocarry","carry"]: second(m,"image-short")
