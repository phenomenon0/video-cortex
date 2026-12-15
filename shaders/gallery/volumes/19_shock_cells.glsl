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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-19-shock-cells
// A damped train of alternating compression cells modulates the emission in a model jet.
const int sourceCount = 0;
const vec3 skyLow = vec3(.018, .022, .034), skyHigh = vec3(.035, .049, .072),
           floorTint = vec3(.14, .13, .12);
vec3 domainExtent() {
    return vec3(1.93, 1.37, 1.42);
}
uniform int uCamMode, uLightMode;
uniform float uLoop;
const float TAU=6.283185307;
float clockAngle(){return TAU*fract(uTime/3.);}
float pressure(){return cos(clockAngle()-2.1);}
float G(float x){return exp(-x*x);}
// Advect an unbroken strip of turbulence. Crossfade two translated copies
// where their displacements differ by one cycle of travel.
float flow(vec3 p,float t){
    float f=fract(t);
    return mix(billow(p-vec3(14.*f,0,0)),billow(p+vec3(14.*(1.-f),0,0)),smoothstep(.0,1.,f));
}
Medium optics(vec3 p){
    float x=p.x+1.24;
    if(x<0. || x>2.97)return Medium(vec3(0),vec3(0),vec3(0),0.);
    float a=clockAngle(), drive=pressure();
    float mixAge=smoothstep(.05,2.65,x);
    vec2 axis=vec2(.05,0)+mixAge*vec2(.042*sin(5.*x-3.*a)+.024*sin(10.*x-5.*a),.04*cos(6.*x-4.*a));
    vec2 v=p.yz-axis;
    float r=length(v);
    if(r>.23+.135*x)return Medium(vec3(0),vec3(0),vec3(0),0.);
    vec3 q=vec3(x*4.6,v*12.);
    float w=flow(q,uTime/3.)-.5;
    float eddy=flow(q*vec3(1.9,2.65,2.65)+w*2.4+6.2,2.*uTime/3.)-.5;
    float rough=w+.45*eddy;
    // Small, stretched vortices along the contact layer.
    float thread=flow(vec3(x*6.9,v*68.)+vec3(1.4*w,1.9*rough,eddy),uTime/3.)-.5;
    float onset=smoothstep(0.,.32,x);
    float R=r-(rough*(.032+.16*mixAge)+thread*.018)*onset;
    float cell=x*(1.+.112*x)/(.565+.073*drive)+rough*(.032+.16*mixAge)*x;
    float f=fract(cell), focus=abs(f-.55);
    float decay=exp(-.53*x-.60*x*x/(1.5+.4*drive));
    float jet=.142+.026*x+.024*sin(TAU*f)*decay;
    float edge=.004+.015*x+.053*mixAge;
    float gas=(1.-smoothstep(jet-edge,jet+edge,R))*(1.-smoothstep(1.75+.22*drive,2.94,x));
    float b=clamp(focus/(f<.55?.55:.45),0.,1.);
    float ridge=mix(.016,.142,b*(1.21-.21*b));
    float split=G((R-ridge+.029*sin(3.141593*b))/(.0043+.005*x));
    float shock=(G((R-ridge)/(.0051+.009*x))+.42*split)*(.5+smoothstep(.1,.49,f))*(1.-smoothstep(.6,1.,f)*(2./3.));
    float disk=G((f-.55)/(.014+.021*x))*G(R/.051);
    float mantle=G((R-jet+.012)/(.007+.015*x));
    gas*=1.-smoothstep(.208+.135*x,.23+.135*x,r);
    float heat=(1.+.26*drive)*exp(-.64*x)*max(.04,1.+rough*(.48+2.55*mixAge)+eddy*.68+thread*.78);
    vec3 light=heat*(vec3(.019,.092,.69)+mantle*vec3(.055,1.55,4.7)*max(.08,1.+thread*3.7+eddy*1.1)+vec3(.17,.04,.39)*mixAge);
    light+=decay*(1.+.33*drive)*(shock*vec3(8.,3.05,.88)+disk*vec3(58.,22.,3.2)+
             G(focus/.107)*G(R/.074)*vec3(4.,.72,.22));
    return Medium(vec3(gas*(.65+.3*shock)),vec3(0),gas*light,0.);
}
Lamp sourceAt(vec3 p, int j) {
    return distant(vec3(0, 1, 0), vec3(0));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-components
// Series II. Each scene supplies coefficients per scene unit. Emission is
// radiance per unit length; it can remain nonzero in a transparent medium.
out vec4 fragColor;
// Axial profile of the burner sleeve, with two recessed joints.
float sleeve(vec3 p){
    float x=p.x+1.24,r=length(p.yz-vec2(.05,0));
    float outer=.191-.026*smoothstep(-.13,-.015,x)+.012*smoothstep(.18,.19,-x);
    outer-=.004*G((x+.15)/.006)+.003*G((x+.17)/.005);
    float wall=max(r-outer,.142-r);
    vec2 d=vec2(x,wall)+.003;
    return length(max(d,0.))+min(max(d.x,d.y),0.)-.003;
}
vec3 metal(vec3 p,vec3 rd){
    vec2 k=vec2(.00025,-.00025);
    vec3 n=normalize(k.xyy*sleeve(p+k.xyy)+k.yyx*sleeve(p+k.yyx)+k.yxy*sleeve(p+k.yxy)+k.xxx*sleeve(p+k.xxx));
    float x=p.x+1.24;
    float scratch=grain(vec3(420.*x,p.yz*9.))-.5;
    vec3 h=reflect(rd,normalize(n+vec3(.12*scratch,0,0)));
    float y=h.y+(uLightMode==2?.45:0.);
    float refl=.024+.37*G((y-.65)/.18)+.74*G((y-.43)/.054)+.16*G((y+.64)/.23);
    vec3 c=mix(vec3(.43,.58,.76),vec3(.58,.32,.16),smoothstep(-.18,-.04,x))*refl*(1.+.52*scratch);
    c+=vec3(.056,.18,.49)*(.12+max(0.,n.x))*exp(x*27.)*(1.+.3*pressure());
    float inside=1.-smoothstep(.143,.151,length(p.yz-vec2(.05,0)));
    return mix(c,vec3(.02,.047,.17)*exp(3.*x),inside);
}
// Krzysztof Narkowicz ACES approximation
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
vec4 sampleJet(vec2 coord){
    vec2 uv=(coord-.5*uResolution)/uResolution.y;
    vec2 st=mat2(.963,-.269,.269,.963)*uv*(uCamMode==1?.95:2.44);
    vec3 rd=normalize(vec3(-.19,-.055,-1.));
    if(uLightMode==2)rd=normalize(vec3(-.43,.08,-1.));
    vec3 side=normalize(cross(rd,vec3(0,1,0)));
    vec3 mid=vec3(uCamMode==1?-.72:.015,.05,0)+st.x*side+st.y*cross(side,rd);
    mid-=rd*(mid.z/rd.z);
    vec3 eye=mid-4.*rd;
    float x=mid.x+1.24, y=mid.y-.05;
    float halo=G(y/(.26+.083*max(x,0.)))*smoothstep(-.27,.28,x)*(1.-smoothstep(1.,3.,x));
    vec3 bg=vec3(.004,.006,.012)*(1.33-dot(uv,uv))+
          vec3(.004,.013,.061)*halo*(1.+.27*pressure());
    if(uLightMode==3)bg+=vec3(.24,.16,.14)*G(length(st)/1.2);
    if(uLightMode==2)bg+=vec3(.012,.023,.04);
    float stop=10.;
    if(x<.12 && abs(y)<.25){
        float t=3.55;
        for(int i=0;i<150;i++){
            vec3 p=eye+t*rd;
            float d=sleeve(p);
            if(d<.00012){stop=t;bg=metal(p,rd);break;}
            t+=.54*d;
            if(t>4.55)break;
        }
    }
    vec2 span=volumeSpan(eye,rd);
    float bound=.235+.18*max(x,0.);
    float lo=max(span.x,4.-bound),hi=min(stop,min(span.y,4.+bound));
    hi=min(hi,4.+x/(-rd.x));
    float T=1.;
    vec3 glow=vec3(0);
    if(hi>lo && abs(y)<bound){
        int count=uReference!=0?192:96;
        float ds=(hi-lo)/float(count);
        for(int i=0;i<count;i++){
            vec3 p=eye+rd*(lo+(float(i)+.5)*ds);
            Medium m=optics(p);
            float e=envelope(p);
            glow+=T*segmentWeight(m.extinction*e,ds)*m.emission*e;
            T*=segmentTransmission(m.extinction.x*e,ds);
            if(T<.02)break;
        }
    }
    vec3 c=glow+T*bg;
    if(uLightMode==1)c=vec3(dot(.27*glow+T*bg,vec3(.25,.58,.17))+.36*(1.-T));
    if(uDebug==1){return vec4(vec3(T),1);}
    if(uDebug==3)c=glow;
    if(uDebug==2||uDebug==4)c=vec3(0);
    return vec4(film(c),1);
}

void main(){
    vec2 coord=gl_FragCoord.xy;
    // Resolve the thin metal lip and specular highlights.
    float axial=dot(coord-.5*uResolution,vec2(.963,.269))/uResolution.y;
    if(axial<(uCamMode==1?-.38:-.40)){
        vec2 a=vec2(.375,.125),b=vec2(-.125,.375);
        fragColor=.25*(sampleJet(coord+a)+sampleJet(coord-a)+sampleJet(coord+b)+sampleJet(coord-b));
    }else fragColor=sampleJet(coord);
}
