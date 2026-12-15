#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-07-standing-seam-metal-fold
// Double-lock standing seam | folded zinc, concealed cleat and eave cutaway.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
out vec4 fragColor;

const float PI=3.14159265359;
const float GROUND=0.;
float pixelSize;

struct Hit {float d; int id;};
struct Finish {vec3 pigment; float roughness; float metallic; float relief;};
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
float strip(vec2 p,vec2 a,vec2 b){
    vec2 e=b-a;
    return length(p-a-e*clamp(dot(p-a,e)/dot(e,e),0.,1.));
}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float cylinderY(vec3 p,float radius,float halfHeight){return slab(length(p.xz)-radius,p.y,halfHeight);}
Finish finish(vec3 pigment,float rough,float metal,float relief){
    return Finish(clamp(pigment,.006,1.),rough,metal,relief);
}
// g.x follows the fibres. A single distorted log volume is sampled on all cuts.
Finish wood(vec3 g,vec3 n,vec3 lightWood,vec3 lateWood,float seed){
    g+=vec3(.71*seed,.23*seed,.09*seed);
    // Swept fibres converge around a branch axis, then straighten along the board.
    vec2 branch=vec2((g.x-.95-seed*.15)*.70,(g.y-.18)*1.9);
    float knot=exp(-2.5*dot(branch,branch));
    float sweep=.11*sin(g.x*.87+seed)+.049*g.x+.084*knot*sin(g.y*4.1);
    g.z+=.26*knot+.049*g.x+.035*sin(g.x*2.3+g.y);
    vec2 section=vec2(g.y+sweep,g.z+.86+.065*sin(g.x*.85)) * vec2(1.,.85);
    float radius=length(section)+.013*noise(section*3.)+.002*noise(section*18.);
    float variation=grainNoise(vec2(g.x*.48,radius*2.6)+seed);
    float cycle=radius*20.3+.59*sin(radius*9.)+.67*variation+.17*noise(vec2(radius*32.,g.x*.9));
    float growth=fract(cycle);
    float late=smoothstep(.58,.91,growth)*(1.-smoothstep(.91,1.,growth));
    float resolve=1.-smoothstep(.018,.065,pixelSize);
    float ray=atan(section.y,section.x+.000001);
    float figure=grainNoise(vec2(g.x*.81, radius*21.7));
    float capillary=noise(vec2(g.x*12.+.7*sin(radius*27.), radius*152.+variation*2.));
    float fineFibre=grainNoise(vec2(g.x*4.2+seed,radius*121.+variation*4.));
    float curling=noise(vec2(g.x*1.7,radius*37.))+noise(vec2(g.x*2.9,radius*71.));
    float vessel=smoothstep(.68,.91,capillary)*(.42+.58*smoothstep(.52,.9,growth));
    vec3 c=mix(lightWood,lateWood,.115+.31*figure+(.14+.175*abs(n.x))*late*resolve);
    c*=.81+.17*variation+.10*figure+.11*fineFibre+.045*(curling-1.);
    c*=1.-.13*knot*smoothstep(.40,.85,noise(vec2(g.x*12.,radius*24.)));
    float end=abs(n.x);
    // Vessel mouths are short elliptical pores on the transverse cut.
    vec2 poreCell=section*vec2(113.,82.);
    vec2 cell=floor(poreCell);
    vec2 center=.25+.50*vec2(hash(cell+seed),hash(cell+seed+18.));
    float poreRadius=length((fract(poreCell)-center)*vec2(.86,1.26));
    float pores=1.-smoothstep(.09,.27+min(.16,10.*pixelSize),poreRadius);
    c*=1.-resolve*(.105*vessel+.21*end*pores*(.35+.65*late));
    c*=1.-end*(.065+.08*late);
    float medullary=smoothstep(.80,.92,noise(vec2(ray*38.,radius*4.+.4*g.x)));
    c+=lightWood*.073*medullary*(.35+.65*end);
    return finish(c,.39+.13*end+.08*vessel,0.,.055*late+.075*vessel+.08*fineFibre);
}
// Working section. All three crowns share the same tangent points.
const float deck=.395, g=.011, web=-.87;
float hood(vec2 a,float r,float endY){
    vec2 q=vec2(abs(a.x-.0925)-.0175,a.y-.565);
    float d=length(max(q,0.))+min(0.,max(q.x,q.y))-r;
    return max(abs(d),min(a.x-.0925,endY-a.y));
}
float heel(vec2 p,float r){
    vec2 q=vec2(p.x,-p.y)+r;
    return abs(length(max(q,0.))+min(max(q.x,q.y),0.)-r);
}
float outer(vec2 a){
    float foot=heel(a,.047);
    float crown=hood(a,.075,.412);
    // U return around the short leaf. Trim the inside tongue below the crown.
    vec2 b=vec2(a.x-.1375,min(0.,a.y-.412));
    float hem=max(abs(length(b)-.0475),min(a.y-.412,a.x-.1375));
    hem=max(hem,a.y-.505);
    return min(max(foot,a.y-.36),min(max(crown,.25-a.y),hem))-g;
}
float inner(vec2 a){
    float foot=heel(vec2(.05-a.x,a.y),.045);
    return min(max(foot,a.y-.36),max(hood(a,.025,.457),.25-a.y))-g;
}
float slice(float d,float z,float endZ){
    return slab(d+.002,z+.5*(1.31-endZ),.5*(1.31+endZ)-.002)-.002;
}
Hit model(vec3 p){
    float i=clamp(floor((p.x+2.04)/1.02),0.,3.);
    float board=box3(p,vec3(-1.53+i*1.02,deck*.5,0),vec3(.504,deck*.5,1.38),.009);
    vec3 c=p-vec3(web,deck,.633);
    float pocket=box3(c,vec3(.24,0,0),vec3(.23,.018,.590),.001);
    Hit h=Hit(max(board,-pocket),6+int(i));
    if(p.y<.18)return h;
    float x=p.x-web;
    float dist=min(abs(x),abs(x-1.69));
    float rise=.008*smoothstep(.18,.58,dist)*(.5+.5*sin(p.x*7.2+p.z*3.5+.5*sin(6.*p.z)));
    vec2 a=vec2(x,p.y-deck-g-rise),b=a-vec2(1.69,0);
    float left=max(outer(a),-2.013-p.x);
    left=max(left,min(p.z-(.48-.23*uOpen),a.y-.15));
    h=nearer(h,Hit(slice(left,p.z,1.26),1));
    float mid=min(max(inner(a),x-.99),max(outer(b),.88-x));
    h=nearer(h,Hit(slice(mid,p.z,.83-.16*uOpen),2));
    h=nearer(h,Hit(slice(max(inner(b),p.x-2.013),p.z,.83-.16*uOpen),3));
    float clip=max(heel(vec2(.025-c.x,c.y+.009),.025),max(c.x-.465,c.y-.34));
    clip=min(clip,max(hood(vec2(c.x,c.y-g),.050,.437),.23-c.y));
    clip=max(clip,min(p.z-(.663-.20*uOpen),c.y-.272));
    clip=slab(clip-.008,c.z,.585)-.001;
    vec3 s=c-vec3(.29,0,.423);
    float bore=length(s.xz);
    clip=max(clip,.047-bore);
    h=nearer(h,Hit(clip,4));
    float head=cylinderY(s-vec3(0,.011,0),.094,.008)-.003;
    float shank=cylinderY(s+vec3(0,.095,0),.045,.097);
    s.xz=rot(.34)*s.xz;
    vec3 slot=vec3(max(abs(s.x),abs(s.z)),s.y,min(abs(s.x),abs(s.z)));
    float drive=box3(slot,vec3(0,.023,0),vec3(.056,.015,.011),.003);
    h.d=max(h.d,-cylinderY(s+vec3(0,.095,0),.045,.097));
    return nearer(h,Hit(max(min(head,shank),-drive),5));
}
bool interval(vec3 ro,vec3 rd,float margin,out float enter,out float leave){
    vec3 safeDir=mix(vec3(.000001),rd,greaterThan(abs(rd),vec3(.000001)));
    vec3 a=(vec3(-2.15,-.10,-1.65)-margin-ro)/safeDir,b=(vec3(2.09,1.12,1.49)+margin-ro)/safeDir;
    vec3 lo=min(a,b),hi=max(a,b);
    enter=max(0.,max(lo.x,max(lo.y,lo.z)));
    leave=min(hi.x,min(hi.y,hi.z));
    return leave>=enter;
}
vec3 surfaceNormal(vec3 p){
    float e=max(.0007,pixelSize*.12);
    vec2 k=vec2(1.,-1.)*e;
    return normalize(k.xyy*model(p+k.xyy).d+k.yyx*model(p+k.yyx).d+
                     k.yxy*model(p+k.yxy).d+k.xxx*model(p+k.xxx).d);
}
float shadow(vec3 p,vec3 l){
    float start,end;
    if(!interval(p,l,.95,start,end))return 1.;
    float t=max(.004,start),visible=1.;
    for(int i=0;i<76;i++){
        if(t>end)break;
        float d=model(p+l*t).d;
        if(d<.001)return 0.;
        visible=min(visible,6.0*d/max(.025,t));
        t+=clamp(d*.9,.001,.48);
    }
    return smoothstep(.0,1.,visible);
}
float occlusion(vec3 p,vec3 n){
    float blocked=0.,w=1.;
    for(int i=1;i<=4;i++){
        float d=.038*float(i*i);
        blocked+=w*max(0.,(d-model(p+n*d).d)/d);
        w*=.54;
    }
    return clamp(1.-.43*blocked,.28,1.);
}
float sq(float x){return x*x;}
vec3 lighting(vec3 p,vec3 r,float blur){
    vec3 w=normalize(r+.36*p);
    float a=w.x+.28*w.z+.12*w.y;
    vec3 env=mix(vec3(.052,.057,.064),vec3(.16,.22,.31),smoothstep(-.4,.86,w.y));
    env+=vec3(1.75,1.94,2.1)*exp(-sq((a+.52)/(.139+blur)))*smoothstep(-.04,.52,w.y);
    env+=vec3(1.35,1.18,.92)*exp(-sq((a-.31)/(.053+blur)));
    env+=vec3(.85,.94,1.1)*exp(-sq((w.y+.31*w.z+.15)/(.039+blur)));
    env+=vec3(2.,1.88,1.72)*exp(-sq((w.y-.83)/(.045+blur)))*smoothstep(-.8,.3,w.z);
    return env;
}
vec3 render(vec2 uv){
    float phase=6.2831853*fract(uTime/3.)-1.52;
    float yaw=.254+.216*sin(phase),elev=.511+.136*cos(phase);
    vec3 v=vec3(sin(yaw)*cos(elev),sin(elev),cos(yaw)*cos(elev));
    vec3 side=vec3(cos(yaw),0,-sin(yaw)),up=cross(v,side);
    vec3 aim=uCamMode==1?vec3(-.73,.686,.795):vec3(0,.44,0.);
    vec3 ro=aim+6.*v+side*uv.x+up*uv.y;
    float t,farT;
    Hit h=Hit(1.,0);
    bool hit=false;
    if(interval(ro,-v,.0,t,farT)){
        for(int k=0;k<196;k++){
            if(t>farT)break;
            h=model(ro-v*t);
            if(h.d<.00022){hit=true;break;}
            t+=h.d*.95;
        }
    }
    vec3 p=ro-v*(hit?t:ro.y/v.y);
    vec3 n=hit?surfaceNormal(p):vec3(0,1,0);
    vec3 l=normalize(vec3(-.85,1.,.56));
    if(uLightMode==2)l=normalize(vec3(-1,.32,.12));
    if(uLightMode==3)l=normalize(vec3(.4,.77,-1));
    float vis=shadow(p+.002*n,l);
    float ao=occlusion(p,n);
    float nl=max(0.,dot(n,l))*vis;
    if(!hit){
        float pool=exp(-.095*dot(p.xz+vec2(1.,.4),p.xz+vec2(1.,.4)));
        return vec3(.055,.071,.085)*(.38+pool)*(.30+.70*vis)*ao*(.67+.47*grainNoise(p.xz*4.)+.18*noise(p.xz*170.));
    }
    if(h.id>=6){
        Finish f=wood(p.zyx,n.zyx,vec3(.71,.498,.318),vec3(.29,.135,.059),float(h.id));
        float saw=noise(vec2(p.x*5.+p.y*3.,p.y*152.))-.5;
        float fiber=noise(vec2(p.x*196.,p.z*4.))-.5;
        float tooth=noise(p.xy*191.)-.5;
        return (1.+abs(n.z)*(.19*saw+.28*tooth)+abs(n.y)*.25*fiber)*f.pigment*f.pigment*(.21*ao+nl*vec3(1.24,1.08,.95))*ao;
    }
    vec2 st=vec2(p.x+p.y*.889,p.z+.07*p.y)+float(h.id)*7.;
    if(h.id==5) st=vec2(length(p.xz-vec2(web+.29,1.056)),p.z);
    float brush=noise(st*vec2(167,3.9))-.5;
    float patina=grainNoise(st*vec2(5.,3.));
    float fleck=noise(st*179.)-.5;
    float oxide=smoothstep(.42,.77,patina+.15*fleck+.14*brush);
    float cut=smoothstep(.53,.9,n.z);
    float burnish=smoothstep(.90,1.04,p.y);
    vec3 tint=mix(vec3(.35,.47,.565),vec3(.19,.24,.27),oxide);
    tint=mix(tint,vec3(.65,.7,.73),max(cut,.47*burnish));
    if(h.id>=4)tint=vec3(.66,.59,.45);
    vec3 ripple=vec3(brush*.032+.023*fleck,0.,.016*(patina-.5)+.019*fleck);
    vec3 ns=normalize(n+ripple*(1.-.85*cut));
    vec3 r=reflect(-v,ns);
    float blur=mix(.072+.105*oxide,.035,max(cut,burnish));
    vec3 env=lighting(p,r,blur);
    float blocked=1.;
    if(p.y<.45 && n.y>.96){
        // Project the reflected cone onto the near face of each standing rib.
        for(int k=0;k<2;k++){
            float dx=web+1.69*float(k)+(r.x<0.?.05:0.)-p.x;
            float d=dx/((r.x<0.?-1.:1.)*max(.0001,abs(r.x)));
            if(d>0.){
                vec3 q=p+r*d;
                float w=.052+d*blur*1.55;
                float edge=max(max(-1.31-q.z,q.z-.83+.16*uOpen),q.y-1.018);
                blocked=min(blocked,smoothstep(-w,w,edge));
            }
        }
    }else
    for(int k=1;k<=6;k++){
        float d=.026*float(k*k);
        blocked=min(blocked,smoothstep(-.06,.19,model(p+n*.003+r*d).d/d));
    }
    env=mix(vec3(.084,.106,.134),env,blocked);
    float f=pow(1.-clamp(dot(ns,v),0.,1.),5.);
    vec3 col=(mix(tint,vec3(.94),f)*env*(.39+.61*vis)+tint*(.045+.13*nl))*ao*ao;
    return (col+cut*vec3(.26,.255,.235)*ao)*(.96+.19*brush+.22*fleck+.13*(patina-.5));
}
void main(){
    pixelSize=uCamMode==1?(1.+.20*uOpen)*max(1.58/uResolution.x,1.17/uResolution.y):max(5.35/uResolution.x,3.36/uResolution.y);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixelSize;
    vec2 j=vec2(.24,-.21)*pixelSize;
    vec3 c=.5*(render(uv-j)+render(uv+j));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
