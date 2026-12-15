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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-27-diver-colour-chart
// Diver colour chart
uniform int uCamMode, uLightMode;
const vec3 loss=vec3(.66,.21,.072);
const vec2 pitch=vec2(.32,.36);
float phase, px;
float box(vec2 p,vec2 r,float b){
    vec2 q=abs(p)-r+b;
    return length(max(q,0.))+min(0.,max(q.x,q.y))-b;
}
vec2 tile(vec2 p){return clamp(floor(p/pitch+vec2(3,1.5)),vec2(0),vec2(5,2));}
float patchEdge(vec2 p){return box(p-(tile(p)-vec2(2.5,1))*pitch,vec2(.149,.169),.014);}
float rim(vec2 p){return box(p,vec2(1.056,.64),.075);}
float field(vec3 p){
    float d=box(vec2(2.+rim(p.xy)+.0025*bell(p.z+.041,.005),p.z+.034),vec2(2.,.048),.013);
    // Moulded mask sits above the matte inserts.
    float hole=patchEdge(p.xy);
    d=max(d,min(.004+p.z,-hole+clamp(p.z-.01,0.,.004)));
    vec2 v=vec2(abs(p.x)-.825,p.z+.034);
    float r=length(v);
    float socket=box(vec2(r,p.y-.675),vec2(.036,.053),.005);
    float neck=box(vec2(r,p.y-.746),vec2(.024,.025),.004);
    return min(d,min(min(socket+.002*bell(p.y-.706,.004),neck),max(r-.013,.76-p.y)));
}
vec3 normal(vec3 p){
    vec2 e=vec2(.0011,0);
    return normalize(vec3(field(p+e.xyy)-field(p-e.xyy),field(p+e.yxy)-field(p-e.yxy),
                          field(p+e.yyx)-field(p-e.yyx))+vec3(0,0,1e-8));
}
vec3 swatch(vec2 cell){
    const vec3 chips[6] = vec3[6](vec3(.9,.065,.025),vec3(.88,.45,.03),vec3(.74,.87,.05),
                                  vec3(.08,.66,.23),vec3(.03,.48,.76),vec3(.65,.12,.62));
    return cell.y<1.?vec3(.05+.15*cell.x):chips[int(cell.x)]*(.4+.29*cell.y);
}
float waterLight(vec2 p){
    vec2 drift=vec2(cos(phase),sin(phase));
    float a=billow(vec3(p*2.+.23*drift,1.));
    float b=billow(vec3(p*3.7-.19*drift+a,5.));
    // Approximate fold lines of two crossing, refracted wave trains.
    vec2 q=p+vec2(.33*a,.23*b);
    float h=sin(dot(q,vec2(9.,4.))+.58*drift.x)
           +.73*cos(dot(q,vec2(-4.,13.))+.5*drift.y)
           +.34*cos(dot(q,vec2(18.,-11.))+.48*drift.x);
    float crossWave=cos(dot(q,vec2(10.,-7.))+.4*drift.y)+.56*sin(19.*q.x+drift.x);
    float focus=bell(h-.32*crossWave,.17)*smoothstep(-.65,1.1,crossWave)
               +bell(crossWave+.3*h,.13)*smoothstep(-.4,1.2,h);
    return .50+.54*a+.29*b+.19*bell(h,.52)+.68*focus;
}
vec3 ocean(vec2 uv){
    float h=exp(2.1*(uv.y-.8)-.58*sq(uv.x+.6));
    float u=(uv.x+.6)/(2.2-uv.y*.55);
    float broad=billow(vec3(4.*u,uv.y*.6,.24*cos(phase)));
    float shafts=billow(vec3(25.*u,uv.y*.43,.31*cos(phase)));
    shafts*=.14+1.12*broad;
    shafts+=.35*bell(u+.15,.16)*billow(vec3(80.*u,.7*uv.y,.22*sin(phase)));
    return vec3(.001,.011,.031)+vec3(.036,.47,.61)*h*(.12+.54*broad+1.22*shafts*shafts);
}
float plankton(vec2 uv,float f,float layer){
    vec2 q=uv*f+vec2(.36*cos(phase+layer),.48*sin(phase+layer));
    vec2 i=floor(q);
    float a=lattice(vec3(i,layer));
    vec2 off=vec2(fract(a*322.),fract(a*171.))*.66+.17;
    vec2 d=fract(q)-off;
    return smoothstep(.72,1.,a)*exp(-dot(d,d)/(.0005+.0008*fract(83.*a)));
}
vec3 experiment(vec2 uv){
    phase=2.*pi*fract(uTime/3.);
    bool close=uCamMode==1;
    px=2./uResolution.y*(close?.42:1.);
    vec2 screen=close?uv*.42+vec2(-.636,.431):uv;
    float yaw=.265+.067*cos(phase), roll=.085;
    vec3 eye=normalize(vec3(sin(yaw),.14,cos(yaw)));
    vec3 right=normalize(cross(vec3(0,1,0),eye)), up=cross(eye,right);
    vec2 q=mat2(cos(roll),sin(roll),-sin(roll),cos(roll))*screen;
    vec3 ro=eye*4.6+vec3(.056,.01,0),rd=normalize(right*q.x+up*q.y-eye*4.6);
    float t=(.015-ro.z)/rd.z, end=(-.083-ro.z)/rd.z;
    vec3 p=ro+t*rd;
    float d=1.;
    for(int j=0;j<45;j++){
        d=field(p);
        if(d<.00016||t>end) break;
        t+=.88*d;
        p=ro+t*rd;
    }
    vec3 L=ocean(screen)*(uLightMode==3?2.1:1.);
    float sweep=phase-2.99;
    vec3 torch=vec3(.92*sin(sweep),.10+.14*cos(sweep),.83);
    float power=2.56*smoothstep(-.75,.35,cos(sweep));
    if(uLightMode==2)torch=vec3(-1.35,.46,.26);
    if(uLightMode==3)power=0.;
    if(t<=end&&d<.00016){
        bool fitting=p.y>.639&&abs(abs(p.x)-.825)<.038;
        float edge=patchEdge(p.xy);
        bool chip=edge<-.0002&&p.z<-.003&&!fitting;
        vec3 n=normal(p);
        vec3 albedo=chip?swatch(tile(p.xy)):vec3(.025,.031,.034);
        float tooth=grain(vec3(p.xy*370.,3.))-.5;
        if(fitting){
            albedo=p.y>.771?vec3(.095,.108,.12):vec3(.16,.19,.21);
            if(p.y>.771) albedo*=.78+.22*sin(p.y*650.+atan(p.x-sign(p.x)*.825,p.z+.034)*4.);
        }
        // Index targets mark the six column axes above their colour pairs.
        vec2 mark=vec2(mod(p.x,.32)-.16,p.y-.58);
        float index=abs(length(mark)-.012)-.0022;
        index=min(index,length(mark)-.003);
        if(abs(p.x)<.96&&p.z>.012)
            albedo=mix(albedo,vec3(.65),1.-smoothstep(-px,px,index));
        float side=abs(p.x);
        float tick=abs(mod(p.x+.02,.04)-.02);
        float len=abs(mod(p.x+.08,.16)-.08)<.01?.021:.011;
        if(side<.962&&p.z>.012)
            albedo=mix(albedo,vec3(.76),1.-smoothstep(-px,px,box(vec2(tick,p.y+.57+len),vec2(.0017,len),0.)));
        vec3 v=torch-p;
        float r=length(v);
        vec3 l=v/r;
        float depth=3.85-.25*p.y+.32*sin(phase);
        float caustic=waterLight(p.xy);
        vec3 ambient=exp(-loss*depth)*caustic*(.55+max(dot(n,normalize(vec3(-.5,1,.48))),0.));
        vec3 lamp=power*exp(-loss*r*.23)*pow(max(l.z,0.),4.)/(.08+r*r);
        float gap=max(0.,-edge);
        float ao=chip?.50+.50*smoothstep(0.,.015,gap):1.;
        float shadow=chip?smoothstep(-.003,.004,-box(p.xy+.018*l.xy/l.z-(tile(p.xy)-vec2(2.5,1))*pitch,vec2(.149,.169),.014)):1.;
        vec3 spec=reflect(rd,n);
        float glaze=pow(max(0.,dot(n,normalize(l-rd))),chip?25.:95.);
        float metal=fitting&&p.y<.771?1.:0.;
        vec3 reflection=ocean(spec.xy)*(.06+.94*metal)*smoothstep(-.45,.9,spec.y);
        reflection+=vec3(.33,.77,.92)*bell(spec.y-.74,.10)*(.085+metal);
        if(metal>.5){
            reflection+=vec3(.36,.66,.81)*(.85*bell(spec.x+.62,.18)+.39*bell(spec.x-.81,.08))
                       *(.8+.4*grain(vec3(p.y*420.,3.,2.)));
        }
        L=albedo*(ambient+lamp*shadow*max(0.,dot(l,n)))*(1.+tooth*(chip?.104:.43));
        L+=reflection+lamp*shadow*glaze*(chip?.009:.075+metal);
        vec3 trans=exp(-loss*.36*t/4.6);
        if(uLightMode==3){
            L*=.58;
            L+=vec3(.15,.77,.94)*pow(max(0.,dot(n,normalize(vec3(-.32,1,-.28)))),4.);
        }
        L=L*ao*trans+vec3(.007,.099,.17)*(1.-trans);
    }else{
        L+=vec3(.28,.83,1.)*(.27*plankton(screen,18.,2.)+.12*plankton(screen,31.,4.));
    }
    L+=plankton(screen,8.,1.)*(.067+.35*power*bell(length(screen-torch.xy),.68))*vec3(.74,.94,1.);
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    return L;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
// Scene output is linear radiance. Apply the same exposure curve across studies.
out vec4 fragColor;
void main() {
    vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
    vec2 a=vec2(.75,.25)/uResolution.y;
    vec2 b=vec2(-a.y,a.x);
    vec3 L=max(.25*(experiment(uv+a)+experiment(uv-a)+experiment(uv+b)+experiment(uv-b)),vec3(0.));
    fragColor = vec4(pow(L / (1. + L), vec3(1. / 2.2)), 1.);
}
