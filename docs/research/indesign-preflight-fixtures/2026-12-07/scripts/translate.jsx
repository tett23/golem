(function(){
var out="/private/tmp/claude-501/s/414393320872/scratchpad/idpf/";
var f=File(out+"keys.txt"); f.encoding="UTF-8"; f.open("r"); var ks=f.read().split(/\n/); f.close();
var log=File(out+"keys-ja.tsv"); log.encoding="UTF-8"; log.lineFeed="Unix"; log.open("w");
for(var i=0;i<ks.length;i++){ if(!ks[i])continue; var t; try{t=app.translateKeyString("$ID/"+ks[i]);}catch(e){t="error";} if(t!==ks[i]&&t!=="$ID/"+ks[i]) log.writeln(ks[i]+"\t"+String(t).replace(/[\t\r\n]/g," \\n "));}
log.close(); return "done";
})();
