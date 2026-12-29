const canvas = document.getElementById('game');
const ctx = canvas.getContext('2d');
const $ = id => document.getElementById(id);
let W=0,H=0,DPR=1;
function resize(){ DPR=Math.min(devicePixelRatio||1,2); W=innerWidth; H=innerHeight; canvas.width=W*DPR; canvas.height=H*DPR; ctx.setTransform(DPR,0,0,DPR,0,0); }
addEventListener('resize',resize); resize();

const keys={};
addEventListener('keydown',e=>{keys[e.key.toLower? e.key.toLower():e.key]=true;if(['ArrowUp','ArrowDown','ArrowLeft','ArrowRight',' '].includes(e.key))e.preventEvent?.();});
addEventListener('keyup',e=>{keys[e.key.toLower?e.key.toLower():e.key]=false;});

const controls={left:false,right:false,brake:false,throttle:false};
function bind(id,key){const el=$(id);for(const type of ['pointerdown','pointerenter'])el.addEventListener(type,e=>{if(type==='pointerenter'&&!el.matches(':active'))return; e.preventDefault?.(); controls[key]=true;});for(const type of ['pointerup','pointercancel','pointerleave'])el.addEventListener(type,e=>{controls[key]=false;});}
bind('left','left');bind('right','right');bind('brake','brake');bind('throttle','throttle');

const trackLength=8200;
let player={z:0,x:0,speed:0,steer:0,lap:1};
let opponents=[];
let startTime=0,raceStarted=false,finished=false,elapsed=0,last=performance.now();
let countdown=3, countdownTimer=0, particles=[];
let paused=false;
const names=['#34','#08','#77','#51','#19'];
for(let i=0;i<5;i++)opponents.push({z:(i+1)*-950-800,x:(i%2?-.55:.55)+(i%3-.8)*.15,speed:165+i*5,color:['#ff2e55','#28a6ff','#f6a900','#875cff','#3cf2a8'][i],lane:i%2?.55:-.55});

function curveAt(z){
  z=((z%trackLength)+trackLength)%trackLength;
  return Math.sin(z/900)*1.15+Math.sin(z/330)*.28+Math.sin(z/2100)*.45;
}
function roadWidth(z){return 4.1+Math.sin(z/1700)*.25}
function project(z, x, camZ, camX, camY, camPitch){
  const dz=z-camZ;
  if(dz<2)return null;
  const scale=1/dz;
  const roadX=(x-camX)*900*scale;
  const y=H*.58-camPitch*dz*.05 - camY*400*scale;
  return {x:W/2+roadX,y,scale};
}

function segmentDraw(z, camZ, camX, yBands){
  const dz=400;
  const nearZ=camZ+z;
  const farZ=nearZ+dz;
  const nearDist=Math.max(2,nearZ-camZ);
  const farDist=farZ-camZ;
  const sy=H*.58+(H*.42*(1-nearDist/1000));
  const fy=H*.58+(H*.42*(1-farDist/1000));
  if(fy>=sy)return;
  const curve=(curveAt(farZ)-curveAt(camZ));
  const nearW=Math.max(40,W*(roadWidth(nearZ)/(nearDist*.46+.5)));
  const farW=Math.max(10,W*(roadWidth(farZ)/(farDist*.46+.5)));
  const nx=W/2-curve*nearDist*.9-camX*nearW*.6;
  const fx=W/2-(curveAt(farZ)-curveAt(camZ))*farW*.7-camX*farW*.6;
  const n=z/dz|0;
  const stripe=Math.floor((nearZ/350)%2);
  const grass=n%2?'#17251f':'#132019';
  ctx.fillStyle=grass;ctx.fillRect(0,fy,W,sy-fy);
  const road=Math.floor(nearZ/170)%2?'#242933':'#20252d';
  ctx.fillStyle=road;ctx.beginPath();ctx.moveTo(nx-nearW/2,sy);ctx.lineTo(nx+nearW/2,sy);ctx.lineTo(fx+farW/2,fy);ctx.lineTo(fx-farW/2,fy);ctx.closePath();ctx.fill();
  ctx.strokeStyle=stripe?'#f1f3df':'#cbd1b7';ctx.lineWidth=Math.max(1,nearW*.018);ctx.beginPath();ctx.moveTo(nx-nearW*.46,sy);ctx.lineTo(fx-farW*.46,fy);ctx.moveTo(nx+nearW*.46,sy);ctx.lineTo(fx+farW*.46,fy);ctx.stroke();
  ctx.fillStyle=stripe?'#eaff00':'#65706a';
  ctx.beginPath();ctx.moveTo(nx-nearW*.505,sy);ctx.lineTo(nx-nearW*.47,sy);ctx.lineTo(fx-farW*.47,fy);ctx.lineTo(fx-farW*.515,fy);ctx.closePath();ctx.fill();
  ctx.beginPath();ctx.moveTo(nx+nearW*.47,sy);ctx.lineTo(nx+nearW*.505,sy);ctx.lineTo(fx+farW*.515,fy);ctx.lineTo(fx+farW*.47,fy);ctx.closePath();ctx.fill();
  ctx.strokeStyle='#cfd6d9';ctx.globalAlpha=.38;ctx.lineWidth=Math.max(1,nearW*.012);ctx.beginPath();ctx.moveTo(nx-nearW/2,sy);ctx.lineTo(fx-farW/2,fy);ctx.moveTo(nx+nearW/2,sy);ctx.lineTo(fx+farW/2,fy);ctx.stroke();ctx.globalAlpha=1;
}

