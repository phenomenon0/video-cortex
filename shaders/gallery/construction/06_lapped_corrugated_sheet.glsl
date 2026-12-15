#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-06-lapped-corrugated-sheet
// Corrugated lap | hot-dip galvanized steel, bonded crest fixings and battens.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
// Filmic fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
out vec4 fragColor;

const float PI=3.14159265359;
const float GROUND=-0.005;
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
float cylinderY(vec3 p,float radius,float halfHeight){return slab(length(p.xz)-radius,p.y,halfHeight);}
float hexagon(vec2 p,float radius){
    p=abs(p);
    return max(p.y,dot(p,vec2(.8660254,.5)))-radius;
}
Finish finish(vec3 pigment,float rough,float metal,float relief){
    return Finish(clamp(pigment,.006,1.),rough,metal,relief);
}
// g.x follows the fibres. A single distorted log volume is sampled on all cuts.
Finish wood(vec3 g,vec3 n,vec3 lightWood,vec3 lateWood,float seed){
    g.y+=.004*noise(g.xy*vec2(3.,95.)); g+=vec3(.71*seed,.23*seed,.09*seed);
    // Swept fibres converge around a branch axis, then straighten along the board.
    vec2 branch=vec2((g.x-.95-seed*.15)*.70,(g.y-.18)*1.9);
    float knot=exp(-2.5*dot(branch,branch));
    float sweep=.11*sin(g.x*.87+seed)+.049*g.x+.084*knot*sin(g.y*4.1);
    g.z+=.26*knot+.049*g.x+.035*sin(g.x*2.3+g.y);
    vec2 section=vec2(g.y+sweep,g.z+.86+.065*sin(g.x*.85)) * vec2(1.,.85);
    float radius=length(section);
    float variation=grainNoise(vec2(g.x*.48,radius*2.6)+seed);
    float cycle=radius*15.3+.59*sin(radius*9.)+.67*variation+.17*noise(vec2(radius*32.,g.x*.9));
    float growth=fract(cycle);
    float late=smoothstep(.58,.91,growth)*(1.-smoothstep(.91,1.,growth));
    float resolve=1.-smoothstep(.018,.065,pixelSize);
    float ray=atan(section.y,section.x+.000001);
    float figure=grainNoise(vec2(g.x*.81, radius*21.7));
    float capillary=noise(vec2(g.x*12.+.7*sin(radius*27.), radius*152.+variation*2.));
    float fineFibre=grainNoise(vec2(g.x*4.2+seed,radius*121.+variation*4.));
    float curling=noise(vec2(g.x*1.7,radius*37.))+noise(vec2(g.x*2.9,radius*71.));
    float vessel=smoothstep(.68,.91,capillary)*(.42+.58*smoothstep(.52,.9,growth));
    vec3 c=mix(lightWood,lateWood,.115+.31*figure+(.3+.1*abs(n.x))*late*resolve);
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
// 1.5 pitches of shared profile. Both faces use the same normal-distance
// coordinate. The free panel relaxes to the batten datum beyond the lap.
const float P=.54, A=.072, K=2.*PI/P;
float profile(float x){return .317+A*cos(K*x);}
float stretch(float x){float s=A*K*sin(K*x);return sqrt(1.+s*s);}
float nesting(float x){return .010*(1.-smoothstep(.405,.68,x));}
Hit model(vec3 p){
    float z=p.z<-.04?-.87:.79;
    float x=clamp(round(p.x/(2.*P)),-1.,1.)*2.*P;
    vec2 axis=p.xz-vec2(x,z);
    float r=length(axis);
    float level=(p.y-profile(p.x))/stretch(p.x);
    float a=max(abs(level)-.005,max(-1.89-p.x,max(p.x-.405,p.z-1.08)));
    float b=max(abs(level-nesting(p.x))-.005,max(p.x-1.89,max(-.405-p.x,p.z-1.34)));
    float cut=max(-1.34-p.z,.026-r);
    Hit h=nearer(Hit(max(a*.77,cut),1),Hit(max(b*.77,cut),2));
    float timber=box3(p,vec3(0.,.12,z),vec3(1.964,.12,.156),.009);
    h=nearer(h,Hit(max(timber,.016-r),3));
    if(r>.13 && h.d<r-.09)return h;
    float y=p.y-(.394+(x==0.?.010:0.));
    // Compliant seal moulds to the local crown. Flat plated backing flange.
    float base=profile(p.x)+(.005+nesting(abs(x)<.1?p.x:1.))*stretch(p.x);
    float rubber=max(max(.021-r,r-.066),max((base-p.y)*.76,y-.012));
    float flange=slab(r-.067,y-.017,.003)-.002;
    vec2 uv=rot(.39+2.*x+z)*axis;
    float head=slab(hexagon(uv,.039),y-.041,.017)-.003;
    head=max(head,min(.027-r,y-.057));
    float screw=slab(r-.017,y+.133,.155);
    if(r<.05){
        float f=fract(y/.023+atan(axis.y,axis.x+1.e-8)/(2.*PI));
        float rib=abs(f-.5)*.023;
        screw=min(screw,max((r-.022+1.5*rib)*.53,abs(y+.157)-.128));
    }
    return nearer(h,nearer(Hit(rubber,4),Hit(min(screw,min(flange,head)),5)));
}
float crystal(vec2 p){
    vec2 i=floor(p),f=fract(p);
    float closest=9.,value=0.;
    for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
        vec2 a=vec2(k,j);
        vec2 v=a+vec2(hash(i+a),hash(i+a+39.))-f;
        float d=dot(v,v);
        if(d<closest){closest=d;value=hash(i+a+11.);}
    }
    return value;
}
Finish sampleFinish(vec3 p,vec3 n,int id){
    if(id==3)return wood(p,n,vec3(.81,.575,.362),vec3(.255,.128,.052),.74);
    if(id==4)return finish(vec3(.205,.195,.185),.74,0.,0.);
    if(id==5)return finish(vec3(.83,.785,.693)*(.87+.23*noise(p.xz*287.)),.22,.94,0.);
    if(abs(n.z)>.87 || abs(n.x)>.94)return finish(vec3(.89,.9,.91),.18,.94,0.);
    vec2 uv=p.xz+float(id)*3.;
    uv.x=1.16*uv.x-.007*sin(2.*K*p.x);
    float cloud=grainNoise(uv*5.);
    vec2 cell=uv+vec2(.012,.008)*grainNoise(uv*34.);
    float zinc=.58*crystal(cell*61.)+.28*crystal(rot(.7)*uv*133.)+.14*noise(uv*167.);
    float roll=noise(uv*vec2(187.,3.));
    float oxide=grainNoise(uv*vec2(19.,2.5));
    vec3 c=id==1?vec3(.48,.593,.636):vec3(.735,.765,.775);
    return finish(c*(.67+.32*zinc+.19*cloud+.105*roll),.14+.17*oxide+.12*zinc,.89,.043*zinc+.013*roll);
}
// Bounds limit intersection work and preserve silhouette detail against the floor.
bool interval(vec3 ro,vec3 rd,float margin,out float enter,out float leave){
    vec3 safeDir=mix(vec3(.000001),rd,greaterThan(abs(rd),vec3(.000001)));
    vec3 a=(vec3(-2.2,-.10,-1.55)-margin-ro)/safeDir,b=(vec3(2.1,.9,1.52)+margin-ro)/safeDir;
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
    float t=max(.018,start),visible=1.;
    for(int i=0;i<76;i++){
        if(t>end)break;
        float d=model(p+l*t).d;
        if(d<.001)return 0.;
        visible=min(visible,4.0*d/max(.025,t));
        t+=clamp(d*.97,.003,.48);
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
// Roof reflects the high windows and the warmer workshop below the sill.
vec3 studio(vec3 r,float rough,vec3 p){
    vec3 q=normalize(r-.31*p);
    float e=rough*.59;
    vec3 c=mix(vec3(.059,.052,.049),vec3(.216,.29,.41),smoothstep(-.33,.67,q.y));
    c+=vec3(1.95,1.87,1.76)*smoothstep(.08-e,.08+e,q.y)*
        (1.-smoothstep(.28-e,.28+e,abs(q.x+.49*q.z-.12)));
    c+=vec3(.9,1.2,1.63)*smoothstep(.57-e,.57+e,-q.x)*smoothstep(-.07,.28,q.y);
    c+=vec3(1.2,.84,.5)*smoothstep(.77,.99,q.x)*smoothstep(-.4,.1,q.y);
    c+=vec3(.97,1.1,1.3)*smoothstep(.52,.93,-q.z)*(1.-smoothstep(.026,.19,abs(q.y-.28)));
    return c;
}
vec3 renderSample(vec2 screen){
    float phase=2.*PI*fract(uTime/3.)-2.513274;
    float az=-.102-.395*cos(phase),el=.55+.15*sin(phase);
    vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 film=(screen.x*right+screen.y*up);
    vec3 ro=(uCamMode==1?vec3(-.14,.337,.935):vec3(0.,.203,.035))+eye*9.+film;
    vec3 rd=-eye;
    float floorT=(GROUND-ro.y)/rd.y;
    float nearT,farT,t=0.;bool found=false;Hit hit=Hit(1.,0);
    if(interval(ro,rd,0.,nearT,farT)){
        t=nearT;
        for(int i=0;i<225;i++){
            if(t>min(floorT,farT))break;
            hit=model(ro+t*rd);
            if(hit.d<max(.00025,pixelSize*.089)){found=true;break;}
            t+=max(.00009,hit.d*.97);
        }
    }
    vec3 p=ro+rd*(found?t:floorT),n=vec3(0,1,0);
    Finish f;
    float ao=1.;
    if(found){
        n=surfaceNormal(p);
        f=sampleFinish(p,n,hit.id);
        ao=occlusion(p,n);
        // Object-space finite differences keep detail continuous at silhouettes.
        vec3 tangent=normalize(cross(n,abs(n.y)<.8?vec3(0,1,0):vec3(1,0,0)));
        vec3 bitangent=cross(n,tangent);
        float delta=clamp(pixelSize*.62,.002,.016);
        float du=sampleFinish(p+delta*tangent,n,hit.id).relief-f.relief;
        float dv=sampleFinish(p+delta*bitangent,n,hit.id).relief-f.relief;
        n=normalize(n-.0022*(du*tangent+dv*bitangent)/delta);

    }else{
        float grit=grainNoise(p.xz*5.)+.26*noise(p.xz*150.);
        vec3 c=vec3(.21,.245,.273)*(.52+.15*grit+.43*exp(-.24*dot(p.xz+1.,p.xz+1.)));
        f=finish(c,.91,0.,0.);
        ao=1.-.73*exp(-6.*max(0.,model(p).d));
    }
    vec3 l=normalize(uLightMode==2?vec3(-1.,.22,.14):uLightMode==3?vec3(.3,.51,-1.):vec3(-.73,1.,.58));
    vec3 v=-rd,h=normalize(l+v);
    float nl=max(0.,dot(n,l)),nv=clamp(dot(n,v),.01,1.);
    float vis=1.;
    if(nl>0.){
        vec3 origin=p+n*.0025;
        vis=.52*shadow(origin,normalize(l+vec3(-.065,0.,.055)))+
            .48*shadow(origin,normalize(l+vec3(.075,.02,-.045)));
    }
    float bounce=.32+.29*max(n.y,0.)+.14*max(dot(n,normalize(vec3(.8,.1,-.6))),0.);
    vec3 base=pow(f.pigment,vec3(2.2));
    vec3 diffuse=base*(1.-f.metallic)*(bounce*vec3(.88,.95,1.08)*ao+
                 nl*vis*vec3(1.12,1.02,.88)*1.10);
    float fres=.034+.966*pow(1.-nv,5.);
    vec3 F=mix(vec3(fres),mix(base,vec3(1.),.35*pow(1.-nv,4.)),f.metallic);
    float nh=max(dot(n,h),0.),rough=f.roughness;
    vec3 ray=reflect(rd,n);
    vec3 reflected=studio(ray,rough,p);
    if(found && hit.id<=2){
        // Darken the exposed cut and pick up the neighbouring shoulder in the trough.
        float gap=abs(p.x+.405);
        if(hit.id==1)ao*=1.-.6*exp(-gap*52.);
        if(n.y>.12){
            float t=.012;
            for(int k=0;k<16;k++){
                vec3 q=p+t*ray;
                if(q.y>.413||abs(q.z)>1.34||abs(q.x)>1.89)break;
                float d=(q.y-profile(q.x))*.76-.004;
                if(d<.001){
                    reflected=mix(reflected,vec3(.21,.252,.304),.72*(1.-smoothstep(.19,.52,t)));
                    break;
                }
                t+=max(.004,d);
            }
        }else if(abs(n.z)>.85 || abs(n.x)>.94)reflected+=vec3(.27,.25,.234);
    }
    vec3 spec=F*(reflected*mix(.054,1.,f.metallic)*mix(.11,1.,ao)*(.57+.43*vis)
                 +vis*nl*(1.4-rough)*pow(nh,mix(180.,9.,rough)));
    return diffuse+spec;
}
void main(){
    pixelSize=(uCamMode==1?1.185:3.72)/min(uResolution.y,uResolution.x*.75);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec3 c=vec3(0.);
    vec2 j=vec2(.375,.125);
    for(int s=0;s<4;s++){
        c+=.25*renderSample((uv+j)*pixelSize);
        j=vec2(-j.y,j.x);
    }
    c*=.74;
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(c,1.);
}
