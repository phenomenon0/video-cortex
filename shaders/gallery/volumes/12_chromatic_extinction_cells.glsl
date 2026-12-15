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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-12-chromatic-extinction-cells
// Two absorbing columns overlap in projection. The crossing multiplies their RGB transmissions.
const int sourceCount = 1;
const vec3 skyLow = vec3(.48, .55, .61), skyHigh = vec3(.75, .83, .92),
           floorTint = vec3(.14, .13, .12);
vec3 domainExtent() {
    return vec3(2.52, 1.7, 1.42);
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-components
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform int uLightMode, uCamMode;
uniform float uOpen, uLoop;
out vec4 fragColor;
const float R=.895,H=.105;
vec3 center(int i){
    return vec3((i==0?-1.:1.)*(.467+.3*uOpen),-.166,i==0?.24:-.24);
}
vec3 dye(vec3 p,int i){
    float y=p.y+.11*sin(3.7*p.x+2.*p.z+float(i)*2.);
    float c=smoothstep(-.48,.42,i==0?y:-y);
    float r=length(p.xy);
    c+=.12*sin(8.*y+3.*p.x)*exp(-5.*y*y);
    float edge=1.-.83*smoothstep(.849,.86,r);
    return (i==0?vec3(.64,14.,24.):vec3(22.,6.,.82))*edge*(.39+.73*c);
}
Medium optics(vec3 p){
    vec3 k=vec3(0.);
    for(int i=0;i<2;i++){
        vec3 q=p-center(i);
        if(length(q.xy)<R && abs(q.z)<H && p.y>=-1.) k+=dye(q,i);
    }
    return Medium(k,.024*k,vec3(0.),0.);
}
Lamp sourceAt(vec3 p,int j){
    vec3 l=uLightMode==2?vec3(.88,.65,-.48):uLightMode==3?vec3(.05,1.,-1.3):vec3(-.48,1.,-.69);
    return distant(l,vec3(6.));
}
// Intersect the cylindrical blank, its parallel faces and the ground cut.
vec2 chord(vec3 p,vec3 d){
    float a=max(1.e-9,dot(d.xy,d.xy)),b=dot(p.xy,d.xy);
    float h=b*b-a*(dot(p.xy,p.xy)-R*R);
    if(h<=0.)return vec2(1.,-1.);
    vec2 t=(-b+vec2(-1.,1.)*sqrt(h))/a;
    vec2 z=(vec2(-H,H)-p.z)/d.z;
    t=vec2(max(max(t.x,0.),min(z.x,z.y)),min(t.y,max(z.x,z.y)));
    float cut=(-.834-p.y)/(abs(d.y)<1.e-7?1.e-7:d.y);
    if(d.y>0.) t.x=max(t.x,cut); else t.y=min(t.y,cut);
    return t;
}
vec3 shadowTo(vec3 p,Lamp lamp,int samples){
    vec3 tau=vec3(0.);
    for(int i=0;i<2;i++){
        vec3 q=p-center(i);
        vec2 t=chord(q,lamp.dir);
        t.y=min(t.y,lamp.reach);
        if(t.y>t.x){
            int count=uReference!=0?12:4;
            for(int j=0;j<count;j++){
                float u=(float(j)+.5)/float(count);
                tau+=dye(q+lamp.dir*mix(t.x,t.y,u),i)*((t.y-t.x)/float(count));
            }
        }
    }
    return exp(-tau);
}
vec3 incident(vec3 p,vec3 viewRay,Medium m,int samples){
    Lamp l=sourceAt(p,0);
    return l.irradiance*shadowTo(p,l,samples)*phaseHG(dot(viewRay,l.dir),m.g);
}

vec3 studio(vec3 r){
    float rim=smoothstep(.06,.4,abs(r.x));
    float panel=smoothstep(.91,.96,dot(r,normalize(vec3(-.8,.24,.5))));
    float strip=smoothstep(.94,.97,dot(r,normalize(vec3(.9,.32,.2))));
    float boxLight=smoothstep(.994,.999,dot(r,normalize(vec3(-.46,-.11,1.))));
    return vec3(.015+.52*boxLight+.16*rim+panel*5.+strip*3.+2.4*smoothstep(.72,.79,r.y)
             +.57*smoothstep(.25,.6,-r.y)+.7*smoothstep(.5,.9,-r.z));
}
vec3 normalAt(vec3 p){
    vec3 gap=vec3(R-length(p.xy),H-abs(p.z),p.y+.834);
    vec3 w=max(.023-gap,0.);
    return normalize(w.x*vec3(p.xy/R,0.)+vec3(0.,-w.z,w.y*sign(p.z)));
}
vec3 face(vec3 q,vec3 d,out float f){
    vec3 n=normalAt(q);
    f=.041+.959*pow(clamp(1.-abs(dot(n,d)),0.,1.),5.);
    return studio(reflect(d,n))*f;
}
// Refract into each blank. Approximate exit radiance with a single
// environment lookup and continue along the original line between cells.
vec3 cells(vec3 o,vec3 d,vec3 bg,out vec3 T,out vec3 scatter){
    T=vec3(1.); scatter=vec3(0.);
    vec3 surface=vec3(0.),through=vec3(1.);
    for(int i=0;i<2;i++){
        vec3 p=o-center(i);
        vec2 t=chord(p,d);
        if(t.y<=t.x)continue;
        vec3 a=p+d*t.x;
        vec3 n=normalAt(a);
        vec3 inside=refract(d,n,1./1.49);
        if(abs(inside.z)<.00001)inside.z=.00001;
        float distanceIn=max(0.,chord(a,inside).y);
        vec3 b=a+inside*distanceIn;
        vec3 exitN=normalAt(b);
        float cosExit=abs(dot(exitN,inside));
        float tir=1.-smoothstep(.727,.759,cosExit);
        float f,g;
        vec3 front=face(a,d,f),back=face(b,inside,g);
        back=mix(back,studio(reflect(inside,exitN))*.42,tir);
        g=mix(g,1.,tir);
        vec3 tau=vec3(0.);
        int count=uReference!=0?16:4;
        for(int j=0;j<count;j++){
            vec3 q=mix(a,b,(float(j)+.5)/float(count));
            tau+=optics(q+center(i)).extinction;
        }
        vec3 tr=exp(-tau*(distanceIn/float(count)));
        Medium m=optics(.5*(a+b)+center(i));
        scatter+=through*(1.-f)*.024*(1.-tr)*incident(.5*(a+b)+center(i),d,m,1);
        surface+=through*(front+(1.-f)*tr*back);
        through*=tr*(1.-f)*(1.-g);
        T*=tr;
    }
    return through*bg+surface+scatter;
}
vec3 render(vec2 uv){
    float phase=6.28318531*fract(uTime/3.);
    float az=.04+.48*sin(phase-.56);
    vec3 target=vec3(0.,-.12,0.);
    vec3 eye=target+vec3(5.7*sin(az),1.02+.28*cos(phase),5.7*cos(az));
    vec3 forward=normalize(target-eye),right=normalize(cross(forward,vec3(0,1,0)));
    vec3 d=normalize((uCamMode==1?9.7:3.95)*forward+right*uv.x+cross(right,forward)*uv.y);
    vec3 sky=mix(vec3(1.12,1.07,.98),vec3(.13,.18,.25),smoothstep(-.34,.10,d.y));
    sky*=max(.3,1.-.34*uv.x*uv.x);
    vec3 bg=sky;
    if(d.y<-.001){
        vec3 p=eye+d*((-1.-eye.y)/d.y);
        float fade=smoothstep(1.4,7.,-p.z);
        if(fade<1.){
            Lamp l=sourceAt(p,0);
            vec3 light=vec3(0.);
            for(int j=0;j<9;j++){
                float angle=2.4*float(j);
                vec3 dir=normalize(l.dir+.014*sqrt(float(j))*vec3(cos(angle),0.,sin(angle)));
                light+=shadowTo(p,Lamp(dir,8.,l.irradiance),1)/9.;
            }
            float ao=1.;
            for(int i=0;i<2;i++){
                vec3 v=p-center(i);
                float h=length(max(abs(v.xz)-vec2(.323,H),0.));
                ao*=1.-.86*exp(-h*24.);
            }
            vec3 tmp,s;
            vec3 reflection=cells(p,reflect(d,vec3(0,1,0)),sky,tmp,s);
            bg=mix(ao*mix(vec3(.046)+.46*light,reflection,.16),sky,fade);
        }
    }
    vec3 T,S;
    vec3 c=cells(eye,d,bg,T,S);
    if(uDebug==1)return T;
    if(uDebug==2)c=S;
    if(uDebug>=3)c=vec3(0.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec2 offset=vec2(.75,.25)/uResolution.y;
    vec2 other=vec2(-offset.y,offset.x);
    fragColor=vec4(.25*(render(uv-offset)+render(uv+offset)+render(uv-other)+render(uv+other)),1.);
}