function drawSky(){
  const g=ctx.createLinearGradient(0,0,0,H*.66);g.addColorStop(0,'#07111f');g.addColorStop(.55,'#182538');g.addColorStop(.86,'#d88b61');g.addColorStop(1,'#151921');ctx.fillStyle=g;ctx.fillRect(0,0,W,H*.62);
  ctx.fillStyle='#f6a875';ctx.globalAlpha=.7;ctx.beginPath();ctx.arc(W*.72,H*.16,45,0,Math.PI*2);ctx.fill();ctx.globalAlpha=1;
  ctx.fillStyle='#09101b';ctx.beginPath();ctx.moveTo(0,H*.49);for(let i=0;i<12;i++){let x=i*W/11;ctx.lineTo(x,H*(.38+(i%3)*.035));ctx.lineTo(x+W/22,H*.49);}ctx.lineTo(W,H*.49);ctx.closePath();ctx.fill();
  ctx.fillStyle='#101827';ctx.fillRect(0,H*.49,W,H*.13);
  for(let i=0;i<25;i++){let x=((i*137)%W);let bh=14+(i*23)%70;ctx.fillStyle=i%3?'#111823':'#19202c';ctx.fillRect(x,H*.49-bh,5+bh*.12,bh);ctx.fillStyle='#d9a85a';ctx.globalAlpha=.25;ctx.fillRect(x+3,H*.49-bh+8,2,2);ctx.globalAlpha=1;}
}
function drawRoad(){
  ctx.fillStyle='#0b1520';ctx.fillRect(0,H*.58,W,H*.42);
  for(let z=900;z>=0;z-=70){segmentDraw(z,player.z,player.x,[])}
}

function drawCar(x,y,scale,color,playerCar=false){
  const s=Math.max(.25,scale)*Math.min(W,H)*.00072;
  ctx.save();ctx.translate(x,y);ctx.scale(s,s);
  ctx.rotate(playerCar?-player.steer*.035:0);
  ctx.fillStyle='#020308';ctx.fillRect(-78,18,156,32);ctx.fillStyle='#06080c';ctx.fillRect(-85,-4,170,92);
  ctx.fillStyle=color;ctx.beginPath();ctx.moveTo(-70,76);ctx.lineTo(-62,18);ctx.lineTo(-38,-42);ctx.lineTo(38,-42);ctx.lineTo(62,18);ctx.lineTo(70,76);ctx.closePath();ctx.fill();
  const shine=ctx.createLinearGradient(-50,-40,40,70);shine.addColorStop(0,'#ffffff55');shine.addColorStop(.38,'#ffffff08');shine.addColorStop(.7,'#00000055');shine.addColorStop(1,'#ffffff22');ctx.fillStyle=shine;ctx.fill();
  ctx.fillStyle='#07101a';ctx.beginPath();ctx.moveTo(-42,-35);ctx.lineTo(42,-35);ctx.lineTo(54,18);ctx.lineTo(-54,18);ctx.closePath();ctx.fill();
  ctx.fillStyle='#9db3bd';ctx.globalAlpha=.18;ctx.beginPath();ctx.moveTo(-35,-31);ctx.lineTo(35,-31);ctx.lineTo(42,-8);ctx.lineTo(-42,-8);ctx.closePath();ctx.fill();ctx.globalAlpha=1;
  ctx.fillStyle='#05070a';ctx.fillRect(-73,64,30,12);ctx.fillRect(43,64,30,12);ctx.fillStyle=playerCar?'#ff2d55':'#ff203e';ctx.fillRect(-62,43,22,7);ctx.fillRect(40,43,22,7);ctx.fillStyle='#dfff00';ctx.fillRect(-9,54,18,5);
  if(playerCar){ctx.fillStyle='#dfff00';ctx.globalAlpha=.35;ctx.fillRect(-58,78,116,18);ctx.globalAlpha=1;}
  ctx.restore();
}

