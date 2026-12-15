(function(){
var out=File($.fileName).parent.fsName+"/", log=File(out+"dom.tsv"), pdfIndex=File(out+"pdf-index.tsv");
log.encoding="UTF-8";log.open("w");pdfIndex.encoding="UTF-8";pdfIndex.open("w");
function write(f,fields){f.writeln(fields.join("\t"));log.flush;}
function row(){write(log,[].slice.call(arguments));}
function safe(fn){try{return fn();}catch(e){return "error:"+e.number;}}
var doc, pdfDoc;
try{
row("version",app.version);
var fonts=app.fonts.everyItem().getElements(), font, langs=app.languagesWithVendors.everyItem().getElements(), wanted=[];
for(var i=0;i<fonts.length;i++)if(fonts[i].postscriptName==="KozMinPr6N-Regular"){font=fonts[i];break;}
for(var j=0;j<langs.length;j++){
 var lang=langs[j], attrs=[lang.name,safe(function(){return lang.languageName;}),safe(function(){return lang.hyphenationVendor;}),safe(function(){return lang.spellingVendor;}),safe(function(){return lang.hyphenationVendors.join(",");})];
 if(/dutch|nederland|オランダ|nl_NL/i.test(attrs.join(" ")))wanted.push(lang);
 row("language",attrs.join("\t"));
}
if(!font||!wanted.length)throw Error("Missing Dutch language or KozMinPr6N-Regular");
var dutch=wanted[1];
row("selected",dutch.name,safe(function(){return dutch.hyphenationVendor;}),safe(function(){return dutch.spellingVendor;}),font.postscriptName,font.version,font.location);
function newDoc(){
 var d=app.documents.add(false);
 d.documentPreferences.facingPages=false;
 d.viewPreferences.horizontalMeasurementUnits=MeasurementUnits.POINTS;
 d.viewPreferences.verticalMeasurementUnits=MeasurementUnits.POINTS;
 d.viewPreferences.textSizeMeasurementUnits=MeasurementUnits.POINTS;
 return d;
}
function style(d,on){
 var p=d.paragraphStyles.add({name:on?"Dutch auto":"Dutch manual",appliedFont:font,fontStyle:font.fontStyleName,pointSize:"10 pt",leading:"13 pt",appliedLanguage:dutch,justification:Justification.LEFT_ALIGN,hyphenation:on,hyphenateWordsLongerThan:4,hyphenateAfterFirst:2,hyphenateBeforeLast:2,hyphenateLadderLimit:0,hyphenateCapitalizedWords:true,hyphenateLastWord:true,hyphenateAcrossColumns:true});
 var composer=safe(function(){p.composer="$ID/HL Composer";return p.composer;});
 row("style",on,p.appliedLanguage.name,p.hyphenation,p.hyphenateWordsLongerThan,p.hyphenateAfterFirst,p.hyphenateBeforeLast,p.hyphenateLadderLimit,p.hyphenateLastWord,p.hyphenationZone,p.composer,composer);
 return p;
}
function set(frame,w,words,p){
 frame.geometricBounds=[40,50,155,50+w];frame.textFramePreferences.insetSpacing=0;
 var s=frame.parentStory; s.contents=words;
 if(s.contents!==words)throw Error("Input changed: "+words+" => "+s.contents);s.paragraphs[0].applyParagraphStyle(p,true);s.recompose();
 return s;
}
doc=newDoc();var frame=doc.pages[0].textFrames.add(), styles=[style(doc,true),style(doc,false)];
var samples=[["creeren","cre\u00ebren"],["creeren-manual","cre\u00ad\u00ebren"],["cafeetje","cafeetje"],["ministeriele","ministeri\u00eble"],["pianootje","pianootje"],["koosjer","koosjer"]];
var reps=[];
 var calibration=set(frame,75,"\u8a9e\u8a9e",styles[0]).lines[0].insertionPoints;
 row("physical_calibration",doc.viewPreferences.textSizeMeasurementUnits,calibration[1].horizontalOffset-calibration[0].horizontalOffset,calibration[2].horizontalOffset-calibration[1].horizontalOffset);
row("sample","auto","width","frame_overset","story_overset","lines","line_advances_pt","visible_end","display_font","actual_language","point","composer");
for(var a=0;a<styles.length;a++)for(var s=0;s<samples.length;s++){
 var seen={};
 for(var w=15;w<=75;w++){
   if(frame.isValid)frame.remove();frame=doc.pages[0].textFrames.add();
   var sample=samples[s], story=set(frame,w,sample[1],styles[a]), contents=[], advances=[];
   for(var k=0;k<frame.lines.length;k++){
     var l=frame.lines[k];
     contents.push(l.contents);advances.push(safe(function(){return Math.round((l.insertionPoints[-1].horizontalOffset-l.insertionPoints[0].horizontalOffset)*1000)/1000;}));
   }
   var key=contents.join("|");
   var c=story.characters[0], visible=frame.lines.length?safe(function(){return frame.lines[-1].insertionPoints[-1].index;}):0;
   row(sample[0],a===0,w,frame.overflows,story.overflows,key,advances.join(","),visible,c.appliedFont.postscriptName,c.appliedLanguage.name,c.pointSize,story.paragraphs[0].composer);
   if(w===20 || w===75 || (contents.length>1&&!seen[key]))reps.push([a,s,w,key,story.overflows]);
   seen[key]=true;
 }
}
pdfDoc=newDoc();var pStyles=[style(pdfDoc,true),style(pdfDoc,false)];
write(pdfIndex,["page","sample","auto","width","dom_lines","overset"]);
for(var r=0;r<reps.length;r++){
 var rep=reps[r], page=r===0?pdfDoc.pages[0]:pdfDoc.pages.add(LocationOptions.AT_END), f=page.textFrames.add();
 var info=samples[rep[1]];
 set(f,rep[2],info[1],pStyles[rep[0]]);
 write(pdfIndex,[r+1,info[0],rep[0]===0,rep[2],rep[3],rep[4]]);
}
pdfDoc.exportFile(ExportFormat.PDF_TYPE,File(out+"fixtures.pdf"),false);
}catch(e){row("error",e.line,e.number,e.message);}
finally{log.close();pdfIndex.close();if(pdfDoc&&pdfDoc.isValid)pdfDoc.close(SaveOptions.NO);if(doc&&doc.isValid)doc.close(SaveOptions.NO);}
})();
