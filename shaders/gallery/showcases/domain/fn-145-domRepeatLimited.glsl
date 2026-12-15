#version 300 es
// vec2 domRepeatLimited(vec2 p, vec2 s, vec2 lim) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-145-domRepeatLimited
precision highp float;
precision highp int;
precision mediump sampler3D;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform float iFrameRate;
uniform int iFrame;
uniform vec4 iMouse;
uniform vec4 iDate;
uniform float iChannelTime[4];
uniform vec3 iChannelResolution[4];
uniform highp sampler2D iChannel0;
uniform highp sampler2D iChannel1;
uniform highp sampler2D iChannel2;
uniform highp sampler2D iChannel3;
out vec4 st_FragColor;
// The Last Showing · a fifteen-lamp cinema chase
// @render time=0.05

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random float in [0,1) for an integer-valued 3D input.
float hash13(vec3 p) {
    uvec3 q = uvec3(ivec3(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y + pcgHash(q.z))));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// 2D value noise with analytic derivatives. Returns vec3(value, d/dx, d/dy).
vec3 valueNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    float k1 = b - a, k2 = c - a, k3 = a - b - c + d;
    return vec3(a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
                du * vec2(k1 + k3 * u.y, k2 + k3 * u.x));
}
// 2D value noise.
float valueNoise(vec2 p) { return valueNoiseD(p).x; }
// 3D value noise.
float valueNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(hash13(i + vec3(0, 0, 0)), hash13(i + vec3(1, 0, 0)), u.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

// ---- shader-skills library: domain ----
// Repetition limited to cells -lim..+lim on each axis (2*lim + 1 copies).
vec2 domRepeatLimited(vec2 p, vec2 s, vec2 lim) { return p - s * clamp(floor(p / s + 0.5), -lim, lim); }
vec3 domRepeatLimited(vec3 p, vec3 s, vec3 lim) { return p - s * clamp(floor(p / s + 0.5), -lim, lim); }

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const vec2 LIMIT=vec2(2.,1.);
const float R=.316;
const vec3 fire=vec3(1.,.238,.027);
const vec3 brass=vec3(.66,.345,.129);
float sqrL(float a){return a*a;}
float band(float d,float w,float blur){return 1.-smoothstep(w,w+blur,abs(d));}
mat2 spin(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
vec2 cell(vec2 p){return domRepeatLimited(p,vec2(1.),LIMIT);}
float charge(vec2 id){
    float x=fract(mod(iTime,3.)/3.-(id.x+abs(id.y))/7.+.5)-.5;
    return exp(-107.*x*x/(1.-.57*tanh(16.*x)))*band(x,.39,.1);
}
// Diffusion and reflected spill extend across cell boundaries.
float spill(vec2 p,float k){
    float sum=0.;
    for(int y=-1;y<=1;y++)for(int x=-2;x<=2;x++){
        vec2 id=vec2(x,y),d=p-id;
        sum+=charge(id)*exp(-k*dot(d,d));
    }
    return sum;
}
// Studio skylight with dark mullions, a thin strip and warm bounce.
vec3 studio(vec3 r,vec2 pos,float blur){
    vec2 w=r.xy+.075*pos;
    float sky=smoothstep(.16,.91,w.y);
    vec2 a=spin(.36)*(w-vec2(-.33,.55));
    float b=.014+blur;
    float pane=band(a.x,.47,b)*band(a.y,.155,b)*smoothstep(-.04,.23,r.z);
    pane*=1.-.88*band(fract(5.*a.x)-.5,.028,b*4.);
    pane*=1.-.75*band(a.y+.06,.009,b);
    float strip=band(w.x-.77+.28*w.y,.037,b)*band(w.y,.53,b)*smoothstep(.03,.33,r.z);
    return vec3(.62,.82,1.)*(.033+.67*sky+pane*21.+strip*6.)
        +vec3(1.,.61,.31)*(.18+3.*band(r.z+.22,.045,b))*smoothstep(.08,.78,-w.y);
}
vec3 panel(vec2 p,vec3 v,float light){
    vec2 q=cell(p);
    float r=length(q);
    float dist=sdBox(p,vec2(2.48,1.37))-.17;
    float pits=valueNoise(p*86.);
    float fleck=.48*pits+.32*valueNoise(p*36.)+.2*valueNoise(p*9.);
    float loss=smoothstep(.755,.88,fleck+.19*band(dist,.028,.065)+.15*band(r-.425,.02,.06));
    vec3 enamel=vec3(.009,.051,.073);
    float pin=band(dist+.046,.006,.004)+band(dist+.096,.002,.005);
    enamel=mix(enamel,vec3(.81,.57,.285),pin*(.6+.4*pits));
    enamel=mix(enamel,vec3(.107,.034,.012)*(.4+1.8*pits),loss);
    vec3 micro=valueNoiseD(p*62.);
    vec2 slope=.033*micro.yz+.092*valueNoiseD(p*4.).yz;
    vec3 n=normalize(vec3(slope,1.));
    vec3 c=enamel*(.56+.55*fleck+.42*valueNoise(2.*p)) + .023*studio(reflect(-v,n),p,.24)*(1.-loss);
    c*=.33+1.3*exp(-.4*sqrL(p.x+.62*p.y+1.4));
    float d=length(cell(p-vec2(.105,-.113)));
    c*=.24+.76*smoothstep(.29,.495,d);
    c*=.14+.86*smoothstep(.394,.496,r);
    c+=fire*light*(.17+enamel.r);
    if(dist>0.){
        float brush=valueNoise(vec2(dist*230.,(p.x+p.y)*2.));
        c=brass*(.13+.36*brush)*(1.+.8*cos(94.*dist)+3.*band(dist-.022,.005,.009));
        c*=.24+.76*smoothstep(.0,.014,dist);
        if(dist>.085){
            // Project the vertical wall of the case to the velvet below.
            vec2 back=p-.128*v.xy/v.z;
            float side=sdBox(back,vec2(2.48,1.37))-.255;
            float fold=sin(6.*p.x+2.*p.y+2.2*valueNoise(p*.87));
            c=vec3(.064,.009,.015)*(.71+.4*fold)*(.82+.23*pits)
              *(.09+.91*smoothstep(-.09,.27,side));
            if(side<0.){
                float h=(dist-.085)/(.085-dist+side);
                c=vec3(.046,.019,.009)*(.74+.37*pits)*(1.+2.*band(h+.6,.04,.04));
            }
        }
    }
    vec2 corner=abs(p)-vec2(2.498,1.335);
    float rr=length(corner);
    if(rr<.103){
        vec2 slot=spin(5.*hash12(sign(p)+4.))*corner;
        c*=smoothstep(.064,.103,rr);
        if(rr<.073){
            vec3 sn=normalize(vec3(corner,.071));
            c=vec3(.42,.36,.28)*studio(reflect(-v,sn),p,.18)*(.43+.73*pits);
            c+=vec3(.48,.37,.22)*band(rr-.062,.002,.004);
            c*=.074+.926*smoothstep(.006,.012,abs(slot.y));
        }
    }
    return c;
}
// Revolved rolled flange, ribbed insulating barrel, retaining lip.
vec2 profile(vec2 h){
    float foot=sdBox(h-vec2(.20,.028),vec2(.19,.013))-.018;
    float body=sdBox(h-vec2(.18,.103),vec2(.173,.036))-.02;
    float lip=sdBox(h-vec2(.176,.172),vec2(.184,.009))-.018;
    vec2 a=vec2(min(foot,lip),1.);
    if(body<a.x)a=vec2(body,2.);
    return a;
}
vec3 socket(vec2 p,vec2 slope,vec3 v,vec3 c,float light){
    float z=.203;
    vec2 q,h,m;
    for(int i=0;i<26;i++){
        q=cell(p+z*slope);
        h=vec2(length(q),z);
        m=profile(h);
        if(m.x<.0002)break;
        z-=m.x*v.z;
        if(z<0.)return c;
    }
    if(m.x>.001)return c;
    vec2 id=p+z*slope-q;
    float hot=charge(id);
    vec2 u=q/max(h.x,.0001);
    vec2 e=vec2(.0005,0.);
    vec2 g=vec2(profile(h+e.xy).x-profile(h-e.xy).x,profile(h+e.yx).x-profile(h-e.yx).x);
    vec3 n=normalize(vec3(u*g.x,g.y)+vec3(0,0,1e-8));
    float radial=atan(q.y,q.x+1e-7);
    float grain=valueNoise(vec2(h.x*310.+z*280.,u.y*5.+p.x*2.));
    float tarnish=valueNoise((p+z*slope)*41.);
    n=normalize(n+vec3(u*(.13*grain-.065),.06*tarnish));
    vec3 env=studio(reflect(-v,n),p,.135);
    vec3 col=brass*(.067+.54*env)*(.54+.54*grain+.27*tarnish);
    if(m.y>1.5){
        float rib=.5+.5*cos(radial*98.);
        col=(vec3(.033,.018,.012)+.085*env)*(.33+.67*rib)*(.57+grain);
    }
    if(z>.196){
        col*=.32+.68*smoothstep(.29,.36,h.x);
        col*=1.-.72*band(h.x-.34,.002,.003);
        if(h.x<.297){
            float r=h.x;
            col=brass*(.064+.19*env)*(.76+.24*cos(151.*r))*(.45+.55*grain);
            col+=brass*pow(abs(u.x*.82+u.y*.57),14.)*.28;
            col*=.23+.77*smoothstep(.225,.27,r);
            col*=1.-.84*band(r-.277,.006,.007);
            if(r<.155)col=vec3(.017,.013,.011)+.037*env*band(r-.112,.003,.006);
            col+=fire*hot*(.16+.74*band(r-.25,.01,.013));
        }
    }
    return col+brass*fire*(light*.07+hot*.09);
}
vec3 lamp(vec2 p,vec2 slope,vec3 v,vec3 c){
    vec2 center=p+.386*slope;
    vec2 q=cell(center),id=center-q;
    vec3 ray=vec3(q,0.);
    vec3 nearPt=ray-v*dot(v,ray);
    float r=length(nearPt);
    if(r>=R)return c;
    float z=sqrt(max(0.,R*R-r*r));
    vec3 n=(nearPt+z*v)/R;
    vec3 refl=reflect(-v,n);
    float seed=hash12(id+17.);
    // Fine striae of blown glass affect reflected light only.
    refl=normalize(refl+.006*valueNoiseD((q+id)*20.)+.008*sin(52.*n.z));
    float hot=charge(id);
    vec3 glow=hot*fire;
    float f=.043+.87*pow(max(0.,1.-z/R),4.);
    // Front and rear surfaces of the blown shell form paired reflections.
    vec2 b=spin(seed*1.66-.83)*(q+.038*slope)*(.92-.12*r);
    vec2 a=vec2(abs(b.x),b.y);
    float endRadius=.143+.006*sin(3.*1.78+seed)+hot*.003;
    vec2 contact=endRadius*vec2(sin(1.78),cos(1.78));
    float wire=sdSegment(a,vec2(.035,-.085),contact);
    vec2 foot=spin(seed*1.66-.83)*(.196*slope);
    float post=sdSegment(b,foot,vec2(0.,-.087));
    // A suspended tungsten loop with a cool tail at each crimp.
    float ang=atan(max(a.x,1e-7),b.y);
    float bend=.143+.006*sin(3.*ang+seed)+hot*.003;
    float coil=length(vec2(length(b)-bend,max(ang-1.78,0.)*.14));
    float turns=.76+.24*cos(ang*83.);
    float stem=length((b-vec2(0,-.087))*vec2(.65,1.));
    float edge=1.-z/R;
    c*=vec3(.68,.78,.83)*(.14+.86*smoothstep(.06,.66,z/R));
    c=mix(c,vec3(.021,.015,.008)+glow*.21+.14*band(post-.016,.001,.003),.79*band(post,.021,.005));
    c=mix(c,vec3(.021,.016,.01)+.1*band(stem-.026,.001,.005)+glow*.38,band(stem,.034,.005));
    c=mix(c,vec3(.022)+.19*band(wire-.003,.001,.002)+glow*.62,band(wire,.004,.004));
    c=mix(c,vec3(.21,.127,.044)+glow*2.,band(length(a-contact),.008,.003));
    c=mix(c,vec3(.011)+glow*87.*turns,band(coil,.0025,.005));
    c+=glow*(5.*exp(-103.*coil)+.82*exp(-15.*coil));
    c=mix(c,studio(refl,id,.019),f);
    vec2 streak=spin(-.64)*(refl.xy-vec2(-.72,-.29)+.043*id);
    c+=vec3(.16,.21,.26)*band(streak.x,.016,.023)*band(streak.y,.19,.055)*smoothstep(.1,.36,refl.z);
    c+=.015*studio(refl+vec3(.052,-.037,0),id,.026);
    c+=vec3(.38,.56,.68)*(.11*edge+.36*band(r-.304,.0005,.006))*(.44+.41*n.y);
    c+=glow*(.067+1.23*band(r-.294,.001,.006)+.45*band(r-.26,.002,.009));
    // Tiny virtual images of the other bulbs in this bank.
    for(int y=-1;y<=1;y++)for(int x=-2;x<=2;x++){
        vec2 other=vec2(x,y), delta=other-id;
        float ds=dot(delta,delta);
        if(ds>.1 && ds<4.1){
            vec3 incident=normalize(vec3(delta,0.)-.316*n);
            float d=length(incident-refl);
            c+=fire*charge(other)*(.24*exp(-7.*d)+1.8*exp(-133.*d*d))/ds;
        }
    }
    return c;
}
vec3 expose(vec2 fc){
    vec2 uv=(fc-.5*iResolution.xy)/iResolution.y*3.44;
    uv=spin(.078)*uv;
    float tilt=.614;
    vec3 cam=vec3(-1.35,-sin(tilt)*13.,cos(tilt)*13.);
    vec3 v=normalize(cam-vec3(uv.x,uv.y*cos(tilt),uv.y*sin(tilt)));
    vec2 slope=v.xy/v.z;
    vec2 p=cam.xy-cam.z*slope-vec2(.09,.078);
    // Thin-shell lateral displacement, strongest near a tangent.
    vec2 center=p+.386*slope;
    vec3 offset=vec3(cell(center),0.);
    vec3 lateral=offset-dot(offset,v)*v;
    float rho=length(lateral)/R;
    vec2 lens=(lateral.xy-lateral.z*slope)*smoothstep(.43,1.,rho)*band(rho,.935,.065)*.145;
    vec2 direct=p;
    p-=lens;
    float light=spill(p,4.);
    vec3 c=panel(p,v,light);
    c=socket(p,slope,v,c,light);
    c=lamp(direct,slope,v,c);
    c+=fire*spill(direct+.39*slope,7.)*.125;
    c*=1.-.058*dot(uv,uv);
    return tonemapAgXPunchy(c);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 col=vec3(0);
    for(int j=0;j<2;j++)for(int i=0;i<2;i++)
        col+=expose(fragCoord+(vec2(i,j)-.5)*.5);
    fragColor=vec4(linearToSrgb(.25*col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
