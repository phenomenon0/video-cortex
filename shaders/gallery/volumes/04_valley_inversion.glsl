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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-04-valley-inversion
// Valley Inversion
const float anisotropy = 0.57;
const vec3 albedo = vec3(0.97, 0.93, 0.89), ambient = vec3(0.18, 0.22, 0.33);
const vec3 skyLow = vec3(0.0864, 0.1056, 0.1584), skyHigh = vec3(0.144, 0.176, 0.264);
uniform int uLightMode,uCamMode,uLoop;
out vec4 fragColor;

float cycleAngle(){return 6.283185307*fract(uTime/3.);}
vec3 domainExtent(){return vec3(8.,1.85,12.);}
float n2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(lattice(vec3(i,0)),lattice(vec3(i+vec2(1,0),0)),f.x),
               mix(lattice(vec3(i+vec2(0,1),0)),lattice(vec3(i+1.,0)),f.x),f.y);
}
float plume(vec2 p){
    float v=0.,w=.51;
    for(int j=0;j<6;j++){
        v+=w*n2(p);
        p=mat2(1.72,-1.15,1.15,1.72)*p+3.51;w*=.51;
    }
    return v;
}
float cap(vec2 p,bool fine){
    vec2 q=p*vec2(2.8,4.4);
    float a=cycleAngle()-3.4*p.x-1.3*p.y+2.*n2(p*2.);
    q+=vec2(.46*cos(a),.28*sin(a))+.81*n2(q);
    return -.43+.227*(plume(q*1.38)-.5)+.037*sin(a)+.018*sin(2.*a+q.y)+(fine?.081*(plume(q*5.1+sin(a))-.5):0.);
}
float density(vec3 p){
    float h=cap(p.xz,true)-p.y;
    return 14.*smoothstep(-.045,.045,h)*exp(-1.6*max(h,0.));
}
Lamp lighting(vec3 p){
    vec3 l=vec3(.234,.118,1.);
    if(uLightMode==2)l=vec3(-.54,.075,1.);
    if(uLightMode==3)l=vec3(-.05,.16,1.);
    return distant(l,vec3(1.45,.76,.33));
}
float extinction(vec3 p){return max(0.,density(p))*envelope(p);}
float marchLight(vec3 p,Lamp lamp,int count){
    float end=min(lamp.reach,min(volumeSpan(p,lamp.dir).y,max(0.,(-.19-p.y)/max(.001,lamp.dir.y))));
    float ds=end/float(count),od=0.;
    for(int j=0;j<count;j++){
        vec3 q=p+lamp.dir*((float(j)+.5)*ds);
        float h=cap(q.xz,uReference!=0)-q.y;
        od+=14.*smoothstep(-.051,.051,h)*exp(-1.6*max(h,0.))*envelope(q)*ds;
        if(od>5.)break;
    }
    return exp(-od);
}
float lightTransmission(vec3 p,Lamp lamp){return marchLight(p,lamp,uReference!=0?32:12);}
float relief(float x,float seed){
    float r=0.,amp=.55;
    for(int k=0;k<10;k++){
        r+=amp*(n2(vec2(x,seed))-.5);
        x=x*2.13+9.;seed+=3.;amp*=.54;
    }
    return r;
}
// Perspective cross sections of alternating spurs.
float crest(float s,int k){
    float r=relief(s*6.2+float(k)*11.,float(k)*5.23);
    if(k==0)return -.73-.99*s+.22*r;
    if(k==1)return -.52+.81*s+.17*r;
    if(k==2)return -.31-.56*s+.23*r+.14*gaussianProfile((s+.19)/.106);
    if(k==3)return -.20+.44*s+.20*r;
    if(k==4)return -.082-.32*s+.21*r;
    if(k==5)return -.02+.085*abs(s)+.165*r;
    return .052-.082*s+.205*r;
}
float fir(float x,float h,float seed){
    float id=floor(x),v=lattice(vec3(id,seed,1));
    float d=abs(fract(x)-.34-.32*v);
    float y=h/(.19+.81*v);
    float b=.43*(1.-y)*(.31+.96*n2(vec2(id,y*19.)));
    return min(1.-y,(b-d)*3.);
}
vec3 ridge(vec2 s,int k,float d,vec3 sun,float glow){
    float y=s.y-crest(s.x,k);
    float trees=-1.;
    if(k<5){
        float scale=.049/d*(.53+.65*n2(vec2(s.x*65.,float(k))));
        trees=scale*max(fir(s.x*2.9*d/.049,y/scale,float(k)),fir(s.x*3.6*d/.049+.7,y/scale,11.+float(k)));
    }
    if(max(-y,trees)<0.)return vec3(-1);
    float seed=float(k)*19.;
    float fall=plume(s*11.+seed);
    float fluting=plume(vec2(s.x*28.+s.y*(k%2==0?14.:-13.)+4.*fall,s.y*6.+seed));
    float timber=plume(s*vec2(390.,126.)+seed);
    float face=smoothstep(.4,.83,fluting+.23*(timber-.5));
    vec3 rock=vec3(.005,.012,.018)*(.49+timber)+face*vec3(.041,.031,.018)*smoothstep(0.,4.,d);
    float canopy=0.;
    for(int j=0;j<9;j++){
        float layer=float(j);
        float h=(.026+.014*lattice(vec3(layer,seed,5)))/d;
        float row=floor(s.y/h+layer*.709);
        float x=s.x*2.86/h+19.*lattice(vec3(layer,row,seed));
        float y=fract(s.y/h+layer*.709);
        float a=fir(x,y,row+layer*7.9);
        canopy=max(canopy,smoothstep(.0,.42,a)*smoothstep(0.,.36,y)*lattice(vec3(floor(x),row,layer)));
    }
    canopy=mix(canopy,.22,smoothstep(3.,7.,d));
    rock*=.74+.86*canopy;
    rock+=vec3(.052,.028,.012)*face*canopy*canopy;
    vec3 air=mix(vec3(.115,.181,.298),vec3(1.14,.442,.151),glow);
    return mix(rock,air,1.-exp(-.086*(d-1.12)));
}
void main(){
    vec2 s=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    s=uCamMode==1?s*.307+vec2(-.147,-.166):s*.76-vec2(0,.148);
    vec3 eye=vec3(0,.22,0),rd=normalize(vec3(s,1));
    Lamp sun=lighting(eye);
    float dist=length(rd-sun.dir);
    float glow=exp(-4.9*dist);
    vec3 sky=mix(vec3(.93,.504,.237),vec3(.103,.242,.47),smoothstep(.046,.252,s.y));
    sky+=vec3(.87,.41,.11)*glow+vec3(1.3,.7,.24)*exp(-dist*32.);
    sky+=vec3(2.,2.4,3.)*(1.-smoothstep(.014,.016,dist));
    sky+=vec3(.56,.33,.24)*smoothstep(.42,.72,plume(s*vec2(6.,50.)+17.));
    const float depths[7]=float[7](1.29,1.95,3.15,4.55,6.3,8.1,10.8);
    float stop=11.;
    for(int k=0;k<7;k++){
        vec3 land=ridge(s,k,depths[k],sun.dir,glow);
        if(land.r>=0.){sky=land;stop=depths[k];break;}
    }
    float T=1.;
    vec3 sum=vec3(0);
    if(rd.y<-.001){
        float lo=.41/-rd.y,hi=min(stop/rd.z,.958/-rd.y);
        // Project ridge shadows onto the inversion interface.
        vec3 pool=eye+rd*min(.65/-rd.y,stop/rd.z-.15);
        float shadow=1.;
        for(int j=1;j<6;j++){
            float dz=depths[j]-pool.z;
            if(dz<=0.)continue;
            vec3 q=pool+sun.dir*(dz/sun.dir.z);
            float clearance=q.y-eye.y-depths[j]*crest(q.x/depths[j],j);
            shadow*=mix(1.,smoothstep(-.22,.22,clearance),smoothstep(0.,.7,dz));
        }
        int count=uReference!=0?220:112;
        float ds=(hi-lo)/float(count);
        float offset=.94*(lattice(vec3(gl_FragCoord.xy,11))-.5);
        if(ds>0.)for(int i=0;i<count;i++){
            vec3 p=eye+rd*(lo+(float(i)+.5+offset)*ds);
            float sig=extinction(p);
            if(sig<.0001)continue;
            float tr=segmentTransmission(sig,ds);
            float beam=lightTransmission(p,sun)*(.19+.81*shadow);
            float fill=marchLight(p,distant(vec3(-.23,.94,.27),vec3(1)),uReference!=0?16:6);
            vec3 source=ambient*vec3(.56,.73,.97)*(.16+.79*fill)+sun.irradiance*(.083*fill+phaseHG(dot(rd,sun.dir),anisotropy)*beam*2.75*exp(-.104*p.z));
            sum+=T*(1.-tr)*albedo*source;
            T*=tr;
            if(T<.02)break;
        }
    }
    vec3 c=sum+T*sky;
    // Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):c,1);
}
