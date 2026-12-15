#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-09-wedge-shaped-arch-stones
// Voussoir arch | deep limestone ring, keystone and bearing courses.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
precision highp float;
uniform vec2 uResolution;
out vec4 fragColor;
precision highp int;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
const float PI=3.14159265359, S=1.10, A=PI/15.;
float pixelSize;
struct Hit {float d; int id;};
Hit nearer(Hit a, Hit b){if(a.d<b.d)return a;return b;}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.11369,.13787));
    q+=dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float grainNoise(vec2 p){return .58*noise(p)+.29*noise(p*2.13+7.)+.13*noise(p*4.43-3.);}
float box3(vec3 p,vec3 c,vec3 h,float r){
    vec3 q=abs(p-c)-h+r;
    return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-r;
}
float slab(float d,float v,float h){
    vec2 q=vec2(d,abs(v)-h);
    return min(max(q.x,q.y),0.)+length(max(q,0.));
}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
// Chipped arrises. Limit the loss of material to the exposed edge.
float stone(float a,float b,float bevel){
    vec2 q=vec2(a,b)+bevel;
    return min(max(q.x,q.y),0.)+length(max(q,0.))-bevel;
}
Hit model(vec3 p){
    vec3 q=vec3(abs(p.x),p.y,abs(p.z));
    float x=q.x-1.25,z=q.z;
    vec2 v=q.xy-vec2(0,S);
    float r=length(v);
    Hit h=Hit(10.,0);
    if(p.y>S-.32){
        float a=atan(max(v.y,0.),v.x+.0000001);
        float i=min(6.,floor(a/A));
        vec2 local=rot(-(i+.5)*A)*v;
        float side=abs(local.y)*cos(A*.5)-local.x*sin(A*.5)+.005;
        int id=1+int(i)+(p.x<0.?8:0);
        float depth=.402+.005*sin(7.52*float(id));
        float wear=.008;
        if(z>.35 && z<.57 && r<1.63 && r>.86){
            vec2 uv=p.xy+vec2(.39,-.41)*p.z;
            wear+=.014*smoothstep(.49,.88,.64*noise(uv*28.)+.36*noise(uv*76.));
        }
        float wedge=max(side,max(.94-r,r-1.47));
        float d=stone(wedge,z-depth,wear);
        // Raised fascia, quarter-round drip and a narrow inner fillet.
        d=min(d,stone(max(side,abs(r-1.425)-.045),z-.47,wear));
        d=min(d,stone(side,length(vec2(r-1.35,z-.411))-.033,.006));
        d=min(d,stone(max(side,abs(r-.966)-.026),z-.426,.007));
        h=Hit(d,id);
        // Independent crown stone, so its projecting corners are visible
        // from either adjoining angular cell.
        float bed=q.x*cos(A*.5)-v.y*sin(A*.5)+.005;
        float key=max(bed,max(.907-r,r-1.555));
        float boss=stone(key,z-.495,wear);
        boss=min(boss,stone(max(bed,abs(r-1.50)-.055),z-.532,.008));
        boss=min(boss,stone(max(bed,abs(r-.946)-.039),z-.52,.008));
        h=nearer(h,Hit(boss,8));
        float lime=slab(max(max(.954-r,r-1.455),-v.y),z,.39);
        h=nearer(h,Hit(lime,60));
    }
    if(p.y<S+.45){
        int row=int(clamp(floor((q.y-.18)/.24),0.,2.));
        float y=.30+.24*float(row);
        vec3 b=vec3(x,p.y,z);
        float block=box3(b,vec3(0,y,0),vec3(.38,.115,.443),.009);
        h=nearer(h,Hit(block,20+row+(p.x<0.?3:0)));
        float lime=box3(b,vec3(0,.54,0),vec3(.36,.36,.427),.003);
        h=nearer(h,Hit(lime,60));
        float foot=box3(b,vec3(0,.09,0),vec3(.47,.09,.535),.009);
        foot=max(foot,.7071*(q.y+max(abs(x)-.47,z-.535)-.13));
        float cap=box3(b,vec3(0,1.043,0),vec3(.46,.057,.524),.008);
        float neck=box3(b,vec3(0,.943,0),vec3(.443,.043,.508),.006);
        neck=max(neck,.7071*(.96-q.y+max(abs(x)-.443,z-.508)));
        neck=min(neck,box3(b,vec3(0,.916,0),vec3(.402,.016,.465),.006));
        h=nearer(h,Hit(min(foot,min(cap,neck)),38+int(p.x<0.)));
    }
    // Bound the step across the vertical evaluation limits.
    if(p.y<=S-.32)h.d=min(h.d,S-p.y);
    if(p.y>=S+.45)h.d=min(h.d,p.y-S);
    return h;
}
bool interval(vec3 ro,vec3 rd,float margin,out float enter,out float leave){
    vec3 safeDir=mix(vec3(.000001),rd,greaterThan(abs(rd),vec3(.000001)));
    vec3 a=(vec3(-1.78,-.10,-.61)-margin-ro)/safeDir,b=(vec3(1.78,2.73,.66)+margin-ro)/safeDir;
    vec3 lo=min(a,b),hi=max(a,b);
    enter=max(0.,max(lo.x,max(lo.y,lo.z)));
    leave=min(hi.x,min(hi.y,hi.z));
    return leave>=enter;
}
vec3 surfaceNormal(vec3 p){
    float e=max(.00038,pixelSize*.18);
    const vec2 k=vec2(1.,-1.);
    return normalize(k.xyy*model(p+e*k.xyy).d+k.yyx*model(p+e*k.yyx).d+
                     k.yxy*model(p+e*k.yxy).d+k.xxx*model(p+e*k.xxx).d);
}
float shadow(vec3 p,vec3 l){
    float start,end;
    if(!interval(p,l,.6,start,end))return 1.;
    float t=max(.009,start),visible=1.;
    for(int i=0;i<55;i++){
        if(t>end)break;
        float d=model(p+l*t).d;
        if(d<.0006)return 0.;
        visible=min(visible,7.*d/t);
        t+=clamp(d*.89,.006,.48);
    }
    return smoothstep(.0,1.,visible);
}
// Three-dimensional grain follows the beds through the reveal.
float rock(vec3 p){
    p.xy=rot(.57)*p.xy;
    p.yz=rot(.94)*p.yz;
    float j=floor(p.z),f=fract(p.z);
    vec2 shift=vec2(5.,11.);
    return mix(noise(p.xy+j*shift),noise(p.xy+(j+1.)*shift),f*f*(3.-2.*f));
}
vec4 limestone(vec3 p,int id){
    float s=hash(vec2(float(id),5.));
    vec3 q=p+vec3(s*5.,s*2.,s);
    if(id<=15)q.xy=rot(PI*.5-A*(float(id)-.5))*p.xy+s*3.;
    float cloud=rock(q*6.);
    q.y+=.026*cloud+.007*rock(q*28.);
    float layer=rock(q*vec3(5.,44.,8.));
    float marl=rock(q*vec3(14.,121.,20.));
    float fleck=rock(q*60.);
    float grit=rock(q*197.);
    float pit=smoothstep(.65,.89,grit*.67+.33*fleck+.12*(layer-.5));
    float edge=min(abs(length(p.xy-vec2(0,S))-.94),abs(length(p.xy-vec2(0,S))-1.35));
    float chisel=noise(vec2(q.x*11.,q.y*146.+q.x*51.));
    float cut=smoothstep(.56,.86,chisel)*smoothstep(.385,.397,abs(p.z))*smoothstep(.05,.09,edge)*float(id<=15);
    vec3 tint=mix(vec3(.39,.275,.178),vec3(.66,.554,.411),s);
    if(id==8)tint=vec3(.67,.507,.324);
    if(id==60)tint=vec3(.24,.195,.15);
    tint*=.31+.43*cloud+.38*layer+.17*marl+.16*fleck+.18*grit-.44*pit-.11*cut;
    tint*=1.-.31*exp(-p.y*6.);
    return vec4(tint,.005*cloud+.003*layer+.0023*fleck+.0011*grit-.0021*pit-.00085*cut);
}
vec3 renderSample(vec2 uv){
    float phase=2.*PI*fract(uTime/3.);
    float yaw=.38*cos(phase-2.1),pitch=.227+.107*sin(phase-2.1);
    vec3 eye=vec3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
    vec3 right=vec3(cos(yaw),0,-sin(yaw)),up=cross(eye,right);
    vec3 target=uCamMode==1?vec3(0,2.27,.17):vec3(0,1.28,0);
    vec3 ro=target+eye*6.+uv.x*right+uv.y*up,rd=-eye;
    float floorT=-ro.y/rd.y;
    float t,end;bool found=false;Hit hit=Hit(1.,0);
    if(interval(ro,rd,0.,t,end)){
        for(int i=0;i<175;i++){
            if(t>min(floorT,end))break;
            hit=model(ro+t*rd);
            if(hit.d<.00028){found=true;break;}
            t+=hit.d*.78;
        }
    }
    vec3 p=ro+rd*(found?t:floorT),n=found?surfaceNormal(p):vec3(0,1,0);
    vec3 l=normalize(vec3(-.86,1.,.55));
    if(uLightMode==2)l=normalize(vec3(1.,.42,.14));
    if(uLightMode==3)l=normalize(vec3(-.49,.68,-.87));
    float vis=shadow(p+n*.003,l);
    if(!found){
        vec2 q=p.xz;
        float grit=grainNoise(q*2.7)+.24*noise(q*93.);
        float pool=exp(-.092*dot(q+vec2(.7,-.9),q+vec2(.7,-.9)));
        float contact=length(max(abs(vec2(abs(q.x)-1.25,q.y))-vec2(.47,.535),0.));
        return vec3(.058,.073,.083)*(.58+.66*grit)*(.21+.79*pool)*(.25+.75*vis)*(1.-.75*exp(-8.*contact));
    }
    float ao=1.;
    for(int j=1;j<=5;j++){
        float d=.014*float(j*j);
        ao-=.32*max(0.,1.-model(p+n*d).d/d)/sqrt(float(j));
    }
    ao=clamp(ao,.18,1.)*(1.-.45*exp(-p.y*16.));
    vec4 f=limestone(p,hit.id);
    vec3 a=normalize(cross(n,abs(n.y)<.8?vec3(0,1,0):vec3(1,0,0))),b=cross(n,a);
    float e=max(.0011,pixelSize*.59);
    float du=.5*(limestone(p+a*e,hit.id).w-limestone(p-a*e,hit.id).w);
    float dv=.5*(limestone(p+b*e,hit.id).w-limestone(p-b*e,hit.id).w);
    vec3 ns=normalize(n-(du*a+dv*b)/e);
    vec3 sky=vec3(.143,.181,.25)*(.83+.53*n.y);
    sky+=vec3(.075,.042,.019)*max(0.,-n.y);
    float rim=max(dot(ns,normalize(vec3(.58,.67,-.64))),0.);
    vec3 indirect=ao*(sky+vec3(.18,.21,.25)*rim);
    float spec=.036*pow(max(0.,dot(ns,normalize(l+eye))),12.);
    return f.rgb*indirect+(f.rgb+spec)*vec3(1.41,1.17,.89)*vis*max(dot(l,ns),0.)*smoothstep(-.035,.19,dot(l,n));
}
void main(){
    pixelSize=max(4.46/uResolution.x,3.35/uResolution.y)*(uCamMode==1?.402:1.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixelSize;
    // Stratify the pixel more finely when a bed joint is subpixel.
    int count=pixelSize>.006?6:2;
    vec3 c=vec3(0.);
    for(int k=0;k<count;k++){
        float f=(float(k)+.5)/float(count);
        vec2 j=count==2?vec2(f,1.-f):vec2(fract(f*2.5+.25),f);
        c+=renderSample(uv+(j-.5)*pixelSize);
    }
    c/=float(count);
    // Narkowicz filmic curve, see THIRD_PARTY_NOTICES.md.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
