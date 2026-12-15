(function(){
var dir=File($.fileName).parent.fsName+"/",outdir=dir;
var mapping={min:"KozMinPr6N-Regular",go:"KozGoPr6N-Regular",hs:"HiraginoSans-W3"},fontByCode={};
var available=app.fonts.everyItem().getElements();
for(var i=0;i<available.length;i++)for(var f in mapping)if(available[i].postscriptName===mapping[f])fontByCode[f]=available[i];
var req=File(dir+"requests.tsv");req.encoding="UTF-8";if(!req.open("r"))throw Error("requests.tsv missing");
var inputs={},order=[];
while(!req.eof){var row=req.readln().split("\t");if(row.length!==2)continue;if(!inputs[row[0]]){inputs[row[0]]=[];order.push(row[0]);}inputs[row[0]].push(Number(row[1]));}
req.close();
var log=File(dir+"adobe.log");log.encoding="UTF-8";log.open("a");
function logline(row){log.writeln(row.join("\t"));log.close();log.open("a");}
logline(["version",app.version]);
var prev=app.scriptPreferences.measurementUnit;
var interaction=app.scriptPreferences.userInteractionLevel;
function ruby(text,start,n,str,group,color,mode,over,font,left){
 var r=text.characters.itemByRange(start,start+n-1);
 r.rubyType=group?RubyTypes.GROUP_RUBY:RubyTypes.PER_CHARACTER_RUBY;
 r.rubyString=str;r.rubyFont=font;r.rubyFontSize=5;r.rubyPosition=left?RubyKentenPosition.BELOW_LEFT:RubyKentenPosition.ABOVE_RIGHT;r.rubyFlag=true;
 r.rubyAutoScaling=mode!=="off";r.rubyParentScalingPercent=mode==="60"?60:80;r.rubyOverhang=over;r.rubyFill=color;
 return r;
}
try{
 app.scriptPreferences.measurementUnit=MeasurementUnits.POINTS;
 app.scriptPreferences.userInteractionLevel=UserInteractionLevels.NEVER_INTERACT;
 for(var series=0;series<order.length;series++){
  var name=order[series],pdf=File(dir+[name.split("-")[6],name.split("-")[3],name.split("-")[4],name.split("-")[1],name.split("-")[7],name.split("-")[2]].join("-")+".pdf"),table=File(dir+[name.split("-")[6],name.split("-")[3],name.split("-")[4],name.split("-")[1],name.split("-")[7],name.split("-")[2]].join("-")+".tsv");
  if(pdf.exists&&table.exists)continue;
  var doc=app.documents.add(false);
  table.encoding="UTF-8";table.open("w");
  try{
   doc.documentPreferences.facingPages=false;doc.documentPreferences.pageWidth=270;doc.documentPreferences.pageHeight=128;
   doc.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS;doc.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;doc.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;doc.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS;doc.viewPreferences.rulerOrigin=RulerOrigin.PAGE_ORIGIN;
   function color(name,rgb){return doc.colors.add({name:name,model:ColorModel.PROCESS,space:ColorSpace.RGB,colorValue:rgb});}
   var rd=color("Digits",[255,0,0]),gr=color("Same line body",[0,255,0]),bl=color("Ruby",[0,0,255]);
   var k=name.split("-"),font=fontByCode[k[0]],group=k[1]==="group",isShort=k[2]==="short",med=k[2]==="medium",hang=k[3]==="hang",mode=k[4],over=k[5]==="over";
   if(!font||font.postscriptName!==mapping[k[0]])throw Error("Invalid font "+k[0]);
   var forms={control:"12345678",ones:"11111111",eights:"88888888",alternating:"18181818",fullwidth:"\uff11\uff12\uff13\uff14\uff15\uff16\uff17\uff18",fullones:"\uff11\uff11\uff11\uff11\uff11\uff11\uff11\uff11",fulleights:"\uff18\uff18\uff18\uff18\uff18\uff18\uff18\uff18",signed:"-123.456",punct:"+12,345!"};
   var digits=forms[k[6]],ten="\u5929",chi="\u5730",sep="";
   var str="\u5b50\u4e11\u5bc5\u7532\u4e59\u4e19\u4e01"+digits+"\u3001"+sep+"\u620a\u5df1\u5e9a\u8f9b\u58ec\u7678"+ten+chi+"\u7384\u9ec4\u5b87\u5b99";
   var reading=group?(isShort?"\u3066\u3093\u3061\u3066\u3093\u3061":med?"\u3066\u3093\u3061\u3066\u3093\u3061":"\u3066\u3093\u3061\u3066\u3093\u3061\u3066\u3093\u3061"):(isShort?"\u3061\u3061":med?"\u3061\u3061\u3061":"\u3061\u3061\u3061\u3061\u3061");
   var pts=inputs[name];
   for(var i=0;i<pts.length;i++){
    var p=i?doc.pages.add():doc.pages[0],tf=p.textFrames.add({geometricBounds:[24,15,104,225]});
    var st=tf.parentStory;st.storyPreferences.storyOrientation=StoryHorizontalOrVertical.VERTICAL;tf.contents=str;
    var s=st.texts[0];s.appliedFont=font;s.pointSize="10 pt";s.leading=pts[i]+" pt";s.justification=Justification.LEFT_ALIGN;
    s.kinsokuSet=KinsokuSet.HARD_KINSOKU;s.kinsokuHangType=hang?KinsokuHangTypes.KINSOKU_HANG_REGULAR:KinsokuHangTypes.NONE;s.mojikumi=MojikumiTableDefaults.LINE_END_ALL_ONE_HALF_EM_ENUM;s.autoTcy=0;
    var tc=s.characters.itemByRange(7,7+digits.length-1);tc.fillColor=rd;tc.tatechuyoko=true;
    var r=ruby(s,str.indexOf(group?ten:chi),group?2:1,reading,group,bl,mode,over,font,k[7]==="left");
    if(!group&&!hang)ruby(s,str.indexOf(ten),1,isShort?"\u3066\u3093":med?"\u3066\u3093\u3066\u3093":"\u3066\u3093\u3066\u3093\u3066\u3093",false,bl,mode,over,font,k[7]==="left");
    st.recompose();
    var before=tf.lines.everyItem().contents.join("|").replace(/[\r\n]/g,""),offset=0,digitLine=0;
    for(var z=0;z<tf.lines.length;z++){
     var line=String(tf.lines[z].contents),at=line.indexOf(digits);
     if(at>=0){
      digitLine=z+1;
      if(at>0)s.characters.itemByRange(offset,offset+at-1).fillColor=gr;
      if(at+digits.length<line.length)s.characters.itemByRange(offset+at+digits.length,offset+line.length-1).fillColor=gr;
      break;
     }
     offset+=line.length;
    }
    st.recompose();
    var after=tf.lines.everyItem().contents.join("|").replace(/[\r\n]/g,"");
    if(before!==after||!digitLine||after.charCodeAt(0)!==0x5b50||tf.overflows)throw Error("Invalid composition "+before+" / "+after);
    table.writeln([name,pts[i],p.name,s.characters[0].appliedFont.postscriptName,r.rubyAutoScaling,r.rubyParentScalingPercent,r.rubyOverhang,after,digitLine,tf.lines.length,tf.overflows,String(tf.geometricBounds),p.bounds.join(","),r.rubyPosition,r.rubyFontSize,Math.abs(tf.lines[1].baseline-tf.lines[0].baseline),Math.abs(s.insertionPoints[1].horizontalOffset-s.insertionPoints[0].horizontalOffset),doc.viewPreferences.textSizeMeasurementUnits].join("\t"));
   }
   doc.exportFile(ExportFormat.PDF_TYPE,pdf,false);
   logline([name,"ok",pts.length]);
  }catch(e){logline([name,"error",e,e.line]);}
  finally{doc.close(SaveOptions.NO);table.close();}
 }
}finally{app.scriptPreferences.measurementUnit=prev;app.scriptPreferences.userInteractionLevel=interaction;log.close();}
})();
