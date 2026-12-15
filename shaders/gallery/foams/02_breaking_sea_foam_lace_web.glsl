#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;

// -----------------------------------------------------------------------------
// Hash & Noise Utilities
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}
// Breaking sea-foam lace web. Hoskins hash, Worley cells, Narkowicz ACES.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-foams-lib-02-breaking-sea-foam-lace-web
float sq(float x){return x*x;}
float lace(vec2 p){
    vec2 a=floor(p), b=p-a;
    float d=9.,e=9.,f=9.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 k=vec2(x,y);
        vec2 r=k+.08+.84*hash22(a+k)-b;
        float h=dot(r,r);
        f=min(f,max(e,h));e=min(e,max(d,h));d=min(d,h);
    }
    return sqrt(e)-sqrt(d)-.10*(1.-smoothstep(0.,.25,f-d));
}
// Nearest spherical cap by fractional radius, including neighbouring cells.
vec3 cap(vec2 p,mat2 metric){
    vec2 a=floor(p), b=p-a;
    vec3 best=vec3(3.);
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 k=vec2(x,y);
        vec2 r=b-k-.08-.84*hash22(a+k);
        float size=.12+.46*sq(hash12(a+k+17.));
        r=metric*r/size;
        if(dot(r,r)<best.z)best=vec3(r,dot(r,r));
    }
    return best;
}
vec3 normalAt(float h,float pixel){
    return normalize(vec3(-dFdx(h),-dFdy(h),pixel));
}

// Value noise gradient in grid coordinates
vec2 slope(vec2 p){
    vec2 i=floor(p),f=fract(p),u=f*f*(3.-2.*f);
    float a=hash12(i),b=hash12(i+vec2(1,0)),c=hash12(i+vec2(0,1)),d=hash12(i+1.);
    return 6.*f*(1.-f)*vec2(mix(b-a,d-c,u.y),mix(c-a,d-b,u.x));
}
vec3 render(vec2 pt){
    vec2 uv=(pt-.5*uResolution)/uResolution.y;
    float t=2.*PI*fract(uTime/3.);
    float zoom=uCamMode==1?.40:1.;
    float px=zoom/uResolution.y;
    vec2 p=uv*zoom;
    p.y*=1.22;
    vec2 dir=vec2(.47,-.883);
    float phase=dot(p,dir)*5.7-t+2.1+.36*sin(6.*p.x+t);
    float crest=exp(4.*(cos(phase)-1.));
    vec2 q=p+dir*.041*sin(phase)+.014*vec2(cos(t+5.*p.y),sin(t+6.*p.x));
    float swell=.031*cos(phase)+.009*crest;
    q.y-=swell*.52;
    float clump=fbm(q*4.+2.1);
    vec2 eddy=vec2(fbm(q*5.),fbm(q*5.+21.))-.47;
    vec2 s=mat2(.89,-.46,.46,.89)*(q+.142*eddy);
    s*=vec2(4.3,7.8);
    float gap=lace(s);
    float small=lace(s*2.37+7.);
    float bits=fbm(q*46.);
    float load=.255*crest+.54*(clump-.5)+.28*(bits-.47)-.105*clamp(uOpen,0.,1.);
    float field=max(.139-gap,.052-small-.12*(1.-clump))+load;
    // Compensate local strain on individual caps while the raft compresses.
    mat2 metric=inverse(mat2(dFdx(q),dFdy(q)/1.22)/px);
    metric=.86*metric+.14*mat2(1.);
    vec3 bead=cap(q*72.,metric), froth=cap(q*213.+3.,metric);
    float grit=fbm(q*246.);
    float density=field+.049*(1.-min(2.,bead.z))+.052*(1.-min(2.,froth.z))+.155*(grit-.47);
    float foam=smoothstep(-.055,.044,density);
    float mass=smoothstep(-.14,.31,field);
    vec2 ripple=p*vec2(9.,18.)+eddy*1.5+.4*vec2(cos(t),sin(t));
    mat2 M=mat2(.8,.6,-.6,.8);
    vec2 grad=.125*slope(ripple)+.082*M*slope(ripple*M*2.2+vec2(sin(t),0.))
              +.047*slope(5.1*ripple+6.)+.025*slope(q*109.);
    vec2 waveSlope=-sin(phase)*(.031+.036*crest)*(dir*5.7+vec2(2.16*cos(6.*p.x+t),0.));
    vec3 N=normalize(vec3(-waveSlope-grad*vec2(.65,1.),1.));
    vec3 V=normalize(vec3(-.28*p.x,-.63-.28*p.y,1.));
    vec3 L=normalize(uLightMode==2?vec3(-1.,.15,.19):uLightMode==3?vec3(.1,1.,.44):vec3(-.53,.68,.91));
    vec3 R=reflect(-V,N);
    vec3 H=normalize(L+V);
    float depth=fbm(p*2.4+N.xy*.12+1.)+.27*cos(phase);
    vec3 sea=mix(vec3(.001,.015,.026),vec3(.013,.136,.118),smoothstep(.18,1.,depth));
    float sky=smoothstep(.23,1.,R.y-.23*R.x);
    float fres=.021+.979*pow(max(0.,1.-dot(V,N)),5.);
    sea+=vec3(.37,.6,.93)*(.32+sky*sky*4.6)*fres;
    sea+=vec3(1.,.94,.8)*1.8*pow(max(0.,dot(N,H)),205.);
    // Entrained air below the surface and attenuation at the wet contact.
    float plume=smoothstep(-.32,.18,field+.32*(bits-.47));
    sea+=vec3(.015,.049,.046)*plume*(.43+clump);
    sea*=1.-.26*smoothstep(-.085,.03,density);
    vec3 F=normalize(N+normalAt(.004*mass+.0012*bits,px)-vec3(0,0,1));
    float dome=sqrt(max(0.,1.-bead.z));
    vec3 B=normalize(vec3(bead.xy,dome)+.19*F);
    float spark=pow(max(0.,dot(B,H)),36.);
    float fleck=sqrt(max(0.,1.-froth.z));
    vec3 milk=mix(vec3(.105,.21,.23),vec3(.92,.99,1.),smoothstep(-.105,.26,density));
    milk*= (.32+.91*max(0.,dot(F,L)))*(.47+.58*grit+.28*fleck);
    float rim=exp(-sq((bead.z-.87)*6.));
    float shell=1.-smoothstep(.82,1.18,bead.z);
    vec3 film=mix(sea,milk,.16+.46*mass)*(.62+.47*max(0.,-dot(B,L)));
    film+=vec3(.7,.86,1.)*.18*sq(1.-dome)+spark*2.4;
    milk=mix(milk,film,shell)+rim*.24;
    milk*=1.-.42*smoothstep(.1,.7,froth.z)*(1.-smoothstep(.73,1.2,froth.z));
    milk+=0.85*pow(max(0.,dot(normalize(vec3(froth.xy,fleck)+.15*F),H)),24.);
    vec3 c=mix(sea,milk,foam);
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return pow(c,vec3(1./2.2));
}
void main(){
    vec2 d=vec2(.375,-.125), e=vec2(-d.y,d.x);
    fragColor=vec4(.25*(render(gl_FragCoord.xy+d)+render(gl_FragCoord.xy-d)
                   +render(gl_FragCoord.xy+e)+render(gl_FragCoord.xy-e)),1.);
}
