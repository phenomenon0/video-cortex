#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: floor y=-1, medium bounded by an ellipsoid.
// Light direction points from the sample toward the source.
uniform float uTime;
uniform vec2 uResolution;
uniform int uReference, uDebug;
vec3 domainExtent();
struct Lamp {
    vec3 dir;
    float reach;
    vec3 irradiance;
};
Lamp distant(vec3 direction, vec3 power) {
    return Lamp(normalize(direction), 8., power);
}
float segmentTransmission(float extinctionCoefficient, float distance) {
    return exp(-extinctionCoefficient * distance);
}
float phaseHG(float mu, float g) {
    float d = 1. + g * g - 2. * g * clamp(mu, -1., 1.);
    return (1. - g * g) / (12.5663706 * d * sqrt(d));
}
float lattice(vec3 cell) {
    uvec3 c = uvec3(ivec3(cell));
    uint h = c.x * 1597334677u + c.y * 3812015801u + c.z * 2798796415u;
    h = (h ^ (h >> 16u)) * 2246822519u;
    return float((h ^ (h >> 13u)) >> 8u) / 16777216.;
}
float grain(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3. - 2. * f);
    vec4 a = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    i.x += 1.;
    vec4 b = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    vec4 v = mix(a, b, f.x);
    return mix(mix(v.x, v.y, f.y), mix(v.z, v.w, f.y), f.z);
}
float billow(vec3 p) {
    return .56 * grain(p) + .29 * grain(p * 2.07 + 3.1) + .15 * grain(p * 4.19 - 2.8);
}
vec2 volumeSpan(vec3 o, vec3 d) {
    vec3 extent = domainExtent();
    vec3 a = o / extent, b = d / extent;
    float v = dot(a, b), q = dot(b, b);
    float h = v * v - q * (dot(a, a) - 1.);
    if (h <= 0.)
        return vec2(1., 0.);
    return (-v + vec2(-1., 1.) * sqrt(h)) / q;
}
float envelope(vec3 p) {
    return 1. - smoothstep(.77, 1., length(p / domainExtent()));
}

// Coefficients per unit length for the component-resolved studies.
struct Medium {
    vec3 extinction;
    vec3 scattering;
    vec3 emission;
    float g;
};
// Integral of exp(-sigma*x) over a constant segment, including the vacuum limit.
vec3 segmentWeight(vec3 sigma, float ds) {
    vec3 x = sigma * ds;
    vec3 exact = (1. - exp(-x)) / max(sigma, vec3(1.e-20));
    return mix(exact, ds * (1. - .5 * x + x * x / 6.), lessThan(x, vec3(.002)));
}

