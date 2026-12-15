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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-02-self-shadowed-plume
// Self Shadowed Plume
const float anisotropy = 0.32;
const vec3 albedo = vec3(0.75, 0.7, 0.66), ambient = vec3(0.09, 0.1, 0.13);
const vec3 skyLow = vec3(0.0432, 0.048, 0.0624), skyHigh = vec3(0.072, 0.08, 0.104);
uniform int uCamMode, uLightMode;
float flowNoise(vec3 p,float period) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3. - 2. * f);
    i.y=mod(i.y,period);
    float k=i.y==period-1.?1.-period:1.;
    vec4 a = vec4(lattice(i), lattice(i + vec3(0, k, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, k, 1)));
    i.x += 1.;
    vec4 b = vec4(lattice(i), lattice(i + vec3(0, k, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, k, 1)));
    vec4 v = mix(a, b, f.x);
    return mix(mix(v.x, v.y, f.y), mix(v.z, v.w, f.y), f.z);
}

// Transport along a wind-bent column. Each octave crosses a whole
// lattice period during the shot, including its interpolation cell.
float density(vec3 p) {
    float h=max(p.y+1.,0.);
    float r=.064+.105*h+.2*smoothstep(.35,1.65,h);
    vec2 d=p.xz-vec2(.32+.32*h-.32*h*h,.045*sin(4.*h));
    if(dot(d,d)>7.*r*r || h>2.28) return 0.;
    float t=fract(uTime/3.);
    float travel=h/1.34-t;
    vec3 q=vec3((p.x+.21*h)*3.7,5.*travel,p.z*3.7);
    vec3 streamline=q;
    // Two staggered shear rolls in material coordinates. The return flow
    // is strongest on the edges and tapers out before the wrap plane.
    float lift=smoothstep(.22,1.15,h);
    for(int i=0;i<2;i++){
        float side=i==0?-1.:1.;
        vec2 v=vec2((d.x-side*.78*r)*3.7,mod(q.y+float(i)*2.25+2.5,5.)-2.5);
        float angle=side*lift*1.48*exp(-1.47*dot(v,v)-3.*d.y*d.y);
        angle*=1.-smoothstep(1.9,2.5,abs(v.y));
        q.xy+=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*v-v;
    }
    vec3 w=vec3(flowNoise(q,5.),flowNoise(q.zyx+13.4,5.),flowNoise(q+32.7,5.))-.5;
    vec3 f=q*2.+w*1.28;
    vec3 b=vec3(flowNoise(f,10.),flowNoise(f+4.6,10.),flowNoise(f+12.,10.))-.5;
    vec2 section=d/r+(w.xz*1.45+b.xz*.54)*smoothstep(.0,.44,h);
    // Fine entrained filaments stretch less than the large roll.
    f=mix(f*2.,streamline*4.,.46)+.92*b;
    f.xz=mat2(.8,.6,-.6,.8)*f.xz;
    float eddy=.53*flowNoise(f,20.)+.27*flowNoise(f*2.+9.3,40.)
               +.14*flowNoise(f*4.+23.,80.)+.06*flowNoise(f*8.,160.);
    float edge=1.-length(section)+(.18+w.y*1.68+b.y*.95+1.85*(eddy-.5))*smoothstep(.0,.5,h)-.22;
    return (13.-7.3*smoothstep(.1,1.9,h))*smoothstep(-.19,.47,edge)*(1.-smoothstep(1.86,2.63,length(d)/r))
        *(.14+1.62*eddy)*(1.-smoothstep(1.47,2.13,h));
}
Lamp lighting(vec3 p) {
    if(uLightMode==2)return distant(vec3(-1.,.19,.15),vec3(13.,10.,8.));
    if(uLightMode==3)return distant(vec3(.2,.6,-1.),vec3(8.,6.,5.));
    return distant(vec3(-1.,.83,-.68),vec3(15.,11.3,8.7));
}
vec3 domainExtent(){return vec3(2.36,1.65,1.3);}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-render
out vec4 fragColor;
float extinction(vec3 p) {
    return max(0., density(p)) * envelope(p);
}
float marchLight(vec3 p, Lamp lamp, int count) {
    float end = min(lamp.reach, volumeSpan(p, lamp.dir).y);
    if (end <= 0.)
        return 1.;

    float tau=0., prev=0.;
    for(int j=0;j<count;j++){
        float u=float(j+1)/float(count);
        float next=end*u*(.23+.77*u);
        tau+=extinction(p+lamp.dir*(.5*(next+prev)))*(next-prev);
        prev=next;
        if(tau>5.) break;
    }
    return exp(-tau);
}
float lightTransmission(vec3 p,Lamp lamp){
    return marchLight(p,lamp,uReference!=0?38:17);
}
float basalt(vec2 p){
    vec3 x=vec3(p.x,5.,p.y);
    float v=length(p-vec2(.32,0));
    vec3 seam=x*vec3(4.,1.,7.);
    float crust=abs(billow(seam+billow(x*5.))-.5);
    return -.05+.042*sqrt(crust)+.135*billow(x*2.3)+.020*billow(x*15.)+.004*grain(x*112.)
        +.07*exp(-65.*v*v)-.1*exp(-250.*v*v);
}
vec3 valley(vec3 rd){
    float h=rd.y;
    vec3 sky=mix(vec3(.29,.20,.15),vec3(.016,.047,.1),smoothstep(-.18,.28,h));
    float west=1.-smoothstep(-.53,.4,rd.x);
    sky+=vec3(.085,.034,.009)*west*exp(-22.*h*h);
    for(int i=0;i<3;i++){
        vec3 q=vec3(rd.x*6.,float(i)*46.3,2.);
        float y=.28*billow(q)+.025*billow(q*9.)-.23-.055*float(i);
        float haze=exp(-.96*float(i)-3.*(y-h));
        vec3 slope=q*vec3(4.,1.,1.)+vec3(h*12.,0.,h*18.);
        float gullies=billow(slope+billow(slope*2.))+ .22*billow(slope*7.);
        vec3 ridge=vec3(.013,.024,.039)+vec3(.036,.025,.018)*smoothstep(.46,.84,gullies);
        ridge=mix(ridge,vec3(.13,.12,.13),clamp(haze,0.,1.));
        sky=mix(sky,ridge,1.-smoothstep(y-.002,y+.002,h));
    }
    // Airlight across the valley floor.
    return mix(sky,vec3(.13,.128,.155),.54*smoothstep(.135,.22,-h));
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(.18,.22,3.95),f=normalize(vec3(0.,.01,0.)-eye);
    if(uCamMode==1) f=normalize(vec3(.04,.24,0.)-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0))),
         rd=normalize((uCamMode==1?6.25:2.71)*f+uv.x*right+uv.y*cross(right,f));
    vec2 span=volumeSpan(eye,rd);
    float floorT=1.e4;
    vec3 background=valley(rd);
    if(rd.y<-.12){
        float start=-.96/rd.y;
        float stepSize=.009;
        for(int i=0;i<160;i++){
            vec3 pt=eye+rd*start;
            float delta=pt.y+1.-basalt(pt.xz);
            if(delta<0.){
                floorT=start;
                for(int k=0;k<6;k++){
                    stepSize*=.5;
                    vec3 mid=eye+rd*(floorT-stepSize);
                    if(mid.y+1.<basalt(mid.xz))floorT-=stepSize;
                }
                break;
            }
            stepSize=max(.004,delta*.72);
            start+=stepSize;
        }
    }
    if(floorT<9.){
        vec3 p=eye+floorT*rd;
        Lamp l=lighting(p);
        vec2 path=volumeSpan(p,l.dir);
        float enter=max(0.,path.x);
        float shadow=path.y>enter?marchLight(p+l.dir*(enter+.0001),l,64):1.;
        // Screen direct light against the actual near-field relief.
        for(int j=1;j<=14;j++){
            float distanceToTap=.005*float(j*j);
            vec3 tap=p+l.dir*distanceToTap;
            float gap=tap.y+1.-basalt(tap.xz);
            shadow*=smoothstep(-.045,.06,gap/distanceToTap);
        }
        vec2 e=vec2(.005,0.);
        vec3 n=normalize(vec3(basalt(p.xz-e)-basalt(p.xz+e),.01,basalt(p.xz-e.yx)-basalt(p.xz+e.yx)));
        float ao=smoothstep(-.015,.095,p.y+1.);
        vec3 rock=mix(vec3(.027,.029,.034),vec3(.094,.067,.052),smoothstep(.43,.75,billow(p*6.)));
        vec3 ground=rock*(vec3(.18,.28,.45)*(.22+ao)+.19*l.irradiance*max(0.,dot(n,l.dir))*shadow);
        background=mix(ground,background,smoothstep(4.05,6.7,floorT));
    }
