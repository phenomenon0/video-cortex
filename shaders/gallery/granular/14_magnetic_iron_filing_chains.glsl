#version 300 es
precision highp float;
precision highp int;

// =============================================================================
// Granular Study 14 — Magnetic Iron Filing Chains
// =============================================================================
// Bipolar laboratory magnet demonstration on a warm alabaster ceramic deck.
// Ferromagnetic iron filings self-assemble head-to-tail along the 3D magnetic
// dipole flux lines between North and South pole shoes: jagged, discrete
// metallic granular chains erupt as bristling pole crowns, span the inter-pole
// gap in open 3D dipole arches, and align in crisp concentric field streaks
// across the surrounding observation plate.
// =============================================================================

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

const float PLATE_Y = 0.0;
const float POLE_X = 0.60;   // half-separation between North (-X) and South (+X) pole centers
const float POLE_TOP_Y = 0.162;

// -----------------------------------------------------------------------------
// Deterministic Hashes (David Hoskins, "Hash without Sine") & Noise
// -----------------------------------------------------------------------------
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

// Original study credits (including IQ distance primitives):
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-granular-lib-14-magnetic-iron-filing-chains
vec3 hash33(vec3 p3){
    p3=fract(p3*vec3(.1031,.1030,.0973));
    p3+=dot(p3,p3.yxz+33.33);
    return fract((p3.xxy+p3.yxx)*p3.zyx);
}
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float px,phase,drive;
vec2 uv;
vec3 eye,up,key,col;
float depth;
vec2 project(vec3 p){return vec2(p.x,dot(p,up));}
float mask(float d){return 1.-smoothstep(-px*.62,px*.62,d);}
vec3 metal(vec3 n,float r){
    vec3 v=reflect(-eye,n);
    float a=max(0.,dot(v,key));
    float b=max(0.,dot(v,normalize(vec3(.78,.46,-.46))));
    return vec3(.024,.03,.04)+vec3(.13,.145,.16)*sat(v.y)+
       vec3(.21,.18,.15)*sat(-v.y)+vec3(1.,.89,.72)*2.7*pow(a,15.+r*45.)+
       vec3(.64,.81,1.)*1.9*pow(b,14.)+vec3(.8,.91,1.)*.55*smoothstep(.83,.98,abs(v.x));
}
// Tangent scatter on the deck, clustered by the axial flux function.
vec3 plate(vec2 p){
    vec2 q=vec2(abs(p.x)-.6,p.y);
    float r=length(q);
    float shadow=1.-.68*exp(-max(0.,r-.227)*23.)-.24*exp(-sq(length(q+key.xz*.18)/.38));
    // Broad penumbra of the pole fans, plus the bridge projected along the key.
    float along=clamp((.6-abs(p.x))/.6,0.,1.);
    float castR=length(q+key.xz*.32);
    shadow*=1.-.56*exp(-sq(castR/.30));
    shadow*=1.-.28*exp(-sq((p.y+.22-.12*drive)/.32))*smoothstep(0.,.3,along);
    if(abs(p.x)<1.25&&abs(p.y)<1.25){
        vec2 slope=key.xz/max(key.y,.45);
        for(int a=0;a<32;a++){
            vec3 h=hash33(vec3(float(a)+21.,17.,4.));
            float span=.47+.122*h.x;
            float phi=(h.y-.5)*1.82+drive*.265;
            float height=.18+.48*h.x+.055*h.z;
            vec2 center=-.162*slope;
            vec2 direction=height*(vec2(0,sin(phi))-cos(phi)*slope);
            float u=clamp((p.x-center.x-direction.x)/span,-1.,1.);
            for(int j=0;j<3;j++){
                vec2 tangent=vec2(span,0)-2.*u*direction;
                vec2 delta=p-center-direction*(1.-u*u)-vec2(span*u,0.);
                u=clamp(u+dot(delta,tangent)/max(dot(tangent,tangent),.001),-1.,1.);
            }
            vec2 delta=p-center-direction*(1.-u*u)-vec2(span*u,0.);
            shadow*=1.-.088*exp(-dot(delta,delta)/.004);
        }
    }
    float grit=hash12(floor(p*380.));
    vec3 c=vec3(.82,.747,.64)*(.81+.055*grit)*exp(-.21*dot(p,p)-.24*p.x+.21*p.y);
    float ink=0.,gloss=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(p*44.)+vec2(i,j);
        vec3 h=hash33(vec3(id,3.4));
        vec2 a=(id+.06+.88*h.xy)/44.;
        vec2 l=a+vec2(.6,0),b=a-vec2(.6,0);
        float dl=max(length(l),.01),db=max(length(b),.01);
        if((abs(a.x)<.33&&abs(a.y-.405)<.064)||min(dl,db)<.251)continue;
        float psi=l.x/dl-b.x/db;
        float s=sin(psi*95.+sin(psi*27.)*4.);
        if(h.z>(.48+.43*s)*(1.-smoothstep(.49,1.46,min(dl,db)))*( .27+.73*smoothstep(-.72,-.17,p.y)))continue;
        vec2 t=normalize(l/(dl*dl*dl)-b/(db*db*db)+vec2(.00001));
        t=normalize(t+vec2(-t.y,t.x)*.33*(h.y-.5));
        vec2 d=p-a;
        float u=abs(dot(d,t))/(.004+.016*h.x*h.x);
        float w=abs(dot(d,vec2(-t.y,t.x)));
        float dist=max(w-(.0014+.0024*h.y)*(1.-.39*u),(u-1.)*.009);
        float f=mask(dist)*(1.-.43*smoothstep(.84,1.8,length(p)));
        if(f>ink){ink=f;gloss=h.z*.052;}
        c*=1.-.36*mask(dist-.002)*f;
    }
    // Flush calibration rule in the glaze
    vec2 m=vec2(abs(p.x),p.y-.405);
    float tick=round(m.x/.02);
    float size=mod(tick,5.)==0.?.037:.016;
    if(m.x<.31 && abs(m.y)<.052){
        float a=mask(max(abs(m.x-tick*.02)-.0015,abs(m.y)-size));
        c=mix(c,vec3(.05,.046,.034),.81*a);
    }
    return mix(c,vec3(.009+gloss),ink)*max(.10,shadow);
}
// Turned steel shoe, enamel collar and thin foot. Orthographic cylinder sections.
void pole(float x,float y0,float y1,float rad,float bevel,int mat){
    if(abs(x)>rad)return;
    float z=sqrt(max(0.,rad*rad-x*x));
    float y=(uv.y+z*eye.y)/eye.z;
    if(y<y0)return;
    vec3 n=vec3(x,0,z)/rad;
    if(y>y1){
        y=y1;z=(y*eye.z-uv.y)/eye.y;
        if(abs(z)>sqrt(max(0.,rad*rad-x*x)))return;
        n=vec3(0,1,0);
    }else n=normalize(n+vec3(0,smoothstep(y1-bevel,y1,y)-1.+smoothstep(y0,y0+bevel,y),0));
    depth=y*eye.y+z*eye.z;
    float mill=hash11(floor(y*850.+length(vec2(x,z))*530.))-.5;
    float tooth=hash12(floor(vec2(x,y)*630.));
    vec3 env=metal(n,.45);
    if(mat==1) col=env*(.53+.23*mill+.1*tooth)*(.24+.76*smoothstep(.126,.19,length(vec2(x,z))));
    else{
        vec3 tint=uv.x<0.?vec3(.54,.028,.012):vec3(.015,.105,.32);
        float fres=pow(1.-sat(dot(n,eye)),3.);
        col=tint*(.14+.66*max(0.,dot(n,key)))*(.92+.13*tooth)+env*(.036+.18*fres);
        col*=.61+.39*smoothstep(.02,.05,y);
        vec2 m=vec2(x,y-.068);
        float dist=max(abs(m.x)-.015,abs(m.y)-.022);
        float stripe=uv.x<0.?min(abs(abs(m.x)-.014),abs(m.x+.66*m.y)*.83):
          min(max(abs(abs(m.y)-.021),abs(m.x)-.014),min(abs(m.y),abs(m.x+.014*sign(m.y))));
        if(uv.x>0.){
            vec2 a=vec2(m.x*sign(m.y),abs(m.y));
            stripe=abs(length(vec2(min(a.x+.004,0.),a.y-.0105))-.0105);
            if(a.x>.004)stripe=min(length(vec2(max(a.x-.014,0.),a.y-.021)),length(vec2(a.x-.004,a.y)));
            dist=-.01;
        }
        if(n.y==0.)col=mix(col,vec3(.77,.69,.52),mask(max(dist,stripe-.0035)));
    }
}
// Adjacent cut chips share a joint. 's' is a material coordinate along the chain.
void link(float side,float s,float rad,float id,float z,vec2 tangent,float ao){
    if(abs(side)>rad*2.6+px||z+rad*2.<depth)return;
    // An oblique sheared end on each fragment, with the same cut used by its neighbour.
    float a=s+id+.126*sin(s*2.2+id)+.17*sin(s*1.16)+.158*side/rad*sin(s+id);
    float i=floor(a),f=fract(a);
    vec3 h=hash33(vec3(i,id,2.1));
    float j=mix(h.x,hash33(vec3(i+1.,id,2.1)).x,f)-.5;
    float w=rad*(.41+.49*h.y+.22*(h.x-.5)*(f-.5)-.14*smoothstep(.39,.5,abs(f-.5)));
    float d=side-rad*j*1.18;
    w*=.91+.24*(f-.5)*sign(h.z-.5)+.115*sin(f*11.+id);
    // Offset splinters lodge along the sides of thicker fragments.
    float flank=h.x>.5?1.:-1.;
    float splinter=(d*flank-(w*.83+rad*(.34*f+.10*h.y)));
    float small=rad*(.31+.21*h.z)*(1.-smoothstep(.16,.49,abs(f-.5)));
    if(small>.00005 && abs(splinter)-small<abs(d)-w){
        w=small; d=splinter; i+=237.; h=h.zyx;
    }
    float cover=mask(abs(d)-w);
    if(cover<=0.)return;
    float v=clamp(d/w,-1.,1.);
    float front=z+w*sqrt(max(0.,1.-v*v));
    if(front<depth)return;
    vec3 t=vec3(tangent.x,0,0)+up*tangent.y;
    vec3 across=up*tangent.x-vec3(tangent.y,0,0);
    vec3 chip=hash33(vec3(i+461.,id,floor(1.5*v+f*(h.z-.5)+.5)));
    float slope=.38*v+1.35*(chip.z-.5)+.6*sign(v)*smoothstep(.5,.88,abs(v));
    vec3 n=normalize(eye*.85+across*slope+t*((chip.x-.5)*1.36+smoothstep(.41,.5,abs(f-.5))*sign(f-.5)));
    vec3 iron=metal(n,h.z)*(.061+.38*chip.y*chip.y)*(.68+.32*abs(v))+.007;
    iron*=.83+.31*hash12(vec2(i+id,floor(v*4.+f*1.7)));
    col=mix(col,iron*ao,cover);
    if(cover>.48)depth=front;
}
void bridges(){
    if(abs(uv.x)>.61||uv.y<-.21||uv.y>.89)return;
    for(int k=0;k<32;k++){
        float id=float(k)+21.;
        vec3 h=hash33(vec3(id,17.,4.));
        float span=.47+.122*h.x;
        float u=uv.x/span;
        if(abs(u)>=1.)continue;
        float bend=1.-u*u;
        float phi=(h.y-.5)*1.82+drive*.265;


        float height=.18+.48*h.x+.055*h.z;
        vec3 dir=vec3(0,cos(phi),sin(phi));
        float rho=height*bend*(1.+.13*u*(h.z-.5));
        vec3 p=vec3(uv.x,.162,0)+dir*rho;
        float dy=uv.y-dot(p,up);
        if(abs(dy)>.09)continue;
        float dh=height*(-2.*u+.13*(1.-3.*u*u)*(h.z-.5))/span;
        vec2 t=normalize(vec2(1.,dot(dir,up)*dh));
        float s=uv.x*(1.+.43*u*u*height/span)*54.;
        float wobble=.009*bend*(sin(10.*u+id)+.49*sin(26.*u+id*7.));
        link((dy-wobble)*t.x,s,.0047+.0037*h.z,id,dot(p,eye),t,.48+.50*bend);
    }
}
void crown(float x){
    vec2 v=uv-vec2(uv.x-x,.162*eye.z);
    if(length(v)>.63)return;
    float side=sign(uv.x);
    for(int k=0;k<336;k++){
        float id=float(k)+300.+side*271.;
        vec3 h=hash33(vec3(id,11.,64.));
        float a=h.x*TAU;
        float r=sqrt(h.y);
        vec3 root=vec3(.142*r*cos(a),.162,.142*r*sin(a));
        vec3 axis=normalize(vec3(r*cos(a)-side*.13,1.15-.73*r,r*sin(a)+drive*.34));
        float len=(.104+.35*h.z*h.z)*(1.-.21*r+.095*clamp(uOpen,0.,1.));
        vec2 d=project(axis);
        vec2 q=vec2(x,uv.y)-project(root);
        float b=clamp(dot(q,d)/max(.00001,dot(d,d)),0.,len);
        if(length(q-d*b)>.034)continue;
        vec2 t=normalize(d+vec2(.00001));
        float w=b/len;
        float off=dot(q,vec2(-t.y,t.x));
        off+=.004*sin(b*58.+a)*w;
        float radius=(.010-.007*w)*(.74+.43*h.x);
        link(sign(off+1.e-8)*length(vec2(off,dot(q-d*b,t))),b*63.,radius,id+400.,dot(root+axis*b,eye),t,.22+.75*w);
    }
}
vec3 sampleScene(vec2 offset){
    phase=TAU*fract(uTime/3.);
    drive=(1.+.11*clamp(uOpen,0.,1.))*sin(phase-.6);
    float angle=uCamMode==1?.36:.49;
    eye=vec3(0,sin(angle),cos(angle));up=vec3(0,eye.z,-eye.y);
    key=normalize(uLightMode==2?vec3(-1,.15,.18):uLightMode==3?vec3(.24,.6,-1):vec3(-.63,.87,.52));
    px=max(2.33/uResolution.x,1.64/uResolution.y)*(uCamMode==1?.4:1.);
    uv=(gl_FragCoord.xy+offset-.5*uResolution)*px+(uCamMode==1?vec2(-.42,.247):vec2(0,.265));
    vec2 p=vec2(uv.x,-uv.y/eye.y);
    depth=p.y*eye.z;
    col=plate(p);
    float x=uv.x-sign(uv.x)*.6;
    pole(x,0.,.021,.231,.005,1);
    pole(x,.021,.112,.223,.007,2);
    pole(x,.112,.162,.192,.006,1);
    bridges();crown(x);
    // Narkowicz ACES fit
    col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
    col=pow(col,vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec3 c=sampleScene(vec2(-.25,.18));
    c+=sampleScene(vec2(.25,-.18));
    fragColor=vec4(.5*c,1.);
}
