#version 300 es
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-11-interleaved-hinge-knuckles
// Five-knuckle butt hinge | unseated wood screw and drawn steel pin.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
precision highp float;
precision highp int;
uniform int uLightMode;
uniform int uCamMode;
uniform float uOpen;
uniform float uTime;
float opening;
mat2 swing;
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
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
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
    float radius=length(section);
    float variation=grainNoise(vec2(g.x*.48,radius*2.6)+seed);
    float cycle=radius*10.3+.59*sin(radius*9.)+.67*variation+.17*noise(vec2(radius*32.,g.x*.9));
    float growth=fract(cycle);
    float late=smoothstep(.58,.91,growth)*(1.-smoothstep(.91,1.,growth));
    float resolve=1.-smoothstep(.018,.065,pixelSize);
    float ray=atan(section.y,section.x+.000001);
    float figure=grainNoise(vec2(g.x*.81, radius*21.7));
    float capillary=noise(vec2(g.x*12.+.7*sin(radius*27.), radius*152.+variation*2.));
    float fineFibre=grainNoise(vec2(g.x*4.2+seed,radius*121.+variation*4.));
    float curling=noise(vec2(g.x*1.7,radius*37.))+noise(vec2(g.x*2.9,radius*71.));
    float vessel=smoothstep(.68,.91,capillary)*(.42+.58*smoothstep(.52,.9,growth));
    vec3 c=mix(lightWood,lateWood,.115+.31*figure+(.12+.10*abs(n.x))*late*resolve);
    c*=.81+.17*variation+.10*figure+.11*fineFibre+.045*(curling-1.);
    c*=1.-.13*knot*smoothstep(.40,.85,noise(vec2(g.x*12.,radius*24.)));
    float end=abs(n.x);
    // Vessel mouths are short elliptical pores on the transverse cut.
    vec2 poreCell=section*vec2(113.,82.);
    vec2 cell=floor(poreCell);
    vec2 center=.25+.50*vec2(hash(cell+seed),hash(cell+seed+18.));
    float poreRadius=length((fract(poreCell)-center)*vec2(.86,1.26));
    float pores=1.-smoothstep(.09,.27+min(.16,10.*pixelSize),poreRadius);
    c*=1.-resolve*(.31*vessel+.37*end*pores*(.35+.65*late));
    c*=1.-end*(.065+.08*late);
    float medullary=smoothstep(.80,.92,noise(vec2(ray*38.,radius*4.+.4*g.x)));
    c+=lightWood*.073*medullary*(.35+.65*end);
    return finish(c,.39+.13*end+.08*vessel,0.,.055*late+.075*vessel+.08*fineFibre);
}
// Coordinates relative to the hinge axis. Positive x runs outward on either leaf.
vec3 local(vec3 p,int side){
    p.y-=.70;
    if(side==1)p.xy=swing*p.xy;
    else p.x=-p.x;
    return p;
}
vec3 screwCoord(vec3 q){
    float row=clamp(round(q.z/.92),-1.,1.);
    return q-vec3(.601+.399*abs(row),0.,row*.92);
}
Hit model(vec3 p){
    float rho=length(p.xy-vec2(0,.70));
    float pin=slab(rho-.085,p.z-.125,1.451)-.006;
    float cap=slab(rho-.137,p.z-1.591,.017)-.014;
    cap=max(cap,p.z-1.622+.40*rho*rho);
    Hit hit=Hit(min(pin,cap),7);
    for(int side=0;side<2;side++){
        vec3 q=local(p,side);
        vec3 s=screwCoord(q);
        float r=length(s.xz);
        float timber=box3(q,vec3(.86,-.445,0),vec3(.681,.255,1.513),.023);
        float plate=box3(q,vec3(.827,-.14,0),vec3(.592,.05,1.34),.014);
        if(r<.19){
            // Straight clearance land, 90 degree seat and broken outer lip.
            float seat=max(.066,.221+s.y);
            float hole=max(.066-r,(min(.135,seat)-r)*.707107);
            plate=max(plate,hole);
            timber=max(timber,min(.042-r,s.y+.636));
        }
        hit=nearer(hit,Hit(timber,side+1));
        float lane=2.*clamp(round(q.z/1.08),-1.,1.);
        // Odd lanes straddle zero.
        if(side==1)lane=q.z<0.?-1.:1.;
        float z=q.z-.54*lane;
        float sleeve=slab(rho-.189,z,.249)-.012;
        float web=box3(vec3(q.xy,z),vec3(.20,-.14,0),vec3(.14,.05,.261),.012);
        float lug=max(min(web,sleeve),.096-rho);
        hit=nearer(hit,Hit(min(plate,lug),3+side));
        float lift=(side==1 && q.z>.46)?.262:0.;
        float y=s.y-lift;
        float screw=max(r-.126,max(-.625-y,y+.073));
        if(screw<hit.d){
            float top=-.076-.69*r*r;
            float head=max(max(r-.123,(r-.221-y)*.707107),max(-.177-y,y-top));
            float index=round(q.z/.92);
            vec2 drive=rot(.39+1.17*index+float(side)*1.31)*s.xz;
            float slot=box3(vec3(drive,y),vec3(0.,0.,-.066),vec3(.15,.016,.052),.003);
            head=max(head,-slot);
            float stem=slab(r-.040,y+.38,.231);
            if(r<.16 && y<-.146){
                float helix=y/.042+atan(s.z,s.x+.000001)/(2.*PI);
                float ridge=.019*max(0.,1.-3.2*abs(fract(helix)-.5));
                stem=min(stem,max((r-.040-ridge)*.54,max(y+.18,-.60-y)));
            }
            stem=max(stem,r-.51*(y+.623));
            hit=nearer(hit,Hit(min(head,stem),5+side));
        }
    }
    return hit;
}
// Bounds limit intersection work and preserve silhouette detail against the floor.
bool interval(vec3 ro,vec3 rd,float margin,out float enter,out float leave){
    vec3 safeDir=mix(vec3(.000001),rd,greaterThan(abs(rd),vec3(.000001)));
    vec3 a=(vec3(-1.7,-.10,-1.7)-margin-ro)/safeDir,b=(vec3(1.95,2.08,1.87)+margin-ro)/safeDir;
    vec3 lo=min(a,b),hi=max(a,b);
    enter=max(0.,max(lo.x,max(lo.y,lo.z)));
    leave=min(hi.x,min(hi.y,hi.z));
    return leave>=enter;
}
vec3 surfaceNormal(vec3 p){
    float e=max(.0007,pixelSize*.12);
    vec2 k=vec2(1.,-1.);
    return normalize(k.xyy*model(p+k.xyy*e).d+k.yyx*model(p+k.yyx*e).d+
                     k.yxy*model(p+k.yxy*e).d+k.xxx*model(p+k.xxx*e).d);
}
float shadow(vec3 p,vec3 l){
    float start,end;
    start=0.;end=6.;
    float t=max(.018,start),visible=1.;
    for(int i=0;i<76;i++){
        if(t>end)break;
        float d=model(p+l*t).d;
        if(d<.001)return 0.;
        visible=min(visible,4.0*d/max(.025,t));
        t+=clamp(d*.9,.009,.48);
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
    return clamp(1.-.56*blocked,.28,1.);
}
float sq(float x){return x*x;}
vec3 windowLight(vec3 p,vec3 r,float blur){
    vec3 d=normalize(r+.34*(p-vec3(0,.6,0)));
    float a=d.x+.33*d.z;
    float soft=.045+blur;
    float panel=1.-smoothstep(.17-soft,.17+soft,abs(a+.93+.22*p.z));
    float rail=exp(-sq((a-.41)/(.066+blur)));
    float fill=exp(-sq((a+.04)/(.12+blur)));
    vec3 c=mix(vec3(.044,.036,.031),vec3(.066,.08,.097),smoothstep(-.35,.67,d.y));
    c+=smoothstep(-.16,.52,d.y)*(panel*vec3(1.42,1.28,1.06)+rail*vec3(2.,2.4,2.9)+fill*vec3(.32,.38,.44));
    c+=vec3(2.1,1.84,1.55)*exp(-sq((d.y-.16)/(.05+blur)))*smoothstep(.15,.8,d.z);
    c+=vec3(.76,.87,1.)*exp(-sq((d.z+.23)/(.04+blur)))*smoothstep(.41,.96,d.y);
    return c;
}
vec3 bounce(vec3 p,vec3 ray,vec3 env){
    float t=.009;
    for(int i=0;i<27;i++){
        vec3 q=p+t*ray;
        Hit h=model(q);
        if(h.d<.001){
            vec3 tint=h.id<=2?vec3(.21,.077,.025):h.id<=4?vec3(.55,.28,.068):vec3(.45,.49,.53);
            vec3 normal=surfaceNormal(q);
            vec3 secondary=tint*(.085+.28*windowLight(q,reflect(ray,normal),.22));
            return mix(env,secondary,.90*(1.-smoothstep(.28,1.1,t)));
        }
        t+=.86*h.d;
        if(t>1.1)break;
    }
    return env;
}
float score(vec2 uv){
    vec2 grid=uv*vec2(3.,63.);
    return smoothstep(.64,.94,noise(vec2(grid.x,floor(grid.y))))*
        (1.-smoothstep(.015,.045+pixelSize*35.,abs(fract(grid.y)-.5)));
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(-.29,.84,1.):vec3(.39,1.02,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=macro?vec3(.43,.63+.25*opening,.84):vec3(.033,.541,0.);
    vec3 film=pixelSize*(uv.x*right+uv.y*up);
    vec3 ro=target+eye*10.+film,rd=normalize(-eye+.033*film);
    float floorT=(GROUND-ro.y)/rd.y;
    float t,end;
    Hit hit=Hit(1.,0);
    bool found=false;
    if(interval(ro,rd,0.,t,end)){
        for(int i=0;i<170;i++){
            if(t>min(end,floorT))break;
            hit=model(ro+t*rd);
            if(hit.d<.00034){found=true;break;}
            t+=.89*hit.d;
        }
    }
    vec3 p=ro+rd*(found?t:floorT);
    vec3 n=found?surfaceNormal(p):vec3(0,1,0);
    vec3 l=normalize(vec3(-.74,1.,.34));
    if(uLightMode==2)l=normalize(vec3(-1.,.24,-.22));
    if(uLightMode==3)l=normalize(vec3(.33,.62,-1.));
    float vis=shadow(p+.004*n,l);
    float ao=occlusion(p,n);
    float key=max(0.,dot(n,l))*vis;
    if(!found){
        vec2 g=p.xz;
        float weave=noise(g*235.)-.5;
        float fleck=grainNoise(g*12.)-.5;
        float pool=exp(-.091*dot(g+vec2(1.2,.8),g+vec2(1.2,.8)));
        float contact=smoothstep(0.,.52,max(0.,model(p).d));
        return vec3(.037,.060,.072)*(.37+.91*pool)*(.91+.20*weave+.26*fleck)*(.36+.64*contact)*ao*(.3+.7*vis);
    }
    int side=(hit.id-1)%2;
    vec3 q=local(p,side);
    vec3 ln=n;
    if(side==1)ln.xy=swing*n.xy;
    else ln.x=-n.x;
    if(hit.id<=2){
        Finish f=wood(q.zyx,ln.zyx,vec3(.69,.391,.19),vec3(.16,.059,.029),float(hit.id));
        vec3 albedo=f.pigment*f.pigment;
        float sheen=pow(max(0.,dot(n,normalize(l-rd))),25.);
        return (albedo*(vec3(.23,.26,.30)+1.21*key)+.032*sheen*vis+.011*max(n.y,0.))*ao;
    }
    vec3 s=screwCoord(q);
    bool steel=hit.id>=5;
    bool barrel=q.x<.216 && !steel;
    vec2 uvMetal=q.xz+vec2(.32,.19)*q.y;
    float radius=length(s.xz);
    if(hit.id==7)radius=length(p.xy-vec2(0,.70));
    if(barrel)uvMetal=vec2(q.x-q.y*.42,q.z);
    float dust=noise(uvMetal*242.)-.5;
    float age=grainNoise(uvMetal*5.9)+.24*(grainNoise(uvMetal*38.)-.5);
    float patina=smoothstep(.52,.84,age+.14*dust);
    float along=steel?radius:barrel?q.z:q.x;
    float brush=noise(vec2(along*172.,uvMetal.y*3.))-.5;
    brush+=.48*(noise(vec2(along*322.,uvMetal.x*3.))-.5);
    float marks=score(rot(.39)*uvMetal)+score(rot(-.27)*uvMetal)+score(rot(1.41)*uvMetal);
    float rim=steel?0.:1.-smoothstep(.13,.165,radius);
    float endWear=barrel?smoothstep(.218,.256,abs(mod(q.z+.27,.54)-.27)):0.;
    float clean=max(rim,endWear);
    vec3 brass=mix(vec3(.81,.447,.125),vec3(.59,.29,.080),float(side));
    vec3 tint=steel?vec3(.36,.418,.48):mix(brass,vec3(.21,.15,.075),patina*.38);
    tint=mix(tint,vec3(.92,.61,.215),clean*.46);
    float rough=(steel?.072:barrel?.084:.167)+.069*patina+.047*brush;
    vec3 axis=barrel?vec3(0,0,1):vec3(1,0,0);
    if(steel)axis=hit.id==7?vec3(p.xy-vec2(0,.70),0.):vec3(s.x,0,s.z);
    axis/=max(length(axis),.001);
    vec3 ns=normalize(n+axis*(.079*brush+.027*marks)+vec3(dust,0,noise(uvMetal*197.)-.5)*.026);
    vec3 ray=reflect(rd,ns);
    vec3 env=windowLight(p,ray,rough);
    if(uLightMode==2)env=windowLight(p,vec3(ray.z,ray.y,-ray.x),rough)*.34;
    if(uLightMode==3)env=windowLight(p,vec3(-ray.x,ray.y,ray.z),rough)*.54;
    // Integrate the raised head across the brushed plane's reflection cone.
    if((hit.id==3 || hit.id==4) && ln.y>.99 && q.x>.22){
        vec3 mirror=reflect(rd,n);
        if(side==1)mirror.xy=swing*mirror.xy;
        else mirror.x=-mirror.x;
        vec2 m=normalize(mirror.xy);
        float travel=max(0.,-dot(q.xy,m));
        float dist=length(q.xy+m*travel);
        float barrelMask=(1.-smoothstep(.16,.25+.12*travel,dist))*
                         (1.-smoothstep(1.29,1.40,abs(q.z+travel*mirror.z/length(mirror.xy))));
        env=mix(env,vec3(.25,.15,.059),barrelMask*.84);
        if(side==1){
            vec2 offset=q.xz-vec2(1.,.92)+mirror.xz*(.246/max(.05,mirror.y));
            float headMask=1.-smoothstep(.052,.197,length(offset));
            env=mix(env,vec3(.064,.056,.05),headMask*.78);
        }
    }else env=bounce(p+n*.004,ray,env);
    float spec=pow(max(0.,dot(ns,normalize(l-rd))),steel?116.:56.);
    float fres=pow(1.-clamp(dot(ns,-rd),0.,1.),5.);
    float textureGain=1.+.24*brush+.085*dust+.23*marks-.16*patina+.25*clean;
    if(hit.id==6 && q.z>.46 && q.y<.09)env+=vec3(.59,.68,.77)*(.26+.74*max(n.y,0.));
    if(hit.id==7)env+=vec3(.063,.074,.090)*max(n.z,0.);
    return (mix(tint,vec3(.96),fres)*(env*(.40+.60*vis)+1.07*key*spec)+tint*(.026+.043*key))*textureGain*ao*ao;
}
void main(){
    // One opening stroke and return. The assembly eases into bench contact.
    float phase=fract(uTime/3.);
    opening=max(clamp(uOpen,0.,1.),.5-.5*cos(2.*PI*phase));
    swing=rot(-.67*opening);
    pixelSize=max(4.24/uResolution.x,3.08/uResolution.y)*(uCamMode==1?.405:1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 j=vec2(.228,-.24);
    vec3 c=.5*(render(uv-j)+render(uv+j));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
