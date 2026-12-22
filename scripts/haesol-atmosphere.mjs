// 외부 원화 없이 수식으로 생성하는 잔불, 광학 반사, 지면 흔적과 전투 보조음.
import fs from 'node:fs'
import zlib from 'node:zlib'
import {fileURLToPath} from 'node:url'
import path from 'node:path'
const base=fileURLToPath(new URL('../Resources/',import.meta.url))
const dir=path.join(base,'Assets.xcassets/HSAtmosphere.imageset')
fs.mkdirSync(dir,{recursive:true})
const {sin,cos,exp,sqrt,abs,max,min,PI}=Math
let seed=375
const random=()=>((seed=Math.imul(seed,1664525)+1013904223>>>0)/4294967296)
const size=128, side=size*8, row=side*4+1
const raw=Buffer.alloc(side*row)
for(let layer=0;layer<8;layer++) for(let f=0;f<8;f++){
  const a=PI*f/4
  for(let j=0;j<size;j++)for(let i=0;i<size;i++){
    const x=(i+.5)/64-1,y=(j+.5)/64-1,r=sqrt(x*x+y*y)
    const v=sin(x*8+sin(y*5+a)*1.7)+sin(y*13+cos(7*x-a))+0.4*cos(x*28+y*9+2*a)
    const n=v*.11+.075*(random()-.5)
    let u=0
    switch(layer){
      case 0: u=.71*exp(-4.4*r*r)+.55*exp(-34*r*r);break
      case 1: u=max(0,1-2.1*abs(y+.48*x)-abs(x))**.34; break
      case 2: u=max(0,1-r*1.1+n)*(.66+n);break
      case 3: u=exp(-420*(r-.78-.012*v)**2)*(.68+n)+exp(-1100*(r-.58)**2)*.25;break
      case 4: u=max(0,1-r*1.24+n)*.97;break
      case 5: u=exp(-4*r)*(.85+1.4*exp(-60*min(abs(x),abs(y))))+exp(-80*r*r);break
      case 6: {
        const wave=sin(y*109+2*sin(x*5+y*11+a)+sin(y*27-a)*4)
        const scatter=sin(y*267+x*4+sin(x*19+y*13-a))
        u=max(0,1-r*1.15)*max(0,.19+.59*wave+.44*scatter+1.18*n)*(.35+random()*.65)
        break
      }
      case 7: {
        const w=(y+1)*.39+.02
        const d=abs(x+.17*v*(1-y)), q=d/w
        u=max(0,1-q+n)*min(1,2.6*(1-y))*min(1,(y+1)*3.7)
        break
      }
    }
    const offset=(layer*size+j)*row+1+(f*size+i)*4
    raw.fill(255,offset,offset+3)
    raw[offset+3]=Math.round(255*min(1,max(0,u)*max(0,min(1,(1-r)*9))))
  }
}
function num(x){const b=Buffer.alloc(4);b.writeUInt32BE(x>>>0);return b}
function chunk(type,body){
  const v=Buffer.concat([Buffer.from(type),body])
  let c=-1
  for(const d of v){ c^=d;for(let k=0;k<8;k++)c=(c>>>1)^((c&1)?0xedb88320:0) }
  return Buffer.concat([num(body.length),v,num(~c)])
}
fs.writeFileSync(path.join(dir,'surface.png'),Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),chunk('IHDR',Buffer.concat([num(side),num(side),Buffer.from([8,6,0,0,0])])),chunk('IDAT',zlib.deflateSync(raw)),chunk('IEND',Buffer.alloc(0))]))
fs.writeFileSync(path.join(dir,'Contents.json'),JSON.stringify({images:[{idiom:'universal',scale:'1x',filename:'surface.png'}],info:{author:'xcode',version:1}},null,2))
function audio(key,length,tone){
  const rate=44100, count=Math.floor(rate*length)
  const b=Buffer.alloc(44+2*count)
  b.write('RIFF');b.writeUInt32LE(b.length-8,4);b.write('WAVEfmt ',8);b.writeUInt32LE(16,16)
  b.writeUInt16LE(1,20);b.writeUInt16LE(1,22);b.writeUInt32LE(rate,24);b.writeUInt32LE(rate*2,28)
  b.writeUInt16LE(2,32);b.writeUInt16LE(16,34);b.write('data',36);b.writeUInt32LE(count*2,40)
  let air=0,bass=0
  for(let i=0;i<count;i++){
    const t=i/rate, n=random()*2-1
    air+=.32*(n-air);bass+=.045*(air-bass)
    const w=tone(t,air,bass,n)*min(1,t*430,(length-t)*36)
    b.writeInt16LE(Math.round(21000*Math.tanh(w)),44+i*2)
  }
  fs.writeFileSync(path.join(base,key+'.wav'),b)
}
for(let i=0;i<3;i++){
  const k=1+i*.074
  audio('HSEdge'+i,.36,(t,a,b,n)=>.32*a*exp(-((t-.05)**2)/.0014)+(.105*sin(t*17750*k)+.046*sin(t*25570/k)+n*.15*exp(-36*t))*exp(-12*t))
  audio('HSFracture'+i,.57,(t,a,b)=>.43*sin(k*(t*335+18*(1-exp(-47*t))))*exp(-11*t)+1.3*b*exp(-5*t)+a*.56*exp(-27*t))
  audio('HSCinder'+i,.6,(t,a,b)=>1.33*b*exp(-3*t)+a*.57*(.7+.28*sin(109*t*k))*exp(-5*t))
}
audio('HSAscend',1.1,(t,a)=>[392,587,784,988,1175].reduce((s,f,i)=>s+(t>i*.052?.145*sin(t*f*2*PI)*exp(-4*(t-i*.052))*min(1,(t-i*.052)*120):0),0)+.18*a*sin(PI*t)**2)
audio('HSCollapse',1.45,(t,a,b)=>.56*sin(t*194+25*(1-exp(-19*t)))*exp(-3.9*t)+2.15*b*exp(-2.6*t)+.63*a*exp(-8*t)+.09*sin(2061*t)*exp(-4*t))