float gaussianProfile(float offset) {
    return exp(-offset * offset);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-11-crossed-aerosol-beams
// Two independently attenuated cones cross in a dilute aerosol.
const int sourceCount = 2;
uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
out vec4 fragColor;
const vec3 skyLow=vec3(.002,.003,.007), skyHigh=vec3(.005,.009,.018),floorTint=vec3(.16,.155,.15);
vec3 domainExtent(){return vec3(4.5,3.5,2.25);}
float angle(){return 6.2831853*fract(uTime/3.);}
vec3 focus(){
    float a=angle();
    return vec3(.19*sin(a),.02+.088*cos(a),.08*sin(a+.75));
}
vec3 origin(int j){return vec3(j==0?-1.94:1.94,2.08,uLightMode==3?-.98:-.37);}
Lamp sourceAt(vec3 p,int j){
    vec3 o=origin(j),axis=normalize(focus()-o), v=o-p;
    float r=max(.001,length(v)),z=-dot(v,axis);
    float radius=length(v+axis*z)/(.05+.107*max(z,0.));
    float beam=1.-smoothstep(.84,1.07,radius);
    beam*=.5+.6*exp(-2.*radius*radius);
    vec3 angular=(v+axis*z)/(.05+.107*max(z,0.));
    beam*=.58+.56*grain(angular*4.1)+.29*grain(angular*12.);
    beam+=.046*exp(-.56*radius*radius);
    vec3 power=j==0?vec3(280,77,12):vec3(10,135,320);
    if(uLightMode==2)power*=j==0?1.5:.18;
    return Lamp(v/r,r,power*(beam*step(0.,z)/(.32+r*r)));
}
// A differential rotation in the draft, with progressively tighter shear layers.
vec2 roll(vec2 p, vec2 center,float width,float twist){
    vec2 w=(p-center)/width;
    float b=twist*exp(-dot(w,w));
    return center+width*mat2(cos(b),sin(b),-sin(b),cos(b))*w;
}
float concentration(vec3 p,bool diffuse){
    float a=angle();
    // A broader density estimate for shadow filtering across the lamp pupil.
    if(diffuse){
        vec3 d=p-vec3(.14*sin(a+1.5*p.y),.067*cos(a+p.x*2.),.04*sin(a));
        float g=grain(d*vec3(3.,4.,1.2));
        return .064+.21*g*g+.13*smoothstep(.24,.95,-p.y)
             +1.15*gaussianProfile((d.y+.05+.32*(g-.5))/.23)*gaussianProfile(d.z/.21);
    }
    // Tilt the veil in the draft; the upper edge curls toward the audience.
    vec3 pos=vec3(p.x*(1.+.16*p.z),p.y-.225*p.z,p.z);
    vec3 q=pos-vec3(.14*sin(a+1.5*pos.y),.067*cos(a+pos.x*2.),.04*sin(a));
    vec3 v=q*vec3(3.,4.,.18);
    q.xy+=.16*(vec2(grain(v),grain(v.yzx-4.))-.5);
    // Small eddies entrain the edges of the two larger rolls.
    vec3 eddy=vec3(q.xy*14.,q.z*.3);
    q.xy+=.036*(vec2(grain(eddy),grain(eddy+7.))-.5);
    q.xy=roll(q.xy,vec2(.15,-.245),.065,2.+.55*sin(a));
    q.xy=roll(q.xy,vec2(-.32,.19),.081,-1.9+.5*cos(a));
    q.xy=roll(q.xy,vec2(-.24,-.02),.37,3.1+.66*cos(a));
    q.xy=roll(q.xy,vec2(.33,-.09),.26,-3.25+.59*sin(a));
    q.xy=roll(q.xy,vec2(-.03,.12),.14,-2.7+.55*cos(a));
    vec3 s=q*vec3(4.,5.,.12);
    vec2 h=vec2(grain(s+3.),grain(s.yzx-6.))-.5;
    s.xy+=1.35*h;
    float f=grain(s*2.15)+.52*grain(s.zxy*4.6)+.29*grain(s*9.8)+.15*grain(s*20.)-.98;
    float y=q.y+.045+.32*h.x+.18*h.y+.126*f;
    float sheet=gaussianProfile(y/.038)+.42*gaussianProfile((y+.12)/.089);
    float bulk=grain(v*1.23+q.z)+.55*grain(s*1.66)+.24*f;
    float wisp=grain(6.*s+f)+.55*grain(s*13.)+.27*grain(s*27.)-.91;
    sheet+=.48*gaussianProfile((y+.18*h.x+.044*wisp-.09)/.018);
    float fray=grain(eddy*2.+h.x)+.53*grain(eddy*4.7)-.765;
    sheet*=exp(1.22*wisp+.65*fray);
    float fog=.044+.15*bulk*bulk+.13*smoothstep(.24,.95,-p.y);
    return fog+(.24+4.1*smoothstep(-.42,.56,f))*sheet*gaussianProfile(q.z/.175);
}
Medium optics(vec3 p){
    float n=concentration(p,false);
    return Medium(vec3(n),vec3(.95,.94,.91)*n,vec3(0),.27);
}
vec3 shadowTo(vec3 p,Lamp lamp,int samples){
    float ds=lamp.reach/float(samples),tau=0.;
    for(int j=0;j<samples;j++){
        vec3 q=p+lamp.dir*((float(j)+.5)*ds);
        tau+=concentration(q,true)*envelope(q);
    }
    return vec3(exp(-ds*tau));
}
vec3 incident(vec3 p,vec3 viewRay,Medium m,int samples){
    vec3 sum=vec3(.013,.022,.038);
    for(int j=0;j<sourceCount;j++){
        Lamp l=sourceAt(p,j);
        if(max(l.irradiance.r,l.irradiance.b)>.0001)
            sum+=l.irradiance*phaseHG(dot(viewRay,l.dir),m.g)*shadowTo(p,l,samples);
    }
    return sum;
}
vec3 stage(vec3 p,vec3 ray){
    vec3 s=p*vec3(33,1,67);
    float grit=billow(s)+.45*grain(s*4.);
    vec3 c=skyLow*(.55+grit);
    for(int j=0;j<2;j++){
        Lamp l=sourceAt(p,j);
        float spec=gaussianProfile(length(reflect(ray,vec3(0,1,0))-l.dir)/(.38+.22*grit));
        c+=l.irradiance*shadowTo(p,l,60)*l.dir.y*(floorTint*(.126+.118*grit)+.34*spec);
    }
    return c;
}
// Filmic fit by Krzysztof Narkowicz.
vec3 displayColor(vec3 x){
    return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(.05,1.15,5.3), f=normalize(vec3(0.,uCamMode==1?-.045:-.18,0.)-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?7.7:3.05)*f+uv.x*right+uv.y*cross(right,f));
    vec2 span=volumeSpan(eye,rd);
    float floorT=rd.y<-.0001?(-1.-eye.y)/rd.y:1.e4;
    vec3 bg=mix(skyLow,skyHigh,smoothstep(-.18,.45,rd.y));
    if(floorT<10.)bg=mix(stage(eye+rd*floorT,rd),bg,smoothstep(6.,10.,floorT));
    float lo=max(0.,span.x), hi=min(span.y,floorT);
    vec3 T=vec3(1),direct=vec3(0);
    int count=uReference!=0?256:144;
    // Piecewise depth partition with fine intervals across the veil.
    float center=-eye.z/rd.z;
    float nearEdge=clamp(center-.46,lo,max(lo,hi));
    float farEdge=clamp(center+.46,lo,max(lo,hi));
    int n=count/4;
    float t=lo;
    for(int i=0;i<count;i++){
        float ds=i<n?(nearEdge-lo)/float(n):
                 i<3*n?(farEdge-nearEdge)/float(2*n):max(0.,hi-farEdge)/float(n);
        if(ds<=0.)continue;
        vec3 p=eye+rd*(t+.5*ds);
        t+=ds;
        Medium m=optics(p);
        float e=envelope(p);
        vec3 sigma=m.extinction*e;
        direct+=T*segmentWeight(sigma,ds)*m.scattering*e*incident(p,rd,m,uReference!=0?48:20);
        T*=exp(-sigma*ds);
        if(T.x<.02)break;
    }
    vec3 L=direct+T*bg;
    if(uDebug==1){fragColor=vec4(T,1);return;}
    if(uDebug==2)L=direct;
    if(uDebug==3||uDebug==4)L=vec3(0);
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    fragColor=vec4(displayColor(L),1.);
}
