// 충격 지형과 파편 원화. node와 @napi-rs/canvas로 재생성한다.
const {createCanvas}=require('@napi-rs/canvas'), fs=require('node:fs'),path=require('node:path')
const out=path.join(__dirname,'../Resources/Assets.xcassets/HSImpactTerrain.imageset')
fs.mkdirSync(out,{recursive:true})
const size=256,atlas=createCanvas(size*8,size*8), c=atlas.getContext('2d')
const {cos,sin,PI,pow,abs}=Math, turn=2*PI
let seed
const rand=()=>((seed=Math.imul(1664525,seed)+1013904223>>>0)/4294967296)
function poly(p,col){c.fillStyle=col;c.beginPath();p.forEach(([x,y],i)=>i?c.lineTo(x,y):c.moveTo(x,y));c.closePath();c.fill()}
function glow(x,y,w,h,col){
 c.save();c.translate(x,y);c.scale(w,h);const g=c.createRadialGradient(0,0,0,0,0,1)
 col.forEach((k,i)=>g.addColorStop(i/(col.length-1),k))
 c.fillStyle=g;c.fillRect(-1,-1,2,2);c.restore()
}
const amber=['#ffffe6','#ff921cee','#ff3c0060','#ff450000']
function rock(x,y,d,a,palette=['#28181b','#533631','#926351','#ffb15e']){
 c.save();c.translate(x,y);c.rotate(a);c.scale(d,d)
 const p=[[-1,.15],[-.46,-.62],[.1,-.82],[1,-.26],[.52,.64],[-.37,.72]]
 poly(p,palette[0]);poly([p[0],p[1],p[2],p[3],[.21,.17]],palette[1]);poly([p[1],p[2],p[3],[0,-.27]],palette[2]);poly([p[1],p[2],p[3],[.08,-.65]],palette[3]);c.restore()
}
function terrain(hot){
 if(!hot){
  glow(0,0,109,104,['#0c0710ff','#0e0710ed','#1a0a07b0','#190b0700'])
  for(let i=0;i<550;i++){let a=rand()*turn,d=20+rand()*86,r=1+rand()*7;glow(d*cos(a),d*sin(a),r*1.4,r,['#120a0e96','#16080800'])}
  for(let i=0;i<93;i++){let a=rand()*turn,d=47+rand()*28;rock(d*cos(a),d*sin(a),rand()*10+1,a+1.57)}
 }else{glow(0,0,89,86,['#ff661208','#ff5e0035','#ff370068','#ff370000'])}
 seed=10140+frame*44
 function fissure(x,y,a,n,w,b){
  for(let j=0;j<n;j++){
   let t=a+(rand()-.5)*1.28,d=5+rand()*7,u=x+cos(t)*d,v=y+sin(t)*d
   if(Math.hypot(u,v)>117)break
   let r=w*(1-j/n),dx=-sin(t)*r,dy=cos(t)*r
   let seg=(m,col)=>poly([[x+dx*m,y+dy*m],[u+dx*m*.64,v+dy*m*.64],[u-dx*m*.64,v-dy*m*.64],[x-dx*m,y-dy*m]],col)
   if(hot){seg(3,'#ff410048');seg(1.23,'#ff5900e0');seg(.48,'#ffe685')}
   else{seg(2.1,'#22120fdc');seg(1.25,'#08060c')}
   if(!b && rand()<.27)fissure(u,v,t+(rand()>.5?1:-1)*.94,4,1.4,true)
   x=u;y=v
  }
 }
 for(let i=0;i<12;i++){let a=(i+rand()*.76)*turn/12;fissure(cos(a)*12,sin(a)*12,a,7+Math.floor(rand()*7),2+rand()*2,false)}
 if(hot){
  for(let i=0;i<220;i++){const a=rand()*turn,d=29+rand()*69;glow(cos(a)*d,sin(a)*d,rand()*4+.2,rand()*3+.3,amber)}
  glow(0,0,36,32,['#ffffff','#ffc34e','#ff5400cc','#ff280000'])
  for(let i=0;i<62;i++){
   const a=rand()*turn,d=rand()*18
   glow(d*cos(a),d*sin(a),1+rand()*4,1+rand()*3,amber)
  }
 }else{
  for(let j=0;j<30;j++){
   const a=rand()*turn,d=rand()*16
   rock(d*cos(a),d*sin(a),1+rand()*4,a)
  }
 }
}
function flame(x,y,w,h,tilt){
 c.save();c.translate(x,y);c.rotate(tilt);c.scale(w,h)
 for(const [s,k] of [[1,'#ff340097'],[.74,'#ff7800ee'],[.46,'#ffe75b'],[.22,'#fffeeb']]){
  c.save();c.scale(s,s);c.fillStyle=k;c.beginPath();c.moveTo(-.54,0)
  c.bezierCurveTo(-1.3,-.41,.35,-.64,-.4,-1);c.bezierCurveTo(.78,-.74,-.04,-.32,.85,-.54);c.bezierCurveTo(.9,-.22,.68,.06,-.54,0);c.fill();c.restore()
 }
 c.restore()
}
let frame
for(let row=0;row<8;row++)for(frame=0;frame<8;frame++){
 c.save();c.translate((frame+.5)*size,(row+.5)*size);c.beginPath();c.rect(-126,-126,252,252);c.clip()
 seed=3303+frame*473+row*57
 if(row<2)terrain(row==1)
 if(row==2){
  for(let i=0;i<130;i++){
   const a=rand()*turn,d=rand(),x=cos(a)*d*94,y=sin(a)*d*55+sin(x*.05)*9
   glow(x,y,rand()*28+4,rand()*29+6,['#190f15ae','#30190900'])
  }
  for(let i=0;i<59;i++){
   const a=rand()*turn,d=rand(),x=cos(a)*d*101,y=sin(a)*d*69
   rock(x,y,rand()*6+.4,rand()*turn)
   glow(x,y,rand()*6+1,rand()*3+.6,amber)
  }
 }
 if(row==3){
  for(let j=0;j<6;j++){
   let s=rand()*14-7,d=rand()*42-21
   poly([[-116,d],[s,d-6],[115,d-3],[s,d+5]],'#ff4d0055')
   poly([[-96,d],[s,d-2],[108,d-3],[s,d+2]],'#ffad29b5')
  }
  for(let i=0;i<26;i++){
   let x=rand()*186-93,y=rand()*43-16+sin(x*.05)*13
   glow(x,y,19,31,['#ff7100a0','#fe310000'])
   flame(x,y+9,3+rand()*11,(rand()*63+8)*(1-abs(x)/147),.25+rand()*.89)
  }
  for(let i=0;i<97;i++)glow(rand()*206-103,rand()*82-71,1+rand()*3,1+rand()*3,amber)
 }
 if(row==4||row==5){
  const colors=[['#ffefbf','#ff8a28'],['#cff7ff','#64abff'],['#ffcf80','#ff6417'],['#eee5ff','#9c5cff'],['#e0ffae','#57d464'],['#ffffff','#ffbc4e'],['#efffff','#9de9ff'],['#fff3c3','#ff4313']][frame]
  let [bright,tint]=colors
  if(row==4){
   glow(0,0,75,75,[bright,tint+'83',tint+'1d',tint+'00'])
   for(let j=0;j<34;j++){
    c.save();c.rotate(rand()*turn);let l=10+rand()*107,b=rand()*5
    poly([[0,0],[l*.17,-b],[l,0],[l*.22,b]],j%3?tint+'bb':bright);c.restore()
   }
   glow(0,0,29,25,['#fff',bright,bright+'00'])
  }else for(let i=0;i<17;i++){
   let a=(rand()-.5)*2.65,d=22+rand()*75,x=d*cos(a),y=d*sin(a),r=rand()*9+1
   c.save();c.translate(x,y);c.rotate(a)
   if(frame==0||frame==4||frame==3){
    c.rotate(rand());poly([[-r*2,0],[0,-r*.94],[r*1.65,0],[1,r*.84]],tint);poly([[-r,0],[1,-r*.5],[r*1.4,0]],bright)
    if(frame==3)glow(0,0,15,12,[tint+'ba',tint+'00'])
   }else if(frame==2)rock(0,0,r,rand()*turn)
   else {poly([[-d*.47,0],[0,-1.7],[r,0],[0,1.7]],bright);glow(0,0,r*1.6,r,[bright,tint+'90',tint+'00'])}
   c.restore()
  }
 }
 if(row==6){
  for(let j=0;j<78;j++){let a=rand()*turn,d=29+rand()*73
   rock(d*cos(a),d*sin(a),rand()*9+.9,a+rand())}
 }
 if(row==7){
  for(let i=0;i<82;i++){let a=rand()*turn,d=67+rand()*24;glow(d*cos(a),d*sin(a),26,20,['#ff800066','#ff381000']);flame(d*cos(a),d*sin(a),3+rand()*7,rand()*31+6,a+1.55+rand()*.55)}
  for(let i=0;i<210;i++){let a=rand()*turn,d=30+rand()*89;glow(d*cos(a),d*sin(a),rand()*3+.2,rand()*3+.2,amber)}
 }
 c.restore()
}
fs.writeFileSync(path.join(out,'terrain.png'),atlas.toBuffer('image/png'))
fs.writeFileSync(path.join(out,'Contents.json'),JSON.stringify({images:[{idiom:'universal',filename:'terrain.png',scale:'1x'}],info:{author:'xcode',version:1}},null,2))