function drawObjects(){
  const list=[];
  for(let i=0;i<opponents.length;i++){
    let oz=opponents[i].z-player.z;if(oz<0)oz+=trackLength;
    if(oz>20&&oz<2600)list.push({type:'car',z:oz,x:opponents[i].x,obj:opponents[i]});
  }
  list.sort((a,b)=>b.z-a.z);
  for(const o of list){
    const dz=o.z;const sy=H*.58+(H*.42*(1-dz/1000));
    const roadW=W*(roadWidth(player.z+dz)/(dz*.46+.5));
    const curve=(curveAt(player.z+dz)-curveAt(player.z));
    const x=W/2-roadW*.6*player.x-roadW*.5*o.x-curvefix(curve,dz);
    const s=260/dz;
    drawCar(x,sy,s,o.obj.color,false);
  }
}
function curvefix(curve,dz){return curve*dz*.9}

function drawParticles(){for(const p of particles){ctx.fillStyle=p.c;ctx.globalAlpha=p.a;ctx.fillRect(p.x,p.y,p.size,p.size);ctx.globalAlpha=1;p.y+=p.vy;p.x+=p.vx;p.a-=.035;}particles=particles.filter(p=>p.a>0);}

function update(dt){
  if(!raceStarted||paused)return;
  const throttle=controls.throttle||keys.arrowup||keys.w;
  const brake=controls.brake||keys.arrowdown||keys.s;
  const left=controls.left||keys.arrowleft||keys.a;
  const right=controls.right||keys.arrowright||keys.d;
  if(throttle)player.speed+=90*dt;else player.speed-=22*dt;
  if(brake)player.speed-=145*dt;
  player.speed=Math.max(0,Math.min(248,player.speed));
  const steer=(right?1:0)-(left?1:0);
  player.steer+=((steer||0)-player.steer)*Math.min(1,dt*7);
  player.x+=player.steer*dt*(.55+player.speed/190);
  const roadCenter=curveAt(player.z);
  player.x+=(roadCenter*.018-player.x*.012)*dt;
  if(Math.abs(player.x)>1.18){player.speed-=210*dt;if(Math.random()<.45)particles.push({x:W/2+player.x*W*.28,y:H*.78,c:'#d7d1be',size:2+Math.random()*4,vx:(Math.random-.5)*80,vy:20+Math.random()*50,a:.8});}
  player.x=Math.max(-1.5,Math.min(1.5,player.x));
  player.z=(player.z+player.speed*dt*3.6)%trackLength;
  if(player.z<player.speed*dt*3.6&&raceStarted){player.lap++;if(player.lap>3)finishRace();}
  for(const o of opponents){o.z=(o.z+o.speed*dt*3.6)%trackLength;let rel=o.z-player.z;if(rel<0)rel+=trackLength;if(rel<70&&Math.abs(o.x-player.x)<.22&&player.speed>120)player.speed*=.92;}
  elapsed=(performance.now()-startTime)/1000;
}

function finishRace(){finished=true;raceStarted=false;$('finish').classList.add('show');$('finishTime').textContent=formatTime(elapsed);}
function formatTime(s){const m=Math.floor(s/60),sec=Math.floor(s%60),cs=Math.floor((s%1)*100);return `${String(m).padStart(2,'0')}:${String(sec).padStart(2,'0')}.${String(cs).padStart(2,'0')}`}

function updateHud(){
  $('speed').textContent=String(Math.round(player.speed)).padStart(3,'0');
  $('gear').textContent=player.speed<45?1:player.speed<78?2:player.speed<116?3:player.speed<155?4:player.speed<205?5:6;
  $('rpm').style.width=(20+(player.speed%45)/45*80)+'%';$('lap').textContent=Math.min(player.lap,3);
  const pos=1+opponents.filter(o=>{let rz=o.z-player.z;if(rz<0)rz+=trackLength;return rz<0}).length;
  $('pos').textContent=Math.min(pos,6);
}

function frame(now){const dt=Math.min(.033,(now-last)/1000);last=now;
  if(!raceStarted&&!finished&&!paused){countdownTimer+=dt;if(countdownTimer>=1){countdownTimer-=1;countdown--;if(countdown<=0){$('countdown').textContent='GO';raceStarted=true;startTime=performance.now();setTimeout(()=>$('countdown').classList.add('hide'),700);}else $('countdown').textContent=String(countdown);} }
  update(dt);drawSky();drawRoad();drawObjects();
  const steerTilt=player.steer*4;ctx.save();ctx.translate(-steerTilt,0);drawCar(W/2,H*.84,1.65,'#dce4e7',true);ctx.restore();drawParticles();updateHud();requestAnimationFrame(frame);
}

$('restart').addEventListener('click',()=>{player={z:0,x:0,speed:0,steer:0,lap:1};opponents=[];for(let i=0;i<5;i++)opponents.push({z:(i+1)*-950-800,x:(i%2?-.55:.55)+(i%3-.8)*.15,speed:165+i*5,color:['#ff2e55','#28a6ff','#f6a900','#875cff','#3cf2a8'][i],lane:i%2?.55:-.55});finished=false;raceStarted=false;countdown=3;countdownTimer=0;$('countdown').textContent='3';$('countdown').classList.remove('hide');$('finish').classList.remove('show');});
requestAnimationFrame(frame);
