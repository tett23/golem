# Checks after the first record (2027-01-02)

`next-unit-and-cold-start.patch` applies to the sources of this branch. It
finds the unit after another in the map of the units instead of adding one,
starts from the pages of a new build with `GOLEM_COLD=1`, runs on two
capabilities with `GOLEM_N2=1`, and reports the time of a major collection,
the live bytes, and with `GOLEM_REPORT=1` the diagnostics.

| Check | Script | Result | Data |
| --- | --- | --- | --- |
| A file that starts with a paragraph after one that ends with a wrapped figure | `wrap.sh` | differs without the patch, the same with it | `data/wrap-7c832d3df.txt`, `data/wrap-next-unit.txt` |
| Texts in a paragraph changed places, the range and the characters the same | `origins.sh` | the same: such texts have no places | `data/origins.txt` |
| A filter moved within its file, its paragraph the same | `made.sh` | the warning names the old place | `data/made.txt` |
| The pages of a new build assumed first, two capabilities | `GOLEM_COLD=1 GOLEM_N2=1 resident.sh` | the same in 96 builds | `data/cold-two-capabilities.tsv` |
| The size of the outputs of the manual | | | `data/sizes.txt` |
