(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var log=File(out+"extra.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
var fp=app.flattenerPresets.everyItem().getElements(); for(var i=0;i<fp.length;i++){var p=fp[i]; log.writeln(["flattener",p.name,p.rasterVectorBalance,p.lineArtAndTextResolution,p.gradientAndMeshResolution,p.convertAllTextToOutlines,p.convertAllStrokesToOutlines,p.clipComplexRegions].join("\t"));}
var t=app.allPreflightObjectTypes; log.writeln(["objecttypes",t.length,t.join(",")].join("\t"));
log.close(); return "done";
})();
