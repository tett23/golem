(function(){
var dir=File($.fileName).parent.fsName+"/", isCopy=/InCopy/i.test(app.name), log=File(dir+(isCopy?"copy":"design")+".tsv"), doc;
function row(){log.encoding="UTF-8";log.open("a");log.writeln([].slice.call(arguments).join("\t"));log.close();}
function safe(f){try{return f();}catch(e){return "ERR "+e.number+" "+e.message;}}
function snap(s,mode,step){
 var f=s.textContainers[0],ls=[],all=[];
 for(var i=0;i<f.lines.length;i++)ls.push(f.lines[i].contents);
 for(var i=0;i<s.lines.length;i++)all.push(s.lines[i].contents);
 var end=f.lines.length?f.lines[-1].insertionPoints[-1].index:0;
 row(mode,step,s.contents,s.characters.length,s.changes.length,f.overflows,s.overflows,end,ls.join("|"),all.join("|"),f.geometricBounds.join(","));
}
function word(n){return new Array(n+1).join("\u8a9e");}
function action(s,mode){
 snap(s,mode,"before");
 if(isCopy){var checked=s.checkOut();row(mode,"checkout",checked);if(!checked)throw Error("checkout");}
 s.trackChanges=true;
 if(mode.indexOf("insert")===0)s.insertionPoints[-1].contents=word(4);
 else s.characters.itemByRange(7,10).remove();
 snap(s,mode,"pending");
 for(var i=0;i<s.changes.length;i++)row(mode,"change",s.changes[i].changeType,s.changes[i].storyOffset.index,safe(function(){return s.changes[i].contents;}));
 if(isCopy){
  var prefs=app.trackChangesPreferences;
  var added=prefs.showAddedText,deleted=prefs.showDeletedText,bars=prefs.showChangeBars;
  try{ for(var j=0;j<2;j++){prefs.showAddedText=!!j;prefs.showDeletedText=!!j;prefs.showChangeBars=!!j;
    row(mode,"display",prefs.showAddedText,prefs.showDeletedText,prefs.showChangeBars);
    snap(s,mode,j?"shown":"hidden");}}
  finally{prefs.showAddedText=added;prefs.showDeletedText=deleted;prefs.showChangeBars=bars;}
 }
 var choice=mode.split("-")[1];
 for(var i=s.changes.length-1;i>=0;i--)s.changes[i][choice]();
 snap(s,mode,choice);
 if(isCopy)row(mode,"checkin",s.checkIn());
}
var modes=["insert-accept","insert-reject","delete-accept","delete-reject"];
try{
row("app",app.name,app.version);
if(isCopy){
 doc=app.open(File(dir+"TrackFit.icma"));
 for(var i=0;i<doc.stories.length;i++){
  var s=doc.stories[i], mode=s.itemLink.filePath.split("/").pop().replace(".icml","");
  try{action(s,mode);}catch(e){row(mode,"error",e.line,e.number,e.message);safe(function(){s.undoCheckOut();});}
 }
}else{
 doc=app.documents.add(false);doc.documentPreferences.facingPages=false;
 doc.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS;
 doc.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 doc.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS;
 var fonts=app.fonts.everyItem().getElements(),font;
 for(var i=0;i<fonts.length;i++)if(fonts[i].postscriptName==="KozMinPr6N-Regular"){font=fonts[i];break;}
 var style=doc.paragraphStyles.add({name:"Physical",appliedFont:font,fontStyle:font.fontStyleName,pointSize:"13 pt",leading:"16 pt",justification:Justification.LEFT_ALIGN});
 function frame(p,b,text,override){var f=p.textFrames.add({geometricBounds:b}),s=f.parentStory;s.storyPreferences.storyOrientation=StoryHorizontalOrVertical.VERTICAL;f.textFramePreferences.insetSpacing=0;s.contents=text;s.paragraphs[0].applyParagraphStyle(override||style,true);s.recompose();return f;}
 var c=frame(doc.pages[0],[40,40,140,95],word(13));
 row("calibration",font.postscriptName,c.lines[0].characters.length,safe(function(){return c.lines[0].baseline;}));
 c.remove();
 doc.save(File(dir+"TrackFit.indd"));
 var a=doc.assignments.add(File(dir+"TrackFit.icma"),"",false,{name:"TrackFit",userName:app.userName,exportOptions:AssignmentExportOptions.ASSIGNED_SPREADS});
 var ss=[];
 for(var i=0;i<modes.length;i++){
  var p=i?doc.pages.add(LocationOptions.AT_END):doc.pages[0],f=frame(p,[40,40,140,59],word(i<2?7:11)),s=f.parentStory;
  s.exportFile(ExportFormat.INCOPY_MARKUP,File(dir+modes[i]+".icml"),false);
  ss.push(s);snap(s,modes[i],"dispatch");
 }
 for(var i=0;i<doc.assignments.length;i++)if(doc.assignments[i].id!==a.id)while(doc.assignments[i].assignedStories.length)doc.assignments[i].assignedStories[0].move(LocationOptions.AT_END,a);
 a.update();doc.save();row("assignment",a.assignedStories.length);
 var local=app.documents.add(false), edit=[];
 try{
 local.documentPreferences.facingPages=false;
 local.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS;
 local.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 local.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS;
 var localStyle=local.paragraphStyles.add({name:"Physical",appliedFont:font,fontStyle:font.fontStyleName,pointSize:"13 pt",leading:"16 pt",justification:Justification.LEFT_ALIGN});
 for(var i=0;i<modes.length;i++){
   var p=i?local.pages.add(LocationOptions.AT_END):local.pages[0];
   edit.push(frame(p,[40,40,140,59],word(i<2?7:11),localStyle).parentStory);
 }
 local.exportFile(ExportFormat.PDF_TYPE,File(dir+"before.pdf"),false);
 for(var i=0;i<edit.length;i++){
   edit[i].trackChanges=true;
   if(i<2)edit[i].insertionPoints[-1].contents=word(4);
   else edit[i].characters.itemByRange(7,10).remove();
   edit[i].recompose();snap(edit[i],modes[i],"pending-local");
 }
 local.exportFile(ExportFormat.PDF_TYPE,File(dir+"pending.pdf"),false);
 for(var i=0;i<edit.length;i++){
   var choice=modes[i].split("-")[1];
   while(edit[i].changes.length)edit[i].changes[-1][choice]();
   edit[i].recompose();snap(edit[i],modes[i],choice+"-local");
 }
 local.exportFile(ExportFormat.PDF_TYPE,File(dir+"after.pdf"),false);
 }finally{local.close(SaveOptions.NO);}
}
}catch(e){row("error",e.line,e.number,e.message);}
finally{if(doc&&doc.isValid)doc.close(SaveOptions.NO);}
})();
