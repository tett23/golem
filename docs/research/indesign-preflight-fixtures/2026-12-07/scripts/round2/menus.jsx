(function(){
var S="/private/tmp/claude-501/s/414393320872/scratchpad/idpf2/";
function open(n){var f=File(S+n); f.encoding="UTF-8"; f.lineFeed="Unix"; f.open("w"); return f;}
var o=open("menus.tsv");
var re=/プリフライト|分版|分割|ブック|リンク|パッケージ|インキ|出力|オーバープリント|校正|フォント|トラップ|プリント属性|Preflight|Book|Links/;
function walk(m,path,depth){ if(depth>4) return;
 var items=m.menuElements; for(var i=0;i<items.length;i++){var it=items[i]; var cls=it.constructor.name; var nm=""; try{nm=it.name;}catch(e){}
  var extra=""; if(cls=="MenuItem"){try{extra=it.associatedMenuAction.id+"\t"+it.associatedMenuAction.area;}catch(e){extra="\t";}} else extra="\t";
  o.writeln(path+"\t"+i+"\t"+cls+"\t"+nm+"\t"+extra);
  if(cls=="Submenu"){walk(it,path+" > "+nm,depth+1);} } }
var ms=app.menus; var all=open("menu-names.tsv");
for(var i=0;i<ms.length;i++){var n=ms[i].name; all.writeln(n); if(re.test(n)) walk(ms[i],n,0);}
all.close();
// also walk main menu submenus for 出力 / ファイル / ウィンドウ>出力 / 表示
try{ var mm=app.menus.item("$ID/Main"); var subs=mm.submenus; for(var i=0;i<subs.length;i++){ walk(subs[i],"Main > "+subs[i].name,0);} }catch(e){o.writeln("main-error\t"+e.message);}
o.close();
var a=open("menu-actions.tsv"); var acts=app.menuActions.everyItem().getElements();
for(var i=0;i<acts.length;i++){try{a.writeln(acts[i].id+"\t"+acts[i].area+"\t"+acts[i].name);}catch(e){}}
a.close(); return ms.length+" menus, "+acts.length+" actions";
})();
