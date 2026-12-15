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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-06-slatted-window
// Slatted Window
const float anisotropy = 0.21;
const vec3 albedo = vec3(0.91, 0.87, 0.79), ambient = vec3(0.026, 0.03, 0.044);
const vec3 skyLow = vec3(0.01248, 0.0144, 0.02112), skyHigh = vec3(0.0208, 0.024, 0.0352);
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
const vec2 center=vec2(-.88,-.47);
const vec2 opening=vec2(.95,.55);
float phase(){return 6.28318530718*fract(uTime/3.);}
float tilt(){return .085-.54*cos(phase());}
vec3 sun(){return uLightMode==2?vec3(-.82,1.,-.11):uLightMode==3?vec3(-.56,1.,-.38):vec3(-.72,1.,-.20);}
vec3 domainExtent(){return vec3(3.8,1.85,2.6);}
float density(vec3 p){
    vec3 flow=vec3(.10*sin(phase()),.04*cos(phase()),.05*sin(phase()));
    float n=billow((p-flow)*vec3(2.5,4.,2.));
    return .083+.32*n*n+.14*gaussianProfile((p.y+.54+.23*sin(3.*p.z+4.*n))/.135);
}
// Orthographic silhouettes of pivoted rectangular blades on their axle plane.
float aperture(vec3 p,vec3 l,float blur){
    vec2 q=p.xz-center+l.xz*(1.4-p.y);
    vec2 edge=opening-max(abs(q-.105*l.xz),abs(q+.105*l.xz));
    float a=tilt(),c=cos(a),s=sin(a);
    float width=.126*abs(c-l.x*s)+.014*abs(s+l.x*c);
    float axis=clamp(floor(q.x/.4)+.5,-1.5,1.5)*.4;
    return smoothstep(-blur,blur,min(min(edge.x,edge.y),abs(q.x-axis)-width));
}
Lamp lighting(vec3 p){
    vec3 l=sun();
    return distant(l,vec3(29.,18.4,9.4)*aperture(p,l,.009+.011*abs(1.4-p.y)));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-render
float extinction(vec3 p) {
    return max(0., density(p)) * envelope(p);
}
float marchLight(vec3 p, Lamp lamp, int count) {
    float end = min(lamp.reach, volumeSpan(p, lamp.dir).y);
    if (end <= 0.)
        return 1.;
    float ds = end / float(count), tau = 0.;
    for (int j = 0; j < count; j++)
        tau += extinction(p + lamp.dir * ((float(j) + .5) * ds)) * ds;
    return exp(-tau);
}
float lightTransmission(vec3 p, Lamp lamp) {
    return marchLight(p, lamp, uReference != 0 ? 32 : 12);
}
float wood(vec2 q){
    q.y+=.024*grain(vec3(q*vec2(1.3,7.),0.))+.005*grain(vec3(q*vec2(6,25),0.));
    return .34+.57*grain(vec3(q*vec2(2,33),1.))+.40*grain(vec3(q*vec2(8,164),0.))
          +.23*grain(vec3(q*vec2(38,379),6.));
}
vec3 oak(vec3 p,vec3 rd){
    float row=floor(p.x/.224),seed=lattice(vec3(row,3,1));
    vec2 q=vec2(p.z+seed*3.,p.x+row*2.);
    vec2 seams=abs(fract(vec2(q.x/1.94,p.x/.224)+.5)-.5)*vec2(1.94,.224);
    float gap=min(seams.x,seams.y);
    float g=wood(q);
    float joint=.21+.79*smoothstep(.001,.007,gap);
    vec3 base=vec3(.36,.234,.137)*g*(.63+.67*seed)*joint;
    Lamp lamp=lighting(p);
    vec3 r=p+reflect(rd,vec3(0,1,0))*(2.4/max(.01,-rd.y));
    float sky=exp(-.8*length((r.xz-center)*vec2(1.,.5)));
    return base*(vec3(.054,.086,.122)+vec3(.19,.123,.061)*exp(-1.6*length(p.xz-vec2(.85,.01)))+.31*lamp.irradiance*lightTransmission(p,lamp))
         +vec3(.18,.21,.25)*sky*g*g*joint;
}
vec3 wall(vec3 p){
    float h=p.y+1.;
    float rough=grain(p*210.);
    float stain=.53*billow(p*3.)+.26*billow(p*28.)+.21*rough;
    vec3 paint=vec3(.037,.069,.084)*(.43+stain*stain*1.9);
    float sky=exp(-.58*length((p.xy-vec2(-.88,1.3))*vec2(1.,1.4)));
    float bounce=exp(-1.2*length(p.xy-vec2(.88,-.9)));
    vec3 illumination=vec3(.21,.26,.31)+vec3(1.3,1.1,.91)*sky+vec3(1.9,.87,.31)*bounce;
    if(h<.63){
        float x=.385-abs(mod(p.x+.385,.77)-.385);
        float edge=min(x-.048,min(h-.104,.54-h));
        float panel=smoothstep(-.003,.005,edge);
        float bead=gaussianProfile((edge-.012)/.006)+.54*gaussianProfile((edge-.029)/.004);
        float profile=1.-.66*panel+.43*smoothstep(.02,.052,edge)+bead;
        float rail=gaussianProfile((h-.616)/.006)+.58*gaussianProfile((h-.574)/.004)+.6*gaussianProfile((h-.087)/.004);
        paint=vec3(.046,.038,.033)*wood((h>.54||h<.104)?p.xy:p.yx)*(profile+2.8*rail);
        paint*=.34+.66*smoothstep(.0,.043,abs(h-.596));
    }
    return paint*illumination*smoothstep(-.03,.17,h)*(.24+.76*smoothstep(0.,.33,1.295-p.y));
}
// Exact view-ray interval through each extruded louver in its local frame.
vec3 roof(vec3 eye,vec3 d,inout float t){
    vec3 p=eye+d*t;
    vec2 q=p.xz-center;
    vec2 b=abs(q)-opening;
    float edge=max(b.x,b.y);
    if(edge>0.)return vec3(.037,.029,.024)*wood(p.zx)*(.47+2.6*exp(-edge*7.)+3.*gaussianProfile((edge-.057)/.006)+1.3*gaussianProfile((edge-.081)/.005))*(.32+.68*smoothstep(.001,.012,abs(edge-.07)));
    float a=tilt(),c=cos(a),s=sin(a);
    mat2 R=mat2(c,-s,s,c);
    vec3 v=vec3(R*d.xy,d.z);
    vec3 inv=1./(v+mix(vec3(-1e-7),vec3(1e-7),greaterThanEqual(v,vec3(0))));
    vec2 farEdge=(mix(-opening,opening,greaterThan(d.xz,vec2(0)))-q)/(d.xz+1.e-8);
    float end=min(farEdge.x,farEdge.y);
    vec3 col=end*d.y<.21?vec3(.34,.20,.088)*wood(vec2(q.x+end*d.x,end*d.y))*(.5+end):vec3(3.,2.42,1.6);
    end=min(end,.21/d.y);
    for(int i=0;i<4;i++){
        vec3 o=vec3(R*vec2(q.x-(float(i)-1.5)*.4,-.105),q.y);
        vec3 m=-o*inv,w=abs(inv)*vec3(.126,.014,.55);
        vec3 lo=m-w,hi=m+w;
        float hit=max(lo.x,max(lo.y,lo.z));
        if(hit<end && hit<min(hi.x,min(hi.y,hi.z))){
            end=hit;
            vec3 local=o+hit*v;
            col=vec3(.205,.105,.044)*wood(local.zx)*(lo.x>lo.y?2.3:.51+1.1*smoothstep(.115,.126,abs(local.x)));
        }
    }
    t+=end;
    return col;
}
// Suspended dust on stratified depth planes. Centers stay inside their cells.
float dust(vec3 eye,vec3 rd,float t){
    float sum=0.;
    for(int i=0;i<12;i++){
        float z=-1.16+.175*float(i);
        float hit=(z-eye.z)/rd.z;
        if(hit>t || eye.y+rd.y*hit>1.295)continue;
        vec3 p=eye+rd*hit;
        float a=phase()+float(i)*1.71;
        vec2 q=(p.xy-vec2(.052*sin(a),.032*cos(a)))*8.;
        vec3 id=vec3(floor(q),i);
        vec2 offset=fract(q)-.12-.76*vec2(lattice(id),lattice(id+51.));
        float size=lattice(id+72.);
        float radius=.009+.018*size;
        sum+=exp(-dot(offset,offset)/(radius*radius))*size*size*aperture(p,sun(),.04);
    }
    return sum;
}
// Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
vec3 film(vec3 x){return (x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(-.28,.18,4.7);
    vec3 f=normalize((uCamMode==1?vec3(.65,-.77,.04):vec3(.045,.16,0.))-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?6.7:2.72)*f+right*uv.x+cross(right,f)*uv.y);
    float t=(-1.95-eye.z)/rd.z;
    vec3 bg=wall(eye+rd*t);
    if(eye.y+rd.y*t< -1.){
        t=(-1.-eye.y)/rd.y;
        bg=oak(eye+rd*t,rd);
    }else if(eye.y+rd.y*t>1.295){
        t=(1.295-eye.y)/rd.y;
        bg=roof(eye,rd,t);
    }
    vec2 span=volumeSpan(eye,rd);
    float lo=max(span.x,0.),hi=min(t,span.y),T=1.;
    int count=uReference!=0?144:80;
    float ds=max(hi-lo,0.)/float(count);
    vec3 scatter=vec3(0.);
    for(int i=0;i<count;i++){
        vec3 p=eye+rd*(lo+(float(i)+.5)*ds);
        float sigma=extinction(p);
        float stepT=segmentTransmission(sigma,ds);
        Lamp lamp=lighting(p);
        vec3 source=ambient*.44;
        if(lamp.irradiance.x>0. && p.y<1.4)
            source+=lamp.irradiance*phaseHG(dot(rd,lamp.dir),anisotropy)*lightTransmission(p,lamp);
        scatter+=T*(1.-stepT)*albedo*source;
        T*=stepT;
        if(T<.02)break;
    }
    vec3 linear=scatter+T*bg+vec3(.68,.48,.26)*dust(eye,rd,t);
    vec3 col=pow(film(max(linear,vec3(.003))),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):col,1.);
}
