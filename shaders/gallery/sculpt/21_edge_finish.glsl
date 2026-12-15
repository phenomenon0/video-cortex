#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-common
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ------------------------------------------------------------------ support
float hash12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }

float vnoise(vec2 p) {
    vec2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float hash13(vec3 q) { q = fract(q * .1031); q += dot(q, q.zyx + 31.32); return fract((q.x + q.y) * q.z); }
float vnoise(vec3 p) {
    vec3 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-21-edge-finish
// 21 · Selected edge finish — a machined chamfer or a tangent-radius fillet.
// Box/cylinder distance construction after Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
// Input a,b: signed distances to outward supporting planes (negative in stock).
// cosAngle is the dot product of the unit outward normals. The intersection is
// max(a,b). width is a setback measured ALONG each face for a chamfer, or the
// tool radius for a fillet. roundness=0/1 gives the two exact profiles.
// Parallel or opposed planes do not define an edge. Leave them sharp.
// To apply only to a selected pair, intersect the returned field with the
// remaining stock constraints. Supply locally valid face planes, not a pair
// of unsigned distances to features. Constant-radius straight edges only.
float edgeFinishPair(float a, float b, float cosAngle, float width, float roundness) {
    float sharp = max(a, b);
    if (width <= 0. || abs(cosAngle) >= .9999) return sharp;
    float gram = 1. - cosAngle * cosAngle;
    float chamfer = max(sharp, (a + b + width * sqrt(gram)) / sqrt(2. + 2. * cosAngle));

    // The circle centre lies one radius inside each plane. Only the circular
    // arc between the two plane normals belongs to the machined surface.
    vec2 v = vec2(a, b) + width;
    vec2 weights = (v - cosAngle * v.yx) / gram;
    float fillet = sharp;
    if (min(weights.x, weights.y) > 0.) fillet = sqrt(max(dot(v, weights), 0.)) - width;
    return mix(chamfer, fillet, clamp(roundness, 0., 1.));
}

// Inside corner of a union (sharp field min(a,b)); the fillet adds stock.
float edgeFinishInside(float a, float b, float cosAngle, float width, float roundness) {
    return -edgeFinishPair(-a, -b, cosAngle, width, roundness);
}

// Three mutually perpendicular outward planes meeting at one corner. A round
// corner is an octant tangent to three cylindrical edges. A chamfer is the
// intersection of three equal-setback bevel planes (a pointed, mitred join).
float edgeFinishCorner(vec3 face, float width, float roundness) {
    float sharp = max(face.x, max(face.y, face.z));
    if (width <= 0.) return sharp;
    vec3 q = face + width;
    float fillet = length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.) - width;
    float pairs = max(face.x + face.y, max(face.y + face.z, face.z + face.x));
    float chamfer = max(sharp, (pairs + width) * .7071067812);
    return mix(chamfer, fillet, clamp(roundness, 0., 1.));
}

// Matched gauges, 20 mm per world unit. Retain the original section views.
uniform vec2 uResolution;
uniform float uTime, uLightAzimuth, uOpen;
uniform int uView, uLightMode, uCamMode;
out vec4 fragColor;
bool section;
float pixel;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float x){return x*x;}
vec3 local(vec3 p){return p-vec3(p.x<0.?-.69:.69,0,0);}
float field(vec3 p){
    vec3 q=local(p);
    float kind=step(0.,p.x);
    float d=edgeFinishCorner(abs(q)-vec3(.60,.31,.77),.15,kind);
    float seat=edgeFinishCorner(vec3(abs(q.x)-.35,.045-q.y,abs(q.z)-.47),.10,kind);
    d=max(d,edgeFinishPair(q.y-.31,-seat,0.,.018,0.));
    // Bottom exit and top entry are independent 45 degree cuts.
    float bore=.125-length(q.xz);
    float bevel=min(.032,max(q.y-.013,-.278-q.y));
    d=max(d,max(bore,(bore+bevel)*.70710678));
    return section?max(d,-p.z):d;
}
vec3 normal(vec3 p){
    vec2 e=vec2(.0015,0);
    return normalize(vec3(field(p+e.xyy)-field(p-e.xyy),field(p+e.yxy)-field(p-e.yxy),
                          field(p+e.yyx)-field(p-e.yyx)));
}
float shade(vec3 p,vec3 l){
    float s=1.,t=.009;
    for(int i=0;i<38;i++){
        float h=field(p+t*l);
        s=min(s,4.*h/t);
        if(h<.0003||t>2.6)break;
        t+=clamp(h,.006,.25);
    }
    return smoothstep(0.,1.,s);
}
float line(vec2 p,vec2 a,vec2 b){
    vec2 d=b-a;return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.));
}
// Blackened 1 mm divisions and profile designation.
float legend(vec2 p,bool brass){
    float i=clamp(round(p.x/.05),-8.,8.);
    float d=line(p,vec2(i*.05,.103),vec2(i*.05,mod(i,5.)==0.?.014:.060))-.005;
    vec2 a=p-vec2(-.049,-.074);
    float glyph;
    if(brass){
        glyph=abs(length(vec2(a.x,max(abs(a.y)-.015,0.)))-.033);
        glyph=max(glyph,min(.025-abs(a.y),a.x));
    } else {
        glyph=line(a,vec2(-.03,-.047),vec2(-.03,.047));
        glyph=min(glyph,line(vec2(a.x,abs(a.y-.024)),vec2(-.03,.023),vec2(.007,.023)));
        glyph=min(glyph,max(.007-a.x,abs(length(a-vec2(.007,.024))-.023)));
        glyph=min(glyph,line(a,vec2(-.005,0),vec2(.031,-.047)));
    }
    a=vec2(p.x-.048,abs(p.y+.074));
    float three=max(-a.x,abs(length(a-vec2(0,.0235))-.0235));
    three=min(three,line(a,vec2(-.023,.047),vec2(0,.047)));
    three=min(three,line(a,vec2(-.015,0.),vec2(0,0)));
    glyph=min(glyph,three);
    return min(d,glyph-.0065);
}
vec3 studio(vec3 r,vec3 p){
    vec3 w=normalize(r+.32*p);
    w.xz=turn(-uLightAzimuth)*w.xz;
    float loft=exp(-sq((w.z+.68+.28*w.x)/.29))*smoothstep(.03,.45,w.y);
    float sweep=exp(-sq((w.x+.46-.23*w.z)/.15));
    float rim=exp(-sq((w.x-.78)/.10));
    float bar=exp(-sq((w.y-.22+.14*w.x)/.098));
    return vec3(.064,.079,.11)*(.78+.47*w.y)+vec3(.75,.78,.84)*loft+
        vec3(1.04,.94,.8)*sweep*smoothstep(-.3,.64,w.y)+
        vec3(.95,1.26,1.6)*rim+vec3(1.1,1.19,1.28)*bar+
        vec3(.19,.18,.16)*exp(-sq((w.y+.58)/.21));
}
vec3 sampleGauge(vec3 ro,vec3 rd,vec3 light){
    float end=(-.31-ro.y)/rd.y,t=(.311-ro.y)/rd.y;
    bool hit=false;
    for(int i=0;i<160;i++){
        if(t>end)break;
        float d=field(ro+rd*t);
        if(d<.0001){hit=true;break;}
        t+=d*.96;
    }
    vec3 p=ro+rd*(hit?t:end),q=local(p);
    vec3 n=hit?normal(p):vec3(0,1,0);
    float sh=shade(p+n*.003,light),ao=1.;
    for(int i=1;i<=5;i++){
        float h=.029*float(i*i);
        ao-=.167*clamp(1.-field(p+n*h)/h,0.,1.);
    }
    if(!hit){
        float dust=.32*vnoise(p.xz*8.)+.24*vnoise(p.xz*62.)+.44*vnoise(p.xz*246.);
        float pool=exp(-.35*dot(p.xz+vec2(.95,.47),p.xz+vec2(.95,.47)));
        return vec3(.038,.047,.063)*(.67+.66*dust)*(.45+.85*pool)*(.40+.60*sh)*(.085+.915*ao*ao);
    }
    bool brass=p.x<0.;
    vec3 tint=brass?vec3(.795,.345,.078):vec3(.54,.61,.70);
    float radius=length(q.xz);
    bool well=abs(q.x)<.37&&abs(q.z)<.49&&p.y<.299;
    vec3 stock=q+vec3(brass?1.:0.,.37,.93);
    float width=pixel/max(.1,-dot(n,rd));
    float lay=well?(radius<.165||n.y>.99?radius:q.y):(abs(n.y)>.96?q.z:q.y);
    float fine=1.-smoothstep(.35,1.55,width*215.);
    float grain=(vnoise(vec2(4.*(q.x+.4*q.z),lay*106.))-.5)*.65+
                (vnoise(vec2(7.*(q.z+.63*q.x),lay*215.))-.5)*fine;
    float grit=(vnoise(stock*245.)-.5)*(.35+.65*fine);
    vec3 axis=well?vec3(q.x,0,q.z)/max(.01,radius):abs(n.y)>.96?vec3(0,0,1):vec3(0,1,0);
    vec3 ns=normalize(n+.043*grain*(axis-n*dot(n,axis))+.011*grit*vec3(1,.4,.7));
    vec3 r=reflect(rd,ns);
    float free=1.;
    for(int i=1;i<=5;i++){
        float h=.035*float(i*i);
        free=min(free,smoothstep(-.16,.27,field(p+.004*n+h*r)/h));
    }
    vec3 env=studio(r,p);
    // Narrow source at the side of the bench, interrupted by a black flag.
    vec3 w=normalize(r+.48*p);
    w.xz=turn(-uLightAzimuth)*w.xz;
    env*=1.-.77*exp(-sq((w.x+.23-.30*w.z)/.19));
    env+=vec3(1.45,1.34,1.17)*exp(-sq((w.x+.45+.18*w.z)/.068))*smoothstep(-.4,.33,w.y);
    if(uLightMode==2)env=env*.42+2.4*exp(-sq((w.y-.12)/.22));
    if(uLightMode==3)env=env*.31+2.1*exp(-sq((w.z+.86)/.17));
    env+=vec3(.75,.83,.93)*exp(-sq((w.y+.47-.22*w.x)/.093));
    vec3 bounce=tint*(.14+.34*max(0.,n.y)+.13*sh);
    env=mix(bounce,env,free);
    float f=pow(1.-clamp(-dot(ns,rd),0.,1.),5.);
    vec3 c=mix(tint,vec3(1.),f)*env*(.69+.31*sh)+tint*(.045+.16*sh*max(0.,dot(n,light)));
    // Faint scoring from wiping across the ground flats.
    float score=vnoise(vec2(q.x*6.,(q.z+.19*q.x)*290.));
    float scuff=smoothstep(.78,.98,score)*fine*smoothstep(.96,1.,n.y);
    c+=scuff*.14*tint;
    float rub=vnoise(stock*9.)*.58+vnoise(stock*35.)*.42;
    c*=ao*ao*(1.+.32*grain+.32*grit-.27*smoothstep(.48,.9,rub));
    c+=.004*tint;
    if(q.z>.769){
        float mark=legend(q.xy,brass);
        c=mix(c,vec3(.009,.008,.007),1.-smoothstep(-.52*width,.52*width,mark));
    }
    return c;
}
void main(){
    section=uView==2||uOpen>.5;
    float phase=TAU*fract(uTime/3.);
    float yaw=.26+.32*sin(phase),el=.79+.13*cos(phase);
    if(uView==1)el=.29+.055*cos(phase);
    if(section){yaw=PI-.24+.23*sin(phase);el=.41+.09*cos(phase);}
    vec3 eye=vec3(sin(yaw)*cos(el),sin(el),cos(yaw)*cos(el));
    vec3 right=vec3(cos(yaw),0,-sin(yaw)),up=cross(eye,right);
    bool close=uCamMode==1||uView==3;
    vec3 center=close?vec3(0,.10,.475):section?vec3(0,0,.34):vec3(0,.015,0);
    pixel=max(3.43/uResolution.x,2.46/uResolution.y)*(close?.56:1.);
    vec3 light=normalize(vec3(-.7,1.,-.46));
    if(uLightMode==2)light=normalize(vec3(-1,.23,.22));
    if(uLightMode==3)light=normalize(vec3(.23,.59,-1));
    light.xz=turn(uLightAzimuth)*light.xz;
    vec3 c=vec3(0);
    for(int i=0;i<2;i++){
        vec2 uv=(gl_FragCoord.xy-.5*uResolution+(float(i)-.5)*vec2(.46,-.53))*pixel;
        c+=.5*sampleGauge(center+eye*5.+right*uv.x+up*uv.y,-eye,light);
    }
    // ACES approximation by Krzysztof Narkowicz.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
