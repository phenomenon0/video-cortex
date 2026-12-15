#version 300 es
// float sdRoundCone(vec3 p, float r1, float r2, float h) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-086-sdRoundCone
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


// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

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
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
}

// ---- shader-skills library: sdf3d ----
// Round cone: sphere r1 at y = 0 smoothly hulled with sphere r2 at y = h.
float sdRoundCone(vec3 p, float r1, float r2, float h) {
    float b = (r1 - r2) / h;
    float a = sqrt(1.0 - b * b);
    vec2 q = vec2(length(p.xz), p.y);
    float k = dot(q, vec2(-b, a));
    if (k < 0.0) return length(q) - r1;
    if (k > a * h) return length(q - vec2(0.0, h)) - r2;
    return dot(q, vec2(a, b)) - r1;
}

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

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
// Rain patrol — profile study
// @render time=0.4
const float turn = 6.283185307;
const float searchArc = .15; // lateral travel of the near eye
const float exposure = 1.48;
float phase;
vec3 head, eyeA, eyeB;
void pose(){
    phase=turn*fract(iTime/3.0);
    head=vec3(.53+.045*sin(phase),-.18+.048*cos(phase),.035);
    eyeA=head+vec3(-.03+searchArc*sin(phase-.7),.865+.032*cos(phase),.16);
    eyeB=head+vec3(.69+.09*sin(phase-.3),.635+.095*cos(phase-.8),-.19);
}
// Express the sample in an orthonormal frame along the stalk.
float stalk(vec3 p,vec3 a,vec3 b,float base,float tip){
    vec3 axis=normalize(b-a);
    vec3 side=normalize(cross(axis,vec3(0,0,1)));
    vec3 q=(p-a)*mat3(side,axis,cross(side,axis));
    return sdRoundCone(q,base,tip,length(b-a));
}
float leaf(vec3 p){return p.y+.655-.054*p.x+.22*p.z+.21*p.z*p.z;}
float animal(vec3 p){
    vec3 q=p;
    q.y-=.054*p.x-.22*p.z;
    float wave=sin(29.*q.x-phase*3.);
    q.y+=.005*wave;
    float d=stalk(q*vec3(1,2.45,1),vec3(-1.48,-1.53,0),vec3(.56,-1.44,0),.105,.285)*.4;
    d=smin(d,stalk(p,vec3(-.76,-.442,0),vec3(.235,-.39,0),.273,.216),.12);
    d=smin(d,stalk(p,vec3(.15,-.427,0),head,.249,.169),.133);
    d=smin(d,length(p-head)-.183,.07);
    d=smin(d,length(p-vec3(-.37,-.221,-.03))-.374,.052);
    for(int i=0;i<2;i++){
        float s=float(i)*2.-1.;
        vec3 e=i==0?eyeA:eyeB;
        vec3 a=head+vec3(.036+.076*s,.074,-s*.089);
        vec3 v=p;
        float t=clamp(dot(p-a,e-a)/dot(e-a,e-a),0.,1.);
        v.xy-=t*(1.-t)*vec2(-.128,.105)*sin(phase-.95+s);
        float antenna=stalk(v,a,e,.064,.016);
        antenna=smin(antenna,length(p-e)-.046,.056);
        d=smin(d,antenna,.089);
        vec3 b=head+vec3(.413+.063*s,-.103+.066*s+.043*sin(phase-1.4+.55*s),-.206*s);
        d=smin(d,stalk(p,head+vec3(.12,-.035+.035*s,-s*.088),b,.047,.016),.043);
    }
    return d;
}
vec2 map(vec3 p){
    float d=animal(p),l=leaf(p)*.66;
    return l<d?vec2(l,2):vec2(d,1);
}
// The aperture rolls under the mantle. Each turn has its own depth.
vec3 shell(vec2 u){
    vec2 q=u-vec2(-.69,.046);
    float r=length(q);
    float a=mod(atan(q.y,q.x+.000001)+.643,turn);
    vec3 hit=vec3(-2,0,0);
    for(int i=0;i<5;i++){
        float t=a+turn*float(i);
        float R=.622*exp(-.133*t);
        float f=(r-R)/(.596*R);
        float lip=exp(-1250.*(t-.049)*(t-.049));
        float z=.52-.847*R+.995*R*sqrt(max(0.,1.-f*f))+.018*lip;
        z-=.46*pow(max(0.,1.-t*4.7),4.);
        if(abs(f)<1. && z>hit.x)hit=vec3(z,t,f);
    }
    return hit;
}
vec3 garden(vec2 u){
    float v=valueNoise(u*1.65)+.46*valueNoise(u*3.9)+.13*valueNoise(u*8.);
    float glow=exp(-1.6*dot(u-vec2(1.,.86),u-vec2(1.,.86)));
    vec3 c=vec3(.004,.012,.014)+vec3(.024,.091,.073)*v*v*v;
    c+=glow*vec3(.27,.26,.086)*v;
    for(int i=0;i<54;i++){
        vec2 h=hash22(vec2(i,29));
        float r=.028+.139*hash12(vec2(i,9));
        float d=length(u-(h-.5)*vec2(4,2.5))/r;
        c+=(vec3(.025,.069,.051)+glow*vec3(.94,.72,.33))*h.y*h.y*(1.-smoothstep(.66,1.28,d))*(.68+.31*d);
    }
    return c;
}
float cells(vec2 u){
    vec3 v=voronoiBorder(u,.86);
    return smoothstep(-.035,.205,v.x)*(.94-.6*dot(v.yz,v.yz));
}
vec3 sky(vec3 n,float rough){
    vec3 r=reflect(vec3(0,0,-1),n);
    float top=smoothstep(.24,.94,r.y);
    float window=length((r.xy-vec2(-.4,.69))*vec2(.58,1.75));
    return vec3(.38,.55,.65)*top+
      vec3(1,.91,.77)*(1.-smoothstep(.085,.102+rough,window))*smoothstep(-.2,.5,r.z)*3.6+
      vec3(1,.63,.25)*pow(max(dot(r,normalize(vec3(.86,.66,-.63))),0.),38.)*6.;
}
// Leaf ribs bend away from the midrib. Use the same field through the water.
vec3 blade(vec2 l){
    float rib=l.x-1.25*l.y+.36*l.y*l.y;
    float vein=pow(.5+.5*cos(rib*21.+valueNoise(l*5.)),26.);
    float fibers=valueNoise(vec2(rib*153.,l.y*14.));
    float fleck=valueNoise(l*111.);
    float green=.47*valueNoise(l*7.)+.15*fleck+.21*vein+.21*fibers;
    return mix(vec3(.011,.047,.006),vec3(.213,.411,.044),green*green);
}
vec3 dew(vec3 p,vec3 color,vec2 l,float radius){
    vec3 c=vec3(l.x,.054*l.x-.655-.22*l.y-.21*l.y*l.y,l.y);
    c.y+=.37*radius;
    vec2 uv=(p.xy-c.xy)/radius;
    float k=dot(uv,uv);
    if(k>2.8||p.z>c.z+radius)return color;
    float shadowRadius=length((p.xz-l)/radius+vec2(.49,-.13));
    color*=.33+.67*smoothstep(.74,1.37,shadowRadius);
    if(k>=1.)return color;
    vec3 n=vec3(uv,sqrt(1.-k));
    vec3 x=c+radius*n;
    if(leaf(x)<0.||x.z<p.z)return color;
    vec3 ray=refract(vec3(0,0,-1),n,.751);
    vec3 base=blade(x.xz+ray.xz*radius*1.45);
    float rim=pow(1.-n.z,3.);
    float caustic=exp(-7.*dot(uv+vec2(.39,.49),uv+vec2(.39,.49)));
    vec3 glass=base*(.16+6.*caustic+.45*n.y*n.y)+vec3(.011,.026,.014);
    glass+=vec3(.57,.71,.53)*pow(max(n.y,0.),3.)*.53;
    glass+=(.12+.84*rim)*sky(n,.038);
    glass+=vec3(9.,8.,6.)*pow(max(0.,dot(n,normalize(vec3(.51,.65,.54)))),180.);
    return glass*(.42+.58*smoothstep(.0,.4,leaf(x)/radius));
}
vec3 paint(vec2 u){
    vec3 sh=shell(u);
    vec3 p=vec3(u,1.1);
    float id=0.;
    for(int i=0;i<123;i++){
        vec2 m=map(p);
        if(p.z<=sh.x){id=3.;p.z=sh.x;break;}
        if(m.x<.00038){id=m.y;break;}
        p.z-=m.x*.89;
        if(p.z<-.55 && sh.x<-.55)break;
    }
    if(id==0.)return dew(p,garden(u),vec2(1.13,.103),.142);
    vec2 e=vec2(.001,0);
    vec3 n,albedo;
    float ao=1.,shine=.55,rough=.2,trans=0.;
    vec3 light=normalize(vec3(.91,.69,-.65));
    if(id==3.){
        vec3 dx=shell(u+e.xy)-sh,dy=shell(u+e.yx)-sh;
        n=normalize(vec3(-dx.x,-dy.x,.001));
        float fine=valueNoise(194.*u);
        float growth=sh.y-.18*sh.z+.006*valueNoise(u*7.);
        float stria=growth*208.;
        float ribs=valueNoise(vec2(stria,.9))+ .42*valueNoise(vec2(stria*2.1,sh.z));
        float f=sh.z+.042*valueNoise(u*11.)+.013*ribs+.067*sin(4.*sh.y+sh.z);
        float flecks=valueNoise(vec2(growth*65.,f*16.));
        float pigment=smoothstep(.065,.123,abs(f-.38))*smoothstep(.019,.051,abs(f-.56))*smoothstep(.038,.083,abs(f+.14));
        float amber=clamp(.24+.56*valueNoise(vec2(growth*39.,f*4.))+.29*fine,0.,1.);
        albedo=mix(vec3(.054,.009,.003),mix(vec3(.18,.029,.006),vec3(.91,.383,.092),amber),pigment);
        albedo=mix(albedo,vec3(.92,.64,.35),1.-smoothstep(.061,.089,sh.y));
        albedo*=.55+.45*ribs+.23*flecks;
        albedo*=.48+.52*smoothstep(.0,.07,sh.y);
        albedo+=vec3(.27,.116,.049)*smoothstep(.61,.88,flecks)*(.5+.5*pigment);
        vec2 tangent=normalize(vec2(-u.y+.046,u.x+.69)+.00001);
        n=normalize(n+vec3(tangent*(ribs-.72)*.31+.032*(fine-.5),.0)*smoothstep(.055,.22,length(u+vec2(.69,-.046))));
        ao=.19+.81*smoothstep(-.02,.34,p.z);
        trans=.32;
    }else{
        float d=map(p).x;
        n=normalize(vec3(map(p+e.xyy).x,map(p+e.yxy).x,map(p+e.yyx).x)-d);
        if(id==2.){
            vec2 l=p.xz;
            float rib=l.x-1.25*l.y+.16*l.y*l.y;
            float vein=pow(.5+.5*cos(rib*19.+valueNoise(l*5.)),12.);
            float fleck=valueNoise(l*108.);
            albedo=blade(l);
            n=normalize(n+vec3(.13*(fleck-.5),0,.11*vein+.092*valueNoise(l*73.)));
            float contact=max(0.,animal(p+vec3(0,.015,0)));
            ao=.037+.963*smoothstep(.0,.205,contact);
            // Penumbra towards the camera from the low sun behind the animal.
            float vis=1.;
            for(int j=1;j<=10;j++){
                float travel=.044*float(j);
                vis=min(vis,clamp(6.*animal(p+travel*light)/travel,0.,1.));
            }
            ao*=.27+.73*vis;
            shine=.083;
        }else{
            float foot=1.-smoothstep(.083,.147,leaf(p));
            // Carry the tubercles with the neck and with the moving feelers.
            vec2 v=u-(head.xy-vec2(.53,-.18))*smoothstep(-.39,.44,u.x);
            vec3 a=mix(eyeA,eyeB,smoothstep(.66,.77,u.x));
            float t=clamp(dot(p-head,a-head)/dot(a-head,a-head),0.,1.);
            vec2 rest=mix(vec2(-.03,.865),vec2(.69,.635),smoothstep(.66,.77,u.x));
            v-=t*(a.xy-head.xy-rest)*smoothstep(-.11,.18,u.y);
            v+=vec2(.13*p.z,-.29*v.x+.25*p.z);
            v+=.019*vec2(valueNoise(v*13.),valueNoise(v*9.+31.));
            vec2 k=v*vec2(24.,43.);
            float c=cells(k);
            vec2 grad=vec2(cells(k+vec2(.082,0)),cells(k+vec2(0,.082)))-c;
            float pore=valueNoise(v*156.);
            n=normalize(n+vec3(-grad*.66+(pore-.5)*.107,0));
            float flank=.31*c+.27*pore+.34*valueNoise(v*8.)+.108;
            albedo=mix(vec3(.064,.021,.01),vec3(.62,.303,.113),flank*flank);
            albedo=mix(albedo,vec3(.57,.34,.168)*(.73+.21*sin(95.*u.x+4.*pore)),foot);
            float eye=min(distance(p,eyeA+vec3(.012,.014,.039)),distance(p,eyeB+vec3(.012,.014,.039)));
            float iris=1.-smoothstep(.019,.026,eye);
            albedo=mix(albedo,vec3(.003,.002,.001),iris);
            ao=(.15+.85*smoothstep(0.,.118,leaf(p)))*( .39+.61*smoothstep(-.075,.142,distance(u,vec2(-.646,.03))-.635));
            trans=(.37+.73*smoothstep(-.13,.16,p.y))*(1.-iris);
            shine=.56;
            rough=.059;
        }
    }
    float diffuse=dot(n,light);
    float edge=pow(1.-max(0.,n.z),2.);
    vec3 lighting=vec3(.34,.41,.5)*(.62+.43*n.y)+vec3(3.5,2.39,1.18)*max(0.,diffuse);
    vec3 scatter=trans*vec3(1.,.47,.125)*(.17+.86*edge)*smoothstep(-.52,.45,diffuse);
    vec3 color=ao*(albedo*lighting+scatter+shine*(.23+1.37*edge)*sky(n,rough));
    if(id==2.){
        color=dew(p,color,vec2(1.13,.103),.142);
        color=dew(p,color,vec2(1.398,.405),.055);
        color=dew(p,color,vec2(.894,.335),.031);
        color=dew(p,color,vec2(-.96,.514),.062);
        color=dew(p,color,vec2(-.805,.571),.021);
        color=dew(p,color,vec2(.21,.802),.046);
    }
    return color;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    pose();
    vec3 sum=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5;
        vec2 u=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        sum+=tonemapAgXPunchy(exposure*paint(u)*exp(-.238*dot(u,u)));
    }
    fragColor=vec4(linearToSrgb(.25*sum)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
