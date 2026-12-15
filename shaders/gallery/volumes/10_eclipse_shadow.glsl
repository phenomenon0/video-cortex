#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: medium bounded by an ellipsoid.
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-10-eclipse-shadow
// Eclipse Shadow
const float anisotropy = 0.46;
const vec3 albedo = vec3(0.88, 0.86, 0.98), ambient = vec3(0.075, 0.07, 0.11);
const vec3 skyLow = vec3(.009,.012,.020), skyHigh = vec3(.021,.027,.048);
uniform int uLightMode,uCamMode,uLoop,uOpen;
const float tau=6.283185307, R=.345;
float phase(){return tau*fract(uTime/3.);}
vec3 inSheet(vec2 q){return vec3(q,.56*q.y);}
vec3 moon(){
    float a=phase()-2.513274;
    return inSheet(vec2(-.55+.23*sin(a),.24+.16*cos(a)));
}
vec3 sun(){
    float slope=uLightMode==2?.14:uLightMode==3?.92:.49;
    return normalize(inSheet(vec2(-1.,slope))+vec3(0.,0.,uLightMode==3?-.4:0.));
}
vec3 domainExtent(){return vec3(4.5,3.4,3.);}
float thickness(vec3 p){return p.z-.56*p.y;}
float density(vec3 p){
    float r=length(vec2(p.x+3.2,p.y*1.146-4.))-4.55;
    float cloud=billow(p*2.4);
    float w=r+.012*(cloud-.5);
    float streak=grain(vec3(82.*w,p.xy*.8));
    float dust=.14+.93*grain(vec3(5.*w,p.xy*.5))+.38*streak;
    dust*=1.-.86*gaussianProfile((w-.53)/.085);
    dust*=1.-.77*gaussianProfile((w+.64)/.19);
    dust*=.46+.72*grain(vec3(w*22.,p.xy*1.4))+.25*grain(63.*p);
    return 1.15*dust*gaussianProfile(thickness(p)/.085)*(.35+1.45*cloud);
}
#define VOLUME_BLOCKER
float blockerT(vec3 o,vec3 d){
    vec3 v=o-moon();
    float b=dot(v,d), h=R*R-dot(cross(v,d),cross(v,d));
    if(h<=0.)return 1.e4;
    float t=-b-sqrt(h);
    return t>.0001?t:1.e4;
}
Lamp lighting(vec3 p){
    vec3 l=sun(), v=moon()-p;
    float x=dot(v,l), y=length(cross(v,l));
    float pen=max(.0001,.055*x);
    float visible=x<=0.?1.:smoothstep(-pen,pen,y-R);
    return distant(l,vec3(111.,70.,37.)*visible);
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-render
out vec4 fragColor;
float extinction(vec3 p){return density(p)*envelope(p);}
float marchLight(vec3 p,Lamp lamp,int count){
    float end=min(lamp.reach,volumeSpan(p,lamp.dir).y);
    if(end<=0.)return 1.;
    float ds=end/float(count), depth=0.;
    for(int j=0;j<count;j++)depth+=extinction(p+lamp.dir*((float(j)+.5)*ds))*ds;
    return exp(-depth);
}
float lightTransmission(vec3 p,Lamp lamp){return marchLight(p,lamp,uReference!=0?32:12);}
float basin(vec3 n,vec3 site,float size){
    float d=length(n-normalize(site))/size;
    return size*(.064*gaussianProfile((d-.93)/.104)-.128*(1.-smoothstep(.52,.93,d))
                 +.043*gaussianProfile(d/.15));
}
float rock(vec3 n){
    float h=.079*billow(n*4.)+.008*billow(n*27.)+.0013*grain(n*105.);
    h+=basin(n,vec3(-.48,.16,.87),.226)+basin(n,vec3(-.22,.58,.8),.12)
      +basin(n,vec3(-.62,-.41,.64),.155)+basin(n,vec3(.41,-.18,.91),.21);
    for(int k=0;k<3;k++){
        float s=k==0?2.8:k==1?8.:24.;
        // Irregular impact sites, with separate orientations per size class.
        vec3 b=k==0?n:k==1?n.yzx:n.zxy;
        b=reflect(b,normalize(vec3(.52,.39,.78)));
        vec3 q=b*s+2.4+.26*vec3(grain(b*s),grain(b*s+12.),grain(b*s-4.));
        vec3 cell=floor(q);
        vec3 c=cell+.5+.38*(vec3(lattice(cell),lattice(cell+17.),lattice(cell-5.))-.5);
        float d=length(q-c)/(.12+.14*lattice(cell+9.));
        h+=(.034*gaussianProfile((d-.88)/.16)-.09*(1.-smoothstep(.36,.88,d)))/s;
    }
    return h;
}
vec3 regolith(vec3 n){
    float a=.36*sin(phase()-2.513274);
    mat3 rot=mat3(cos(a),0.,sin(a),0.,1.,0.,-sin(a),0.,cos(a));
    vec3 q=rot*n;
    vec2 e=vec2(.003,0.);
    vec3 grad=vec3(rock(q+e.xyy)-rock(q-e.xyy),rock(q+e.yxy)-rock(q-e.yxy),rock(q+e.yyx)-rock(q-e.yyx))/(2.*e.x);
    vec3 normal=normalize(q-.62*(grad-q*dot(q,grad)));
    float incidence=dot(n,sun());
    float lit=max(0.,dot(normal,rot*sun()))*smoothstep(-.08,.12,incidence);
    float fill=max(0.,dot(normal,rot*normalize(vec3(.7,-.25,.6))));
    return (.39+.63*smoothstep(.18,.83,.69*billow(5.*q)+.31*billow(19.*q)))*(vec3(.95,.65,.39)*lit+vec3(.019,.039,.075)*fill+vec3(.004,.006,.01));
}
vec3 stars(vec2 q){
    vec2 cell=floor(q);
    float h=lattice(vec3(cell,1.));
    vec2 offset=vec2(lattice(vec3(cell,3.)),lattice(vec3(cell,5.)));
    float r=length(fract(q)-.2-.6*offset);
    return vec3(.67,.8,1.)*smoothstep(.88,1.,h)*(.42*gaussianProfile(r/.048)+.038*gaussianProfile(r/.14));
}
// Filmic fit by Krzysztof Narkowicz.
vec3 film(vec3 x){return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(1./2.2));}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(0.,0.,4.9);
    vec2 screen=uCamMode==1?moon().xy+vec2(.13,-.06)+.55*uv:1.35*uv;
    vec3 rd=normalize(vec3(screen,-eye.z));
    vec3 bg=vec3(.004,.009,.023)+.36*stars(screen*11.)+.13*stars(screen*22.);
    float hit=blockerT(eye,rd);
    vec3 delta=moon()-eye;
    float edge=R-length(cross(delta,rd));
    float px=(uCamMode==1?1.1:2.7)/uResolution.y;
    if(edge>-.6*px){
        if(hit>100.)hit=dot(delta,rd);
        bg=mix(bg,regolith(normalize(eye+rd*hit-moon())),smoothstep(-.6*px,.6*px,edge));
    }
    float vel=-thickness(rd);
    float lo=(eye.z-.32)/vel,hi=min(hit,(eye.z+.32)/vel);
    vec3 scatter=vec3(0.);
    float T=1.;
    int count=uReference!=0?144:64;
    float ds=max(0.,hi-lo)/float(count);
    vec3 mid=eye+rd*(eye.z/vel);
    // For a light parallel to the sheet, scale the midplane column by height.
    float optical=-log(max(.00001,lightTransmission(mid,distant(sun(),vec3(1.)))));
    for(int i=0;i<count;i++){
        vec3 p=eye+rd*(lo+(float(i)+.5)*ds);
        float sigma=extinction(p);
        Lamp lamp=lighting(p);
        float stepT=segmentTransmission(sigma,ds);
        float atten=uLightMode==3?lightTransmission(p,lamp):exp(-optical*gaussianProfile(thickness(p)/.085));
        vec3 source=ambient*.55+lamp.irradiance*phaseHG(dot(rd,lamp.dir),anisotropy)*atten;
        scatter+=T*(1.-stepT)*source*albedo;
        T*=stepT;
        if(T<.02)break;
    }
    vec3 color=film(scatter+T*bg);
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):color,1.);
}
