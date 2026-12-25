"""Make data/nuclides.tsv from the AME2020 and NUBASE2020 files.

usage: nuclides.py DIR > data/nuclides.tsv
DIR holds mass_1.mas20.txt, rct1.mas20.txt and nuclides.tsv (NUBASE2020 ground states).
Estimated values ('#') are left blank.
"""
import csv, sys

def table(path, a, z, start, width, step, want):
    out = {}
    for line in open(path, encoding="latin1"):
        try: A, Z = int(line[a[0]:a[1]]), int(line[z[0]:z[1]])
        except ValueError: continue
        cells = []
        for i in want:
            s = line[start + step * i:start + step * i + width]
            try: cells.append(float(s))
            except ValueError: cells.append("")
        out[Z, A - Z] = cells
    return out

d = sys.argv[1] + "/"
B = {}
for line in open(d + "mass_1.mas20.txt", encoding="latin1"):
    try: N, Z = int(line[4:9]), int(line[9:14])
    except ValueError: continue
    try: B[Z, N] = float(line[54:67])
    except ValueError: pass
R = table(d + "rct1.mas20.txt", (1, 4), (8, 11), 12, 12, 22, (0, 2))
w = csv.writer(sys.stdout, delimiter="\t", lineterminator="\n")
w.writerow(["Z", "N", "mode", "half_life_s", "observed", "B_per_A_keV", "S2n_keV", "Qa_keV"])
for r in csv.DictReader(open(d + "nuclides.tsv"), delimiter="\t"):
    k = int(r["Z"]), int(r["N"])
    s, q = R.get(k, ("", ""))
    w.writerow([*k, r["mode_class"], r["half_life_s"], int(bool(r["discovery_year"])), B.get(k, ""), s, q])
