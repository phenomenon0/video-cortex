#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-13-lichen-growth
// Map lichen on fractured rock. Yellow-green areoles grow over a black prothallus.
// uResolution in framebuffer pixels. Optional uTime in seconds; zero shows an intermediate stage.
precision highp float;
precision highp int;
uniform int uCamMode, uLightMode;
uniform float uOpen, uLoop;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

vec2 hash2(vec2 p) {
    return vec2(hash(p),hash(p+vec2(52.4,17.8)));
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float gauss(float v) { return exp(-v*v); }

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

// Distance to the nearest two growth sites, and persistent site identity.
vec3 mosaic(vec2 p){
    vec2 base=floor(p);
    float a=9.,b=9.,seed=0.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 k=base+vec2(i,j), v=k+.1+.8*hash2(k)-p;
        float s=dot(v,v);
        if(s<a){b=a;a=s;seed=hash(k+6.7);}else b=min(b,s);
    }
    return vec3(sqrt(b)-sqrt(a),sqrt(a),seed);
}
float sat(float a){return clamp(a,0.,1.);}
float px,age;
float colony(vec2 p,vec2 center,float r){
    return r-.205*(1.-age)-length(p-center);
}
float relief(vec2 p,out vec3 pigment,out float ao,out float shine){
    vec2 t=rot(-.49)*p;
    float m=fbm(t*4.), weather=fbm(t*16.), dust=fbm(t*97.),grain=noise2(p*382.);
    vec2 q=t+.078*vec2(m,fbm(t*6.+9.))+.012*(weather-.5);
    float fault=abs(q.y+.35+.13*q.x+.08*(m-.5));
    fault=min(fault,abs(q.x-.75+.48*q.y+.13*weather)+max(.0,-q.y-.40)*.7);
    float slit=smoothstep(.002,.014,fault+.008*(dust-.5));
    // Discontinuous mineral lenses along foliation
    float bedding=.55*fbm(q*vec2(7.,22.))+.45*fbm(q*10.+weather*.36);
    vec3 crystal=mosaic(q*vec2(52.,83.)+dust*.44);
    float flake=smoothstep(.0,.18,crystal.x)*smoothstep(.78,.94,crystal.z+.36*(bedding-.5));
    float h=.055*m+.021*bedding+.011*weather+.006*dust+.0022*grain
        +.004*flake-.032*(1.-smoothstep(0.,.04,fault));
    vec3 stone=mix(vec3(.048,.056,.067),vec3(.154,.121,.093),smoothstep(.31,.64,bedding));
    stone*=.39+.84*dust+.58*grain;
    stone=mix(stone,vec3(.24,.23,.21),flake*.76);
    float d=colony(t,vec2(-.19,.105),.58);
    float e=colony(t,vec2(.395,-.105),.39);
    float f=colony(t,vec2(.76,.26),.234);
    float g=colony(t,vec2(-.84,-.14),.27);
    float rival=max(max(e,g),f);
    rival=max(rival,colony(t,vec2(-.68,.59),.22));
    rival=max(rival,colony(t,vec2(.13,-.62),.255));
    rival=max(rival,colony(t,vec2(.68,-.84),.142));
    float front=max(d,rival)+.57*(m-.5)+.295*(weather-.5)+.068*(dust-.5)
               -.080*(1.-smoothstep(.0,.072,fault));
    float base=smoothstep(-.009,.010,front+.009*(grain-.5))*slit;
    float maturity=min(front-.017,abs(rival-d)+.05*(weather-.5)-.012);
    float mature=smoothstep(.0,.105,maturity);
    vec2 coord=t*34.+4.2*vec2(m,fbm(t*3.2+19.))+.75*vec2(weather,fbm(t*21.+17.))+.24*(dust-.5);
    vec3 a=mosaic(coord);
    float width=.018+.042*a.z+.12*(1.-mature)+.085*(dust-.5)+.038*(m-.48);
    float gap=min(a.x-max(.034,width),(.72-.40*(1.-mature)-a.y)*1.8);
    gap=min(gap,14.*maturity+.36*(a.z-.5));
    float aa=clamp(px*24.,.028,.14);
    float plate=smoothstep(-aa,aa,gap)*base;
    float cap=smoothstep(.74,.80,a.z+.54*(weather-.49)+.65*(m-.45))*smoothstep(.045,.16,maturity);
    float disc=min(.31+.22*(a.z-.78)+.24*(dust-.49)-a.y,a.x-.12);
    float fruit=cap*smoothstep(-aa,aa,disc)*plate;
    float rim=gauss((disc-.036)/.047)*cap;
    float roundness=sqrt(sat(gap*3.4))*(1.-.46*a.y);
    h+=.003*base+plate*(.0014+.005*roundness+.001*dust+.0018*rim)+.003*fruit;
    // The cortex follows large ridges but fills the small hollows.
    h+=plate*(.004*(1.-dust)+.0014*(1.-grain)+.004*(1.-flake));
    vec3 cortex=mix(vec3(.135,.16,.043),vec3(.61,.53,.126),sat(.28+.51*a.z+1.75*(m-.5)+.63*(weather-.5)));
    cortex=mix(cortex,vec3(.61,.67,.31),.6*(1.-mature));
    cortex*=.49+.42*dust+.34*grain+.13*noise2(p*681.);
    cortex=mix(cortex,vec3(.59,.61,.37),.35*gauss((gap-.073)/.08));
    vec3 black=vec3(.026,.024,.021)*(.30+dust+.48*grain);
    pigment=mix(stone,black,base);
    pigment=mix(pigment,cortex,plate);
    pigment=mix(pigment,black*.47,fruit);
    ao=(.16+.84*slit)*(.64+.36*smoothstep(.0,.085,fault))*mix(1.,.63+.37*roundness,base);
    shine=mix(.018+.075*flake,.007+.047*fruit,base);
    return h;
}
// Narkowicz ACES approximation
vec3 film(vec3 x){return (x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);}
vec3 render(vec2 samplePos){
    float phase=6.2831853*fract(uTime/3.);
    age=.5-.5*cos(phase+.31);
    px=(uCamMode==1?.72:1.96)/max(1.,uResolution.y);
    vec2 uv=(samplePos-.5*uResolution)*px;
    vec2 p=uv+(uCamMode==1?vec2(-.36,.17):vec2(0));
    vec3 albedo,tmp;
    float ao,spec,a,b;
    float h=relief(p,albedo,ao,spec);
    float eps=max(px*.68,.00065);
    vec3 n=normalize(vec3(h-relief(p+vec2(eps,0),tmp,a,b),h-relief(p+vec2(0,eps),tmp,a,b),eps));
    vec3 l=normalize(vec3(-.76,.6,.70));
    if(uLightMode==2)l=normalize(vec3(.92,.31,.19));
    if(uLightMode==3)l=normalize(vec3(.12,1.,.32));
    float key=max(0.,dot(n,l));
    vec3 c=albedo*(vec3(.19,.23,.29)+vec3(1.12,1.,.81)*key);
    c+=spec*pow(max(0.,dot(n,normalize(l+vec3(0,0,1)))),21.);
    // Raking light across the shoulder of the outcrop
    float sky=smoothstep(-.84,.68,p.y-.45*p.x+.44*(fbm(p*2.)-.5));
    c*=ao*(.59+.64*sky-.12*dot(uv,uv));
    c=pow(film(max(vec3(.0015),c)),vec3(.4545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return c;
}
void main(){
    vec2 p=gl_FragCoord.xy;
    fragColor=vec4(.5*(render(p+vec2(.26,.18))+render(p-vec2(.26,.18))),1);
}
