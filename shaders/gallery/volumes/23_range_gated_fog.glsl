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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-common
// Series III: orthographic sections use scene units; angular views use radians.
vec3 domainExtent() {
    return vec3(1.);
}
const float pi = 3.14159265359;
float sq(float x) {
    return x * x;
}
float bell(float x, float width) {
    return exp(-sq(x / width));
}
float sphereMask(vec2 uv, float radius) {
    return 1. - smoothstep(radius - .003, radius + .003, length(uv));
}
vec3 nightSky(vec2 uv) {
    vec2 cell = uv * 105.;
    float seed = lattice(vec3(floor(cell), 3.));
    vec2 offset = vec2(fract(seed * 51.), fract(seed * 341.)) * .6 + .2;
    float star =
        exp(-55. * dot(fract(cell) - offset, fract(cell) - offset)) * smoothstep(.945, 1., seed);
    return vec3(.002, .004, .011) + star * vec3(.9, .94, 1.);
}
vec3 daylight(vec2 uv) {
    float haze = exp(-3. * max(uv.y + .38, 0.));
    float mist = billow(vec3(2.8 * uv + vec2(.013 * uTime, 0.), 2.));
    return mix(vec3(.070, .16, .33), vec3(.48, .50, .52), haze) * (.82 + .32 * mist);
}
vec3 wavelengthMicrons() {
    return vec3(.65, .55, .45);
}
float scatteringAngle(vec2 slope) {
    return atan(length(slope));
}
vec3 interfaceTransmission(vec3 cosI, vec3 cosT, vec3 index) {
    vec3 rs = (cosI - index * cosT) / max(cosI + index * cosT, vec3(1.e-8));
    vec3 rp = (index * cosI - cosT) / max(index * cosI + cosT, vec3(1.e-8));
    return 1. - .5 * (rs * rs + rp * rp);
}
// Prism deviation distribution: uniform incident flux sampled in impact parameter.
vec3 iceRefraction(float angle, float blur) {
    vec3 index = vec3(1.307, 1.311, 1.317), sum = vec3(0.);
    for (int j = 0; j < 256; j++) {
        float incidence = asin((float(j) + .5) / 256.);
        vec3 exitSine = index * sin(pi / 3. - asin(sin(incidence) / index));
        vec3 deviation = incidence + asin(clamp(exitSine, -1., 1.)) - pi / 3.;
        vec3 weight = exp(-pow(abs((angle - deviation) / blur), vec3(2.)));
        vec3 entry = asin(sin(incidence) / index), exitAngle = pi / 3. - entry;
        vec3 cosOut = sqrt(max(vec3(0.), 1. - exitSine * exitSine));
        vec3 transmission = interfaceTransmission(vec3(cos(incidence)), cos(entry), index) *
                            interfaceTransmission(cos(exitAngle), cosOut, 1. / index);
        sum += weight * transmission * (1. - step(vec3(1.), exitSine));
    }
    return sum / (256. * blur);
}