#ifdef VOLUME_BLOCKER
    float blocker = blockerT(eye, rd);
    if (blocker < floorT) {
        floorT = blocker;
        vec3 point = eye + rd * blocker;
        vec3 n = normalize(point - vec3(-.46, .37, .06));
        background = vec3(.042, .055, .061) * (.3 + max(0., dot(n, lighting(point).dir)));
    }
#endif
    float lo = max(0., span.x), hi = min(floorT, span.y), T = 1.;
    vec3 scatter = vec3(0.);
    if (hi > lo) {
        int count = uReference != 0 ? 200 : 140;
        float ds = (hi - lo) / float(count);
        for (int i = 0; i < count; i++) {
            vec3 p = eye + rd * (lo + (float(i) + .5) * ds);
            float sigma = extinction(p);
            if (sigma <= .00001)
                continue;
            Lamp lamp = lighting(p);
            float stepT = segmentTransmission(sigma, ds);
            // A sky sample gives dense regions an optical-depth-dependent fill.
            float skyT =
                marchLight(p, distant(vec3(-.23, .94, .27), vec3(1.)), uReference != 0 ? 16 : 6);
            vec3 source = ambient * (.32 + 1.45 * skyT) +
                          lamp.irradiance *
                              (phaseHG(dot(rd, lamp.dir), anisotropy) * lightTransmission(p, lamp));
            scatter += T * (1. - stepT) * albedo * source;
            T *= stepT;
            if(T<.01)break;
        }
    }

    vec3 x=(scatter+T*background)*.77;
    // Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
    x=x*(2.51*x+.03)/(x*(2.43*x+.59)+.14);
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):pow(max(x,vec3(0.)),vec3(1./2.2)),1.);
}
