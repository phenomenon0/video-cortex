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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-16-laser-sheet-billows
// A thin green light sheet scans a rolled density interface.
const int sourceCount = 1;
const vec3 skyLow = vec3(.018, .022, .034), skyHigh = vec3(.035, .049, .072),
           floorTint = vec3(.14, .13, .12);
vec3 domainExtent() {
    return vec3(1.93, 1.37, 1.42);
}
uniform int uCamMode, uLightMode;
const float TAU = 6.283185307;
float angle(){return TAU*fract(uTime/3.);}
float scan(){return .34*sin(angle());}
vec2 unwind(vec2 q,vec2 c,float radius,float circulation){
    vec2 v=(q-c)/radius;
    float a=circulation*exp(-dot(v,v));
    return c+radius*mat2(cos(a),sin(a),-sin(a),cos(a))*v;
}
// Trace passive smoke back through differentially rotating vortex cores.
vec2 agitation(vec3 p){
    return vec2(grain(p),grain(p+vec3(23.1,4.1,3.7)))-.5;
}
vec2 origin(vec3 p,bool fine){
    float a=angle(), z=p.z;
    vec2 q=p.xy;
    vec3 r=p+vec3(.07*cos(a),.052*sin(a),.04*sin(a));
    q+=.095*agitation(r*4.4);
    if(fine){
        q+=.027*agitation(vec3(q,r.z)*12.+r);
        q+=.011*agitation(vec3(q,r.z)*31.);
        q+=.004*agitation(vec3(q,r.z)*81.);
    }
    q.y+=.05-.13*p.x-.11*sin(3.5*p.x+1.3*z-.55*sin(a));
    q.x+=.09*sin(4.*q.y+z+.6*cos(a));
    q=unwind(q,vec2(.56,.39+.05*sin(a)),.205,-4.1);
    q=unwind(q,vec2(-.72,-.28+.08*z),.18,4.9);
    q=unwind(q,vec2(1.07,.24),.16,-3.1);
    q=unwind(q,vec2(-.48,.29),.154,3.6);
    q=unwind(q,vec2(.25,-.42),.15,-3.5);
    vec3 carried=vec3(q,z*.63);
    if(fine)q+=.052*agitation(carried*14.);
    q=unwind(q,vec2(.13+.09*z,.06),.52,7.8+1.2*sin(a+z));
    q=unwind(q,vec2(-1.02,-.04),.36,5.5+cos(a+2.*z));
    q=unwind(q,vec2(1.23,.03),.29,5.8+.9*sin(a-2.*z));
    if(fine){
        q+=.09*agitation(vec3(q,z)*7.+.22*sin(a));
        q+=.046*agitation(vec3(q,z)*18.);
    }
    return q;
}
float density(vec3 p,bool fine){
    vec2 q=origin(p,fine);
    float y=q.y+.066*sin(q.x*6.+p.z*3.)+.035*sin(12.*q.x-2.*p.z);
    if(abs(y)>.58)return .003;
    vec3 r=vec3(q.x,y,p.z);
    float n=grain(r*6.);
    y+=.18*(n-.5);
    float base=.65*gaussianProfile(y/.18);
    if(!fine)return base+.003;
    float f=billow(r*17.+n*2.);
    y+=.072*(f-.5)+.013*(grain(r*68.)-.5);
    float shear=billow(vec3(q.x*6.,y*23.,p.z*5.)+f*1.2);
    float lace=gaussianProfile(y/.035)+.57*gaussianProfile((y-.115)/.103);
    float cloud=billow(r*8.2+f*.6);
    float strands=grain(vec3(q.x*14.,y*72.,p.z*9.)+f*1.8);
    float dye=.34*base+lace*(.09+3.7*shear*shear);
    float wisps=gaussianProfile((y+.12)/.196)*smoothstep(.44,.8,f);
    return .003+(dye+wisps)*(.045+2.3*cloud*cloud)*(.19+1.38*strands);
}
Medium optics(vec3 p){
    float n=density(p,true);
    return Medium(vec3(n),vec3(.92*n),vec3(0),.12);
}
float tilt(){return uLightMode==3?.58:.15;}
float slit(vec3 p){return p.z-tilt()*p.x-scan();}
const float width=.014;
Lamp sourceAt(vec3 p,int j){
    vec3 l=vec3(-1.,uLightMode==2?.06:.24,-tilt());
    return distant(l,vec3(60.,870.,166.)*gaussianProfile(slit(p)/width));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-components
out vec4 fragColor;
float depth(vec3 p,vec3 d,float lengthPath,int steps){
    float ds=lengthPath/float(steps),tau=0.;
    for(int i=0;i<steps;i++){
        vec3 x=p+d*((float(i)+.5)*ds);
        tau+=density(x,false)*envelope(x);
    }
    return tau*ds;
}
vec3 shadowTo(vec3 p,Lamp lamp,int samples){
    vec2 span=volumeSpan(p,lamp.dir);
    float start=max(0.,span.x);
    return vec3(exp(-depth(p+start*lamp.dir,lamp.dir,max(0.,span.y-start),samples)));
}
vec3 incident(vec3 p,vec3 viewRay,Medium m,int samples){
    Lamp lamp=sourceAt(p,0);
    return lamp.irradiance*shadowTo(p,lamp,samples)*phaseHG(dot(viewRay,lamp.dir),m.g);
}
// ACES approximation by Krzysztof Narkowicz
vec3 display(vec3 x){
    return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    vec2 uv=(gl_FragCoord.xy*2.-uResolution)/uResolution.y;
    vec3 eye=vec3(.33,.54,4.65);
    vec3 f=normalize(vec3(uCamMode==1?.12:0.,.0,0.)-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?7.4:2.89)*f+right*uv.x+cross(right,f)*uv.y);
    float floorT=rd.y<-.0001?(-1.-eye.y)/rd.y:1.e4;
    vec3 bg=skyHigh*(.085+.16*gaussianProfile(length(uv)));
    int samples=uReference!=0?96:46;
    if(floorT<15.){
        vec3 p=eye+floorT*rd;
        Lamp l=sourceAt(p,0);
        float s=slit(p);
        vec3 bench=skyLow*(.19+.10*grain(p*90.))+vec3(.004,.033,.022)*gaussianProfile(s/.76);
        float footprint=min(.22,2.*floorT/(uResolution.y*abs(rd.y)*(uCamMode==1?7.4:2.89)));
        float w=sqrt(width*width+footprint*footprint/6.);
        vec3 line=vec3(60.,870.,166.)*(width/w)*gaussianProfile(s/w);
        if(abs(s)<.4)bench+=(line*.0024*(.65+.65*grain(p*85.))+vec3(.002,.06,.022)*gaussianProfile(s/.14))*l.dir.y*shadowTo(p,l,samples);
        bg=mix(bench,bg,smoothstep(5.,15.,floorT));
    }
    vec2 span=volumeSpan(eye,rd);
    float lo=max(0.,span.x),hi=min(floorT,span.y);
    float rate=rd.z-rd.x*tilt(), center=-slit(eye)/rate;
    float T=1.;
    vec3 direct=vec3(0),bounce=vec3(0);
    if(hi>lo){
        float front=clamp(center,lo,hi);
        float a=depth(eye+lo*rd,rd,front-lo,samples);
        float b=depth(eye+front*rd,rd,hi-front,samples);
        T=exp(-a-b);
        bounce=(1.-T)*vec3(.021,.072,.097);
        float h=2.6*width/abs(rate);
        float start=max(center-h,lo),end=min(center+h,hi);
        if(end>start){
            vec3 mid=eye+rd*center;
            Lamp l=sourceAt(mid,0);
            vec3 light=shadowTo(mid,l,samples)*phaseHG(dot(rd,l.dir),.12)*exp(-a);
            int count=uReference!=0?144:64;
            vec3 dx=right,dy=cross(right,f);
            vec3 normal=vec3(-tilt(),0.,1.);
            dx-=rd*dot(dx,normal)/rate;
            dy-=rd*dot(dy,normal)/rate;
            float pixel=2.*center/(uResolution.y*(uCamMode==1?7.4:2.89));
            float ds=(end-start)/float(count);
            for(int i=0;i<count;i++){
                vec3 p=eye+(start+(float(i)+.5)*ds)*rd;
                // Stratify the projected pixel footprint within the laser plane.
                vec2 offset=fract((float(i)+.5)*vec2(.754877666,.569840296))-.5;
                p+=pixel*(dx*offset.x+dy*offset.y);
                direct+=ds*optics(p).scattering*envelope(p)*sourceAt(p,0).irradiance;
            }
            direct*=light;
            // Local variation of tracer concentration in the illuminated slab.
            vec3 flow=mid+vec3(.04*sin(angle()),.034*cos(angle()),0.);
            float mixScale=billow(flow*16.);
            direct*=mix(1.,.27+2.8*mixScale*mixScale,smoothstep(.01,.11,direct.g));
        }
    }
    vec3 L=direct+bounce+T*bg;
    if(uDebug==1){fragColor=vec4(vec3(T),1);return;}
    if(uDebug==2)L=direct;
    if(uDebug==3)L=vec3(0);
    if(uDebug==4)L=bounce;
    if(uLightMode==1)L=vec3(dot(L,vec3(.2,.52,.08)));
    fragColor=vec4(display(L),1);
}