// Equal-weight disk quadrature matching the radial second moment of a uniform disk.
vec2 diskOffset(int sampleIndex, float radius) {
    if (sampleIndex == 0)
        return vec2(0.);
    float phi = .5 * pi * float(sampleIndex - 1);
    return sqrt(5. / 8.) * radius * vec2(cos(phi), sin(phi));
}
float diskSampleAngle(vec2 slope, int sampleIndex, float radius) {
    vec3 view = normalize(vec3(slope, 1.)),
         source = normalize(vec3(diskOffset(sampleIndex, radius), 1.));
    return atan(length(cross(view, source)), dot(view, source));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-23-range-gated-fog
// Range gated fog
uniform int uCamMode, uLightMode;
uniform float uOpen, uLoop;
float phase, gate;
const float base=-.46;
float mask(float d,float w){return 1.-smoothstep(-w,w,d);}
float box(vec2 p,vec2 b){
    vec2 v=abs(p)-b;
    return length(max(v,0.))+min(0.,max(v.x,v.y));
}
float density(vec3 p){
    vec3 a=p*vec3(2.2,5.,2.8)+vec3(.17*cos(phase),.06*sin(phase),.1*sin(phase));
    float curl=grain(a*.82+4.);
    a.y+=1.65*(curl-.5);
    a.x+=.48*grain(a.yzx*1.9);
    a.y+=.41*(grain(a*2.12)-.5);
    vec3 fold=a+curl*.55;
    fold.y+=.26*(grain(fold*3.4)-.5);
    float n=.78*billow(fold)+.14*grain(fold*7.42)+.08*grain(fold*13.7);
    float vapor=smoothstep(.36,.68,n+.13*(curl-.5));
    return .065+(.24+.95*exp(-5.*(p.y-base)))*vapor;
}
float response(float t){return bell(2.*t-gate,.54);}
vec3 signFace(vec2 p,bool farBoard,float border,float w){
    float r=length(p), axis=min(abs(p.x),abs(p.y));
    float speck=grain(vec3(p*650.,1.));
    float grime=billow(vec3(p*vec2(49.,13.),2.));
    vec3 dye=farBoard?vec3(.022,.62,.82):vec3(.94,.129,.009);
    float shine=.5+.5*sin(7.*p.x+4.*p.y);
    vec3 steel=vec3(.135,.17,.2)*(.16+shine+speck*.28+1.3*bell(p.y+.8*p.x-.18,.045));
    vec3 c=dye*(.76+.42*speck+.24*(grime-.5));
    c=mix(c,vec3(.009,.016,.021),mask(axis-.013,w));
    // Printed radial scale and fiducials
    float angle=atan(p.y,p.x+1.e-7);
    float tick=abs(fract(angle*32./pi+.5)-.5)*.012;
    float major=abs(fract(angle*8./pi+.5)-.5)*.048;
    float scale=min(max(tick-.00082,abs(r-.12)-.005),
                    max(major-.0016,abs(r-.124)-.009));
    c=mix(c,vec3(.013,.016,.018),mask(scale,w));
    c*=1.-.48*bell(border-.033,.004);
    c+=vec3(.26,.22,.17)*bell(border-.036,.0011);
    float printLine=min(abs(r-.102)-.002,abs(r-.038)-.003);
    printLine=min(printLine,abs(border-.046)-.002);
    c=mix(c,vec3(.93,.91,.79),mask(printLine,w));
    c=mix(c,vec3(.012,.021,.028),mask(border-.032,w));
    c=mix(c,steel,mask(border-.018,w));
    c*=1.-.8*bell(border-.015,.002);
    c+=vec3(.85,.94,1.)*bell(border-.005,.0025)*(.1+shine);
    vec2 b=abs(p)-(farBoard?vec2(.194):vec2(.209,.279));
    float h=length(b);
    c*=1.-.74*bell(h,.015);
    c=mix(c,steel+.65*bell(h-.008,.002),mask(h-.011,w));
    c+=.62*bell(h-.007,.002)*smoothstep(-.005,.006,b.y);
    c*=1.-.94*mask(max(abs(b.y),dot(abs(b),vec2(.866,.5)))-.004,w);
    return c;
}
// Finite vertical cylinder with an annular shoulder visible around the next tier.
void mount(vec3 o,vec3 d,float bottom,float top,float radius,inout float hit,inout vec3 c){
    float a=dot(d.xz,d.xz),b=dot(o.xz,d.xz);
    float disc=b*b-a*(dot(o.xz,o.xz)-radius*radius);
    if(disc<0.)return;
    float t=(-b-sqrt(disc))/a;
    float cap=((d.y>0.?bottom:top)-o.y)/(abs(d.y)<1.e-6?1.e-6:d.y);
    float y=o.y+t*d.y;
    if(t>0. && t<hit && y>=bottom && y<=top){
        hit=t;
        vec2 n=(o.xz+t*d.xz)/radius;
        float x=dot(n,normalize(vec2(-d.z,d.x)));
        c=vec3(.26,.34,.41)*(.095+1.8*bell(x+.38,.18)+.58*bell(x-.77,.09)+.21*bell(x,.55));
        c*=.68+.5*grain(vec3(y*250.,x,4.));
        c+=.29*bell(y-top+.003,.0016);
    }
    if(cap>0. && cap<hit && length(o.xz+cap*d.xz)<=radius){
        hit=cap;
        c=vec3(.24,.31,.38)*(.66+.36*grain((o+d*cap)*200.));
    }
}
vec3 panels(vec3 o,vec3 d,inout float hit){
    vec3 c=vec3(0.);
    for(int i=0;i<2;i++){
        bool f=i==1;
        vec3 center=f?vec3(.55,.045,-2.58):vec3(-.32,.015,-1.35);
        vec3 n=normalize(vec3(f?-.32:.35,0.,1.));
        vec3 side=vec3(n.z,0.,-n.x);
        if(dot(d,n)>=-.0001)continue;
        float t=dot(center-o,n)/dot(d,n);
        vec3 v=o+d*t-center;
        vec2 q=vec2(dot(v,side),v.y);
        float edge=f?.29-length(q):.032-box(q,vec2(.198,.268));
        float w=.49*t/uResolution.y*(uCamMode==1?.42:1.);
        if(t>0. && t<hit && edge>0.){
            hit=t;
            c=signFace(q,f,edge,w)*mix(1.95,3.5,float(i));
        }
        // Rear plate built up to the tangent of the post. Parallel sections
        // sample the narrow rolled edge outside the printed face.
        for(int k=1;k<=6;k++){
            float depth=.0035*float(k);
            float back=t-depth/dot(d,n);
            vec3 bp=o+d*back-center;
            vec2 bq=vec2(dot(bp,side),bp.y);
            float lip=f?.29-length(bq):.032-box(bq,vec2(.198,.268));
            if(back>0. && back<hit && lip>0.){
                hit=back;
                c=vec3(.095,.132,.16)*(.45+.43*bell(depth-.006,.003));
            }
        }
        vec3 local=o-vec3(center.x,base,center.z)+.045*n;
        mount(local,d,0.,.021,.098,hit,c);
        mount(local,d,.021,.070,.041,hit,c);
        mount(local,d,.078,center.y-base,.024,hit,c);
        mount(local,d,.070,.078,.044,hit,c);
    }
    return c;
}
vec3 experiment(vec2 uv){
    phase=2.*pi*fract(uTime/3.);
    gate=3.99-1.36*cos(phase-2.15);
    if(uCamMode==1) uv=uv*.42+vec2(-.64,.46);
    vec3 d=normalize(vec3(.44*uv.x,.44*uv.y-.09,-1.-.09*.44*uv.y));
    float ground=base/min(d.y,-.0001),hit=min(ground,3.6);
    vec3 surface=panels(vec3(0.),d,hit);
    bool floorHit=hit==ground;
    vec3 bounce=vec3(0.);
    if(floorHit){
        vec3 p=d*hit;
        float wet=billow(vec3(p.xz*6.,1.));
        float grit=grain(vec3(p.xz*220.,3.));
        float sheen=smoothstep(.39,.61,wet);
        vec3 ref=reflect(d,vec3(0,1,0));
        ref.xy+=(vec2(grit,grain(vec3(p.xz*vec2(42.,130.),5.)))-.5)*mix(.16,.025,sheen);
        float path=4.;
        vec3 mirror=panels(p,normalize(ref),path);
        bounce=mirror*(.009+.14*response(hit+path))*sheen;
        float ao=min(length(p.xz-vec2(-.336,-1.39)),length(p.xz-vec2(.564,-2.62)));
        surface=vec3(.17,.23,.28)*(.12+grit*grit*.59)*(.45+wet)*(1.-.65*sheen)*smoothstep(.08,.20,ao);
    }
    int steps=uReference!=0?96:48;
    float ds=hit/float(steps),T=1.;
    vec3 light=vec3(0.);
    vec2 key=uLightMode==2?vec2(-1.1,.04):uLightMode==3?vec2(.0,.32):vec2(.78,.45);
    float shaft=bell(length((d.xy/.44-key)*vec2(.77,1.)),.54);
    for(int j=0;j<steps;j++){
        float t=(float(j)+.5)*ds;
        vec3 p=t*d;
        float rho=density(p);
        float tr=segmentTransmission(rho,ds);
        light+=T*(1.-tr)*(vec3(.28,.64,.86)*T*response(t)+
               vec3(.29,.53,.72)*(.038+shaft*.68)*smoothstep(.1,1.8,t));
        T*=tr;
        if(T<.02)break;
    }
    return light+T*(surface*(.014+T*response(hit))+bounce)+vec3(.002,.004,.008);
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
// ACES fit by Krzysztof Narkowicz.
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 x=max(experiment(uv),vec3(0.));
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    x=x*(2.51*x+.03)/(x*(2.43*x+.59)+.14);
    fragColor=vec4(pow(clamp(x,0.,1.),vec3(1./2.2)),1.);
}
