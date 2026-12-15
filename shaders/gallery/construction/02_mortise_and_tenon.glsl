#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-02-mortise-and-tenon
// Drawbored mortise and tenon | square shoulders and riven peg.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
// ACES fit by Krzysztof Narkowicz. Box distance and tetrahedral gradient after Inigo Quilez.
precision highp float;
precision highp int;
uniform float uTime;
uniform float uOpen;
uniform int uCamMode, uLightMode;
float lift, drive, head;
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
    // Cut through an eccentric log. Vessels and rays share its distorted section.
    vec2 uv=g.yz+vec2(.49,1.18);
    uv+=vec2(.026,.022)*sin(g.x*1.8+seed)+vec2(.035,-.047)*g.x;
    uv.y+=.014*(grainNoise(g.xy*2.1)-.5);
    float r=length(uv*vec2(.83,1.));
    float a=atan(uv.x,uv.y);
    float field=grainNoise(vec2(r*8.,g.x*.66)+seed);
    float run=r+.016*field+.006*noise(vec2(a*12.,g.x*2.));
    float year=run*16.+.77*noise(vec2(r*8.,seed))+.2*noise(vec2(r*20.,a*2.));
    float phase=fract(year);
    float end=abs(n.x);
    float aa=1.-smoothstep(.006,.022,pixelSize);
    float late=smoothstep(.47,.88,phase)*(1.-smoothstep(.89,1.,phase));
    float strand=run+.0015*noise(vec2(g.x*7.,a*31.));
    float tangent=a*1.4+.022*field;
    float fibres=.5*(noise(vec2(g.x*6.,strand*182.))+noise(vec2(g.x*5.,tangent*174.)));
    float tooth=noise(vec2(g.x*88.+uv.y*104.,tangent*241.+strand*136.));
    float streak=grainNoise(vec2(g.x*.97,strand*43.+tangent*11.));
    float pore=noise(vec2(g.x*12.,strand*125.+a*67.));
    float mouths=noise(uv*134.);
    float vessel=smoothstep(.62,.91,mix(pore,mouths,end))*(.38+.62*(1.-smoothstep(.12,.52,phase)));
    float ray=smoothstep(.72,.93,noise(vec2(a*152.,r*12.+g.x*7.)));
    float body=.41+.54*(field-.5)+.43*(streak-.5)+aa*(.19*late+.36*(fibres-.5));
    vec3 c=mix(lightWood,lateWood,clamp(body,.01,1.));
    c*=1.-.12*end+aa*(.085*ray-.27*vessel+.175*(tooth-.5)+.11*(mouths-.5)*end);
    return finish(c,.41+.18*end+.1*vessel,0.,aa*(.044*late+.11*fibres+.068*tooth-.14*vessel+.035*ray));
}
float bevel(float a,float b,float w){return max(max(a,b),(a+b+w)*.70710678);}
Hit model(vec3 p){
    vec3 a=p-vec3(0,.36,0);
    float beam=box3(a,vec3(0),vec3(1.98,.36,.61),.017);
    float socket=box3(p,vec3(0,.646,0),vec3(.457,.46,.201),.004);
    float tunnel=length(a.xy)-.083;
    Hit h=Hit(bevel(beam,-min(socket,tunnel),.009),1);
    vec3 q=p-vec3(0,.72+lift,0);
    float post=box3(q,vec3(0,.60,0),vec3(.63,.60,.36),.014);
    float tongue=box3(q,vec3(0,-.24,0),vec3(.454,.27,.198),.006);
    tongue=max(tongue,(max(abs(q.x)-.454,abs(q.z)-.198)-q.y-.489)*.70710678);
    float drawbore=length(q.xy+vec2(0,.357))-.083;
    h=nearer(h,Hit(min(post,bevel(tongue,-drawbore,.006)),2));
    // Slight elastic bow between the cheeks takes up the drawbore offset.
    vec2 d=abs(a.xy-vec2(0,.003*smoothstep(.0,.22,drive)*(1.-smoothstep(.158,.24,abs(p.z)))));
    float x=head-p.z;
    float radius=.075-.029*smoothstep(1.20,1.42,x);
    float octagon=max(max(d.x,d.y),(d.x+d.y)*.70710678)-radius;
    return nearer(h,Hit(bevel(octagon,abs(x-.71)-.71,.005),3));
}
Finish sampleFinish(vec3 p,vec3 n,int id){
    if(id==1){
        Finish f=wood(p,n,vec3(.89,.735,.55),vec3(.53,.317,.155),.4);
        // Knife lines extended beyond the two ends of the mortise.
        vec2 d=abs(p.xz);
        float mark=(1.-smoothstep(.001,.002+pixelSize,abs(d.x-.457)))*(1.-smoothstep(.25,.32,d.y));
        mark+=.67*(1.-smoothstep(.001,.002+pixelSize,abs(d.y-.201)))*(1.-smoothstep(.53,.61,d.x));
        f.pigment*=1.-.34*mark*smoothstep(.718,.72,p.y);
        return f;
    }
    if(id==2)return wood(p.yxz-vec3(lift,0,0),n.yxz,vec3(.71,.465,.32),vec3(.27,.135,.08),1.);
    return wood(vec3(p.z-head,p.xy),n.zxy,vec3(.97,.81,.56),vec3(.69,.42,.19),.7);
}
// Bounds limit intersection work and preserve silhouette detail against the floor.
bool interval(vec3 ro,vec3 rd,float margin,out float enter,out float leave){
    vec3 safeDir=mix(vec3(.000001),rd,greaterThan(abs(rd),vec3(.000001)));
    vec3 a=(vec3(-2.1,-.10,-.75)-margin-ro)/safeDir,b=(vec3(2.1,3.2,1.9)+margin-ro)/safeDir;
    vec3 lo=min(a,b),hi=max(a,b);
    enter=max(0.,max(lo.x,max(lo.y,lo.z)));
    leave=min(hi.x,min(hi.y,hi.z));
    return leave>=enter;
}
vec3 surfaceNormal(vec3 p){
    float e=.00055;
    vec2 k=vec2(1.,-1.);
    return normalize(k.xyy*model(p+e*k.xyy).d+k.yyx*model(p+e*k.yyx).d+
                     k.yxy*model(p+e*k.yxy).d+k.xxx*model(p+e*k.xxx).d);
}
float shadow(vec3 p,vec3 l){
    float start,end;
    if(!interval(p,l,.95,start,end))return 1.;
    float t=max(.018,start),visible=1.;
    for(int i=0;i<76;i++){
        if(t>end)break;
        float d=model(p+l*t).d;
        if(d<.001)return 0.;
        visible=min(visible,2.9*d/max(.025,t));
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
    return clamp(1.-.43*blocked,.28,1.);
}
// Large light cards and a dark studio horizon make metal curvature legible.
vec3 studio(vec3 r,float rough){
    float sky=smoothstep(-.25,.91,r.y);
    vec3 env=mix(vec3(.10,.095,.099),vec3(.63,.72,.84),sky);
    float card=dot(r,normalize(vec3(-.75,.75,.50)));
    float edge=.085+.45*rough;
    env+=vec3(2.6,2.25,1.78)*smoothstep(.52-edge,.52+edge,card)*
         (1.-smoothstep(.65-edge,.65+edge,abs(r.x+.38*r.z)));
    env+=vec3(1.55,1.75,2.1)*smoothstep(.70-edge,.70+edge,dot(r,normalize(vec3(.8,.42,-.56))));
    return env;
}
vec3 renderSample(vec2 screen){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(-.66,.61,1.):vec3(.54,.68,1.)),right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 film=screen.x*right+screen.y*up;
    vec3 ro=(macro?vec3(0,.59+.425*lift,.12):vec3(0,.85+.52*lift,.16))+eye*9.+film;
    vec3 rd=-eye;
    float floorT=(GROUND-ro.y)/rd.y;
    float nearT,farT,t=0.;bool found=false;Hit hit=Hit(1.,0);
    if(interval(ro,rd,0.,nearT,farT)){
        t=nearT;
        for(int i=0;i<156;i++){
            if(t>min(floorT,farT))break;
            hit=model(ro+t*rd);
            if(hit.d<0.00022){found=true;break;}
            t+=hit.d*.94;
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
        n=normalize(n-.0019*(du*tangent+dv*bitangent)/delta);

    }else{
        float grit=grainNoise(p.xz*3.3)+.31*noise(p.xz*145.)+.23*noise(p.xz*33.);
        vec3 c=vec3(.082,.105,.119)*(.64+.56*grit)*(.58+1.48*exp(-.15*dot(p.xz+1.,p.xz+1.)));
        f=finish(c,.91,0.,0.);
        ao=1.-.82*exp(-6.*max(0.,model(p).d));
    }
    vec3 l=normalize(vec3(-3.,5.,3.)-.48*p);
    if(uLightMode==2)l=normalize(vec3(4.,1.,1.));
    if(uLightMode==3)l=normalize(vec3(-1.,3.,-4.));
    vec3 v=-rd,h=normalize(l+v);
    float nl=max(0.,dot(n,l)),nv=clamp(dot(n,v),.01,1.);
    float vis=1.;
    if(nl>0.){
        vec3 origin=p+n*.006;
        vis=.52*shadow(origin,normalize(l+vec3(-.065,0.,.055)))+
            .48*shadow(origin,normalize(l+vec3(.075,.02,-.045)));
    }
    float bounce=.225+.13*max(n.y,0.)+.14*max(dot(n,normalize(vec3(.8,.1,-.6))),0.);
    vec3 base=pow(f.pigment,vec3(2.2));
    vec3 diffuse=base*(1.-f.metallic)*(bounce*vec3(.88,.95,1.08)*ao+
                 nl*vis*vec3(1.12,1.02,.88)*1.42);
    float fres=.034+.966*pow(1.-nv,5.);
    vec3 F=mix(vec3(fres),mix(base,vec3(1.),.35*pow(1.-nv,4.)),f.metallic);
    float nh=max(dot(n,h),0.),rough=f.roughness;
    vec3 reflected=studio(reflect(rd,n),rough);
    vec3 spec=F*(reflected*mix(.26,1.,f.metallic)*mix(.48,1.,ao)
                 +vis*nl*(1.4-rough)*pow(nh,mix(130.,9.,rough)));
    float rim=max(0.,dot(n,normalize(vec3(.65,.7,-1.))));
    return diffuse+spec*ao+base*vec3(.47,.58,.72)*rim*ao*ao;

}
void main(){
    float wave=.5-.5*cos(2.*PI*fract(uTime/3.));
    float opening=mix(wave,1.,clamp(uOpen,0.,1.));
    drive=1.-smoothstep(.016,.31,opening);
    head=1.68-.98*drive;
    lift=1.19*smoothstep(.32,.93,opening);
    pixelSize=max(1./uResolution.y,1.333333/uResolution.x)*(uCamMode==1?1.86:3.56+.56*lift);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixelSize;
    vec2 jitter=vec2(.24,-.19)*pixelSize;
    vec3 c=.5*(renderSample(uv-jitter)+renderSample(uv+jitter));
    c=.79*c+.001;
    c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
    c=pow(c,vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
