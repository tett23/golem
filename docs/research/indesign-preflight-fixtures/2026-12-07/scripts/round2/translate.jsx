(function(){
var S="/private/tmp/claude-501/s/414393320872/scratchpad/idpf2/";
var f=File(S+"keys/keys.txt"); f.encoding="UTF-8"; f.open("r"); var keys=f.read().split("\n"); f.close();
var o=File(S+"keys/translated.tsv"); o.encoding="UTF-8"; o.lineFeed="Unix"; o.open("w");
var n=0;
for(var i=0;i<keys.length;i++){var k=keys[i]; if(!k) continue; var t; try{t=app.translateKeyString("$ID/"+k);}catch(e){continue;}
 if(t && t!=k && t!="$ID/"+k){o.writeln(k+"\t"+String(t).replace(/[\r\n\t]+/g," / ")); n++;}}
o.close(); return n;
})();
