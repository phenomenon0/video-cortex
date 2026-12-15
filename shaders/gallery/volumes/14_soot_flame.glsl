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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-14-soot-flame
// Hot emitting filaments and a cooler, absorbing soot cap share the same ray.
const int sourceCount = 1;
const vec3 skyLow = vec3(.018, .022, .034), skyHigh = vec3(.035, .049, .072),
           floorTint = vec3(.14, .13, .12);
vec3 domainExtent() {
    return vec3(1.93, 1.37, 1.42);
}
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
float angle(){return 6.2831853*fract(uTime/3.);}
// Wrap only the vertical lattice, so the convecting field joins in value and slope.
float rise(vec3 p,float n){
    p.y=mod(p.y-n*fract(uTime/3.),n);
    vec3 a=floor(p), b=a+vec3(0,1,0);
    b.y=mod(b.y,n);
    vec3 f=fract(p); f=f*f*(3.-2.*f);
    vec3 x=vec3(1,0,0),z=x.yyx;
    return mix(mix(mix(lattice(a),lattice(a+x),f.x),mix(lattice(b),lattice(b+x),f.x),f.y),
               mix(mix(lattice(a+z),lattice(a+x+z),f.x),mix(lattice(b+z),lattice(b+x+z),f.x),f.y),f.z)-.5;
}
vec2 axis(float h){
    float t=angle();
    return smoothstep(0.,1.4,h)*vec2(.14*h+.07*sin(5.*h-3.*t)+.034*cos(8.*h-5.*t),
                                     .09*cos(6.*h-4.*t));
}
Medium optics(vec3 p){
    float h=max(0.,p.y+1.);
    vec2 q=p.xz-axis(h);
    float k=smoothstep(.01,.65,h);
    float s=smoothstep(.68,1.55,h);
    float grow=smoothstep(.0,.42,h);
    vec3 v=vec3(q.x,h,q.y)*vec3(4.8,3.6,4.8);
    vec2 wind=vec2(rise(v,14.),rise(v+6.4,14.));
    vec2 w=q+(.014+.35*smoothstep(.045,.61,h)+.1*s)*wind;
    vec3 d=vec3(w.x,h,w.y)*vec3(8.,5.4,8.);
    float roll=rise(d+3.,21.);
    d.xz+=vec2(roll,-roll)*.54;
    float fine=rise(d*2.,42.)+.42*rise(d*4.,84.);
    // Diverging fuel streams with unequal entrainment on the two sides.
    float split=grow*(.114+.046*sin(h*6.-4.*angle()));
    float radius=.267-.129*grow-.078*h;
    vec2 l=w+vec2(split,.043*grow),r=w-vec2(split,.043*grow);
    float fuel=radius-min(length(l)+.031*h,length(r))+
               (.009+.128*grow)*(roll+.53*fine);
    float heat=1.-smoothstep(.61,1.55,h-.52*roll-.48*wind.y-.1*fine);
    // Wrinkling from smaller structures feeding into the rising sheet.
    fuel+=.044*grow*rise(d*3.+vec3(fine,roll,0.),63.);
    float sheet=(1.-smoothstep(.32,.45,length(q))*(1.-smoothstep(.26,.65,h)))*gaussianProfile(fuel/(.012+.008*k));
    float core=smoothstep(-.015,.08,fuel);
    float blue=exp(-11.*h);
    float fire=(1.-smoothstep(.57,.67,length(q)))*heat*(sheet+.022*core)*(1.-blue*.99);
    vec3 m=vec3(q.x,h,q.y)*vec3(6.,5.9,6.)+vec3(wind.x,roll,wind.y)*1.7;
    float curl=rise(m,23.)+.5*rise(m*2.,46.)+.21*rise(m*4.,92.);
    float smoke=(1.-smoothstep(.54,.67,length(q)))*smoothstep(.57,1.31,h)*(1.-smoothstep(1.66,2.26,h))*
        smoothstep(-.11,.17,.253+.086*s-length(w)+.39*curl)*max(.0,.84+curl);
    float hot=clamp(heat*.91+.43*roll+.2*fine-.34*h,0.,1.);
    vec3 light=mix(vec3(7.,.58,.024),vec3(29.,10.,1.45),hot*hot);
    return Medium(vec3(7.8*smoke+.8*fire),vec3(1.13*smoke),
        fire*light+blue*sheet*vec3(.42,1.2,5.),.34);
}
Lamp sourceAt(vec3 p,int j){
    if(uLightMode==2)return distant(vec3(1,.14,0),vec3(10,12,16));
    if(uLightMode==3)return distant(vec3(.3,.5,-1),vec3(6,8,11));
    return distant(vec3(-.65,.55,-.48),vec3(6,7,9));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-components
#define mediumSpan volumeSpan
#define mediumEnvelope envelope
vec3 shadowTo(vec3 p, Lamp lamp, int samples) {
    float end = min(lamp.reach, mediumSpan(p, lamp.dir).y);
    if (end <= 0.)
        return vec3(1.);
    float ds = end / float(samples);
    vec3 tau = vec3(0.);
    for (int j = 0; j < samples; j++) {
        vec3 q = p + lamp.dir * ((float(j) + .5) * ds);
        tau += optics(q).extinction * mediumEnvelope(q) * ds;
    }
    return exp(-tau);
}
vec3 incident(vec3 p, vec3 viewRay, Medium m, int samples) {
    vec3 L = vec3(0.);
    for (int j = 0; j < sourceCount; j++) {
        Lamp lamp = sourceAt(p, j);
        float mu = dot(viewRay, lamp.dir);
#ifdef RAYLEIGH_PHASE
        float phase = 3. * (1. + mu * mu) / (16. * 3.14159265);
#else
        float phase = phaseHG(mu, m.g);
#endif
        L += lamp.irradiance * shadowTo(p, lamp, samples) * phase;
    }
    return L;
}
// Narkowicz filmic fit
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
float pool(vec2 p){return length(p)-.314+.056*(billow(vec3(p*11.,0.))-.5);}
vec3 ground(vec2 p,vec3 ray){
    float r=length(p), t=angle();
    vec3 v=vec3(p,1.);
    float a=billow(v*21.),b=grain(v*117.),c=grain(v*310.);
    float wet=1.-smoothstep(-.005,.006,pool(p));
    float dust=(.29+a)*(.6+.7*b)*(.74+.46*c);
    float flicker=1.+.12*sin(5.*t)+.09*sin(7.*t);
    vec3 color=vec3(.013,.017,.024)*dust;
    if(uLightMode!=1){
        color+=vec3(.06,.017,.003)*dust*flicker/(.14+dot(p,p)*2.);
        color*=1.-.88*wet;
        color+=vec3(1.,.35,.052)*flicker*exp(-16.*abs(p.x-.046*p.y))*
          smoothstep(0.,.35,p.y)*.27*dust*(1.-wet)*exp(-1.6*r);
        if(wet>0.){
            vec3 R=reflect(ray,vec3(0,1,0));
            vec3 mirror=vec3(0.);
            for(int j=0;j<64;j++){
                vec3 x=vec3(p.x,-1.,p.y)+R*((float(j)+.5)*.012);
                mirror+=optics(x).emission*.012;
            }
            color+=wet*.16*mirror;
        }
    }
    return color;
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(.18,.34,3.95), f=normalize(vec3(0.,uCamMode==1?-.21:.045,0.)-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?6.2:2.85)*f+uv.x*right+uv.y*cross(right,f));
    float floorT=rd.y<-.0001?-1.34/rd.y:1.e4;
    vec3 bg=mix(vec3(.006,.009,.015),skyHigh,exp(-dot(uv-vec2(-.32,.46),uv-vec2(-.32,.46))));
    if(floorT<10.)bg=mix(ground((eye+rd*floorT).xz,rd),bg,smoothstep(4.8,10.,floorT));
    vec2 bounds=volumeSpan(eye,rd);
    float lo=max(bounds.x,(.79-eye.z)/rd.z),hi=min(bounds.y,min(floorT,(-.79-eye.z)/rd.z));
    vec3 T=vec3(1.),glow=vec3(0),direct=vec3(0);
    if(hi>lo){
        int count=uReference!=0?480:320;
        float ds=(hi-lo)/float(count);
        for(int i=0;i<count;i++){
            vec3 p=eye+rd*(lo+(float(i)+.5)*ds);
            if(abs(p.x)>1.18 || length(p.xz-axis(p.y+1.))>.69)continue;
            Medium m=optics(p);
            float e=envelope(p);
            vec3 sigma=m.extinction*e;
            vec3 weight=T*segmentWeight(sigma,ds)*e;
            glow+=weight*m.emission;
            if(m.scattering.x>.001){
                direct+=weight*m.scattering*(incident(p,rd,m,uReference!=0?24:6)
                     +vec3(.44,.087,.012)*exp(-4.*max(0.,p.y)));
            }
            T*=exp(-sigma*ds);
            if(T.x<.015)break;
        }
    }
    vec3 L=T*bg+direct+glow;
    if(uDebug==1){fragColor=vec4(T,1.);return;}
    if(uDebug==2)L=direct;
    if(uDebug==3)L=glow;
    if(uDebug==4)L=vec3(0);
    if(uLightMode==1)L=vec3(dot(max(L-.87*glow,vec3(0.)),vec3(.3,.6,.1)));
    fragColor=vec4(film(L),1.);
}
