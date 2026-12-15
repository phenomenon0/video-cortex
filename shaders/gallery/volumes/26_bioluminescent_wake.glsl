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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-26-bioluminescent-wake
// Bioluminescent wake
uniform int uLightMode, uCamMode, uLoop;
uniform float uOpen;
const float TAU=6.28318530718;
float pixel;
float track(float t){return .085*sin(TAU*t/3.);}
vec2 course(float t){return normalize(vec2(.8,.085*TAU/3.*cos(TAU*t/3.)));}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Periodic water coordinates. One camera traverse is 2.4 units.
float n(vec2 p,float count){
    p*=count/2.4;
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    float a=mod(i.x,count),b=mod(i.x+1.,count);
    return mix(mix(lattice(vec3(a,i.y,1)),lattice(vec3(b,i.y,1)),f.x),
               mix(lattice(vec3(a,i.y+1.,1)),lattice(vec3(b,i.y+1.,1)),f.x),f.y)-.5;
}
float fb(vec2 p){
    return n(p,11.)+.5*n(p,23.)+.26*n(p,47.)+.14*n(p,97.)+.08*n(p,199.);
}
float mask(float d){return 1.-smoothstep(-pixel,pixel,d);}
float rect(vec2 p,vec2 h,float r){
    vec2 d=abs(p)-h+r;
    return length(max(d,0.))+min(0.,max(d.x,d.y))-r;
}
float beam(float x){
    return .074*(1.-.14*sq((x+.025)/.21)-.86*sq(max(x+.025,0.)/.255));
}
float hull(vec2 p){return max(abs(p.y)-beam(p.x),-p.x-.21+2.*sq(p.y));}
vec3 launch(vec2 p,vec3 sea){
    float d=hull(p),y=abs(p.y);
    vec3 rim=mix(vec3(.025,.05,.08),vec3(.33,.52,.57),.5+.45*sin(p.x*23.+sign(p.y)));
    vec3 c=vec3(.011,.022,.031)+vec3(.01,.58,.78)*bell(d,.002);
    c=mix(c,rim,mask(d+.004));
    vec3 wood=vec3(.21,.071,.023)*(.64+.52*n(p*vec2(.4,6.),97.)+.12*cos(p.y*720.)+.35*bell(d+.024,.009));
    c=mix(c,wood,mask(d+.009));
    c=mix(c,rim,mask(abs(d+.014)-.001));
    vec2 q=p+vec2(.055,0);
    float well=rect(q,vec2(.111,.048),.015);
    c=mix(c,vec3(.011,.009,.012),mask(well));
    // Recessed sole, two forward bucket seats and a full aft bench.
    vec3 sole=vec3(.047,.026,.019)*(.74+.2*cos(p.y*630.));
    c=mix(c,sole,mask(well+.005)*smoothstep(0.,.017,-well));
    vec2 s=q.x<-.027?vec2(q.x+.075,p.y):vec2(q.x-.014,y-.021);
    float halfW=q.x<-.027?.041:.018;
    float seat=rect(s,vec2(.023,halfW),.007);
    c*=1.-.85*bell(max(0.,seat-.002),.006);
    float bolster=bell(s.x+.017,.005)+.43*bell(abs(s.y)-halfW+.004,.003);
    float pleat=.075*cos(s.y*880.)*smoothstep(.0,.01,-seat);
    vec3 leather=vec3(.38,.245,.143)*(.44+bolster+pleat+.35*smoothstep(-.01,.01,s.x));
    leather*=.45+.55*smoothstep(0.,.003,-seat);
    c=mix(c,leather,mask(seat));
    float wheel=length(q-vec2(.056,-.021));
    c=mix(c,rim,mask(abs(wheel-.009)-.0014));
    vec2 spoke=q-vec2(.056,-.021);
    c=mix(c,rim,mask(min(abs(spoke.x),abs(spoke.y))-.0008)*mask(wheel-.009));
    c=mix(c,rim,mask(wheel-.0025));
    float glass=max(abs(q.x+2.6*y*y-.093)-.026,y-.051);
    c=mix(c,rim,mask(glass));
    c=mix(c,vec3(.007,.026,.043)+vec3(.13,.23,.28)*bell(q.x-.094-.28*p.y+.007*sin(30.*p.y+3.*course(uTime).y),.009),mask(glass+.003));
    c=mix(c,rim,mask(rect(vec2(p.x+.185,p.y),vec2(.008,.035),.002)));
    c=mix(c,vec3(.02),mask(max(abs(p.x+.185)-.006,abs(p.y)-.032))*(.5+.5*cos(p.y*990.)));
    c+=vec3(1.,.72,.34)*bell(length(p-vec2(.164,0)),.006)*3.;
    c+=vec3(.35,.57,.63)*bell(d+.006,.0014)*(.6+.4*cos(62.*p.x+7.*course(uTime).y));
    c+=vec3(.09,.37,.42)*bell(d+.004,.005)*smoothstep(.04,.16,p.x);
    return mix(sea,c,mask(d));
}
// Compact luminous flashes with footprint filtering and periodic, jittered centres.
float flashes(vec2 w,float cells){
    vec2 z=w*(cells/2.4),id=floor(z);
    id.x=mod(id.x,cells);
    float seed=lattice(vec3(id,6.));
    vec2 delta=fract(z)-.5-.59*(vec2(lattice(vec3(id,4.)),lattice(vec3(id,5.)))-.5);
    float v=.008+sq(pixel*cells/2.4)*.45;
    return smoothstep(.64,.98,seed)*exp(-dot(delta,delta)/v)*.008/v*(1.-smoothstep(.165,.205,length(delta)));
}
vec3 experiment(vec2 uv){
    float t=3.*fract(uTime/3.),a=t*TAU/3.;
    float zoom=uCamMode==1?.43:1.;
    pixel=zoom/uResolution.y;
    vec2 r=turn(-.39)*(uv*zoom)-(uCamMode==1?vec2(.19,0):vec2(.58,0));
    vec2 h=course(t),p=vec2(dot(r,h),dot(r,vec2(-h.y,h.x)));
    vec2 w=r+vec2(.8*t,track(t));
    float x=.22-r.x;
    float lag=max(-r.x,0.)/.8;
    float center=track(t-lag)-track(t)+max(r.x,0.)*h.y/h.x;
    float crossDist=mix(p.y,r.y-center,smoothstep(.24,.69,x));
    float age=max(x,0.);
    vec2 flow=w-vec2(0.,.12*crossDist);
    vec2 ed=vec2(fb(flow),fb(flow+9.));
    vec2 sw=flow+.064*ed;
    float curls=fb(sw*3.)+.22*n(sw,349.);
    float bubbles=n(flow+.019*ed,281.)+.65*n(flow,541.);
    float y=abs(crossDist+(.011+.053*age)*ed.x);
    float wing=mix(max(0.,beam(p.x))+.006,.32*age+.009,smoothstep(.085,.27,x));
    float spread=.013+.055*age;
    float ridge=y-wing+spread*curls;
    float gate=smoothstep(-.007,.044,.213-p.x);
    float trail=gate*exp(-1.27*age);
    float wash=max(0.,-p.x-.20);
    float jet=bell(crossDist+.032*ed.y,.046+.079*wash)*smoothstep(.18,.23,-p.x)*exp(-2.25*wash);
    float chop=sin(49.*age-23.*y+4.*ed.y+1.7*curls);
    float secondary=bell(ridge+spread*(2.4+.54*chop),spread*.54)*trail;
    float breaking=trail*bell(ridge,spread);
    float halo=trail*bell(ridge,spread*3.)+.45*jet;
    float glow=breaking*(.64+.61*curls)+.125*halo+jet*(.63+.43*curls)+.21*secondary;
    float foam=smoothstep(.28,.97,glow+.48*curls+.49*bubbles)*min(1.,glow*3.);
    vec2 seaUV=vec2(w.x,2.7*w.y)+.092*ed+vec2(0.,.025*sin(a));
    float wave=fb(seaUV)+.07*n(seaUV,301.);
    float slope=wave+.097*sin(80.*seaUV.y+17.*wave+2.*a)+.21*n(seaUV,57.)+.08*n(seaUV,148.);
    vec3 sea=vec3(.001,.004,.011)+vec3(.009,.027,.052)*sq(.56+.68*wave);
    float light=uLightMode==2?-.76:uLightMode==3?.12:.79;
    sea+=vec3(.16,.28,.39)*smoothstep(.24,.84,slope)*(.06+bell(uv.x-.56*uv.y+light,.48));
    float spark=flashes(w,278.)+.6*flashes(w+3.7,413.);
    sea+=vec3(.001,.108,.49)*halo+vec3(.001,.68,1.02)*glow*(.69+.47*wave+spark*17.*smoothstep(-.45,.35,curls+.45*bubbles)+.51*bubbles);
    sea+=foam*vec3(.44,.72,.91)*(.81+.72*bubbles);
    sea*=1.-.61*bell(max(hull(p),0.),.009);
    return launch(p,sea);
}
// Filmic fit by Krzysztof Narkowicz
out vec4 fragColor;
void main(){
    vec3 c=max(experiment((2.*gl_FragCoord.xy-uResolution)/uResolution.y),vec3(.003));
    if(uLightMode==1)c=vec3(dot(c,vec3(.21,.72,.07))*.72);
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
