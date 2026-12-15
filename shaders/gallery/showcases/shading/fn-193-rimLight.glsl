#version 300 es
// float rimLight(vec3 n, vec3 v, float power) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/shading/fn-193-rimLight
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
// VIGIL | Papaver at daybreak. Orthographic macro, coordinates in half-frame heights.
// @render time=0.5
#define DEBUG_MODE 0 // 5 rim only

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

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
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}

// ---- shader-skills library: noise ----
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D simplex noise with analytic gradient. Returns vec3(value, d/dx, d/dy). Sums three radial kernels (0.5 - r^2)^4 on a triangular lattice instead of blending four square-cell corners, so it has fewer axis-aligned artifacts than gradientNoise. rotation (radians) spins every lattice gradient: animating it gives flow noise that churns in place instead of sliding (Perlin and Neyret 2001). Scaled so |value| <= 1 exactly.
vec3 simplexNoiseD(vec2 p, float rotation) {
    const float SKEW = 0.36602540378;     // (sqrt(3) - 1) / 2: square lattice -> triangle lattice
    const float UNSKEW = 0.21132486541;   // (3 - sqrt(3)) / 6
    vec2 cell = floor(p + (p.x + p.y) * SKEW);
    vec2 d0 = p - cell + (cell.x + cell.y) * UNSKEW;
    vec2 o = (d0.x > d0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);   // which of the cell's two triangles holds p
    vec2 corners[3] = vec2[3](cell, cell + o, cell + 1.0);
    vec2 offsets[3] = vec2[3](d0, d0 - o + UNSKEW, d0 - 1.0 + 2.0 * UNSKEW);
    mat2 spin = rot2(rotation);
    vec3 sum = vec3(0.0);
    for (int k = 0; k < 3; k++) {
        vec2 d = offsets[k];
        float t = max(0.5 - dot(d, d), 0.0);
        vec2 g = spin * latticeGradient(corners[k]);
        float gd = dot(g, d);
        float t3 = t * t * t;
        // value t^4 (g.d); gradient t^4 g - 8 t^3 (g.d) d
        sum += vec3(t3 * t * gd, t3 * t * g - 8.0 * t3 * gd * d);
    }
    return 99.2 * sum;   // 1 / max over the simplex of sum t^4 |d|
}
vec3 simplexNoiseD(vec2 p) { return simplexNoiseD(p, 0.0); }
// 2D simplex noise.
float simplexNoise(vec2 p) { return simplexNoiseD(p, 0.0).x; }

// ---- shader-skills library: shading ----
// Rim light from the viewing angle: strongest at silhouettes.
float rimLight(vec3 n, vec3 v, float power) {
    return pow(clamp(1.0 - dot(n, v), 0.0, 1.0), power);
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
const float POWER=1.85;
const float BACK=3.8;
const vec3 sun=vec3(1.,.63,.235);
float px;
float cover(float d){return 1.-smoothstep(-px,px,d);}
float sqrP(float x){return x*x;}
float cloud(vec2 p){return .5+.5*simplexNoise(p);}

// Defocused grass, with aperture discs where the sky breaks through.
vec3 meadow(vec2 p,float t){
    p.x+=.016*sin(t+p.y);
    float sky=smoothstep(-.6,1.8,p.x*.52+p.y+.25*simplexNoise(p*2.5));
    vec3 c=mix(vec3(.003,.013,.018),vec3(.055,.16,.135),sky);
    c*=.35+cloud(p*3.)+.26*cloud(p*8.);
    for(int i=0;i<9;i++){
        vec2 r=hash22(vec2(i,32));
        float d=p.x-(r.x-.5)*4.+(.3-r.y)*p.y+.03*sin(t+r.x*5.);
        c*=1.-.63*exp(-sqrP(d/(.04+.14*r.y)))*smoothstep(-.9,.6,-p.y);
    }
    for(int i=0;i<44;i++){
        vec2 r=hash22(vec2(i,17));
        float size=.024+.19*hash12(r*91.);
        float d=length(p-(r-.5)*vec2(4.,2.5))/size;
        c+=mix(vec3(.32,.72,.65),sun,sky)*(.011+sky*sky*.48)
          *(.6+.55*smoothstep(.55,1.1,d))*(1.-smoothstep(.75,1.25,d));
    }
    return c+sun*1.4*exp(-2.2*dot(p-vec2(1.53,1.04),p-vec2(1.53,1.04)));
}

// Each sheet fans out from the calyx. Wrinkles shorten toward its free edge.
float tissue(vec2 p,float id){
    vec2 s=vec2(p.x/(.46+p.y)+id*1.7,p.y);
    s.x+=.024*simplexNoise(s*vec2(5.,6.)+id);
    return .022*simplexNoise(s*vec2(14.,3.))
          +.009*simplexNoise(s*vec2(33.,9.))
          +.004*simplexNoise(s*vec2(56.,21.))
          +.0017*simplexNoise(s*vec2(115.,47.));
}
vec3 silk(vec3 c,vec2 q,float t,float gap){
    for(int i=0;i<4;i++){
        float k=float(i);
        vec2 p=q-vec2((k-1.5)*.139,.89+.087*sin(2.8*k));
        p.x-=.16*sin(4.5*k)*p.y+.023*sin(t-.65*k)*smoothstep(.0,.6,p.y);
        vec2 extent=vec2(.31-.028*k,.485+.055*cos(k*3.));
        vec2 r=p/extent;
        float d=(length(r)-1.)*.34;
        if(d>.09)continue;
        vec2 uv=p+vec2(0.,.49);
        float h=tissue(uv,k);
        vec2 edge=p/max(.1,length(r))+vec2(0.,.49);
        d+=tissue(edge,k)*.43+.014*simplexNoise(edge*10.)+.003*simplexNoise(edge*46.);
        vec2 e=vec2(.003,0.);
        vec2 grad=vec2(tissue(uv+e,k)-tissue(uv-e,k),tissue(uv+e.yx,k)-tissue(uv-e.yx,k))/.006;
        vec3 n=normalize(vec3(r* .73+grad*.31,sqrt(max(.025,1.-dot(r,r)))));
        float rim=rimLight(n,vec3(0,0,1),POWER);
        float light=max(0.,dot(n,normalize(vec3(.85,-.25,.24))));
        float thin=exp(-abs(d)*64.);
        vec3 red=vec3(.49,.014,.008)*(.24+light*1.6+1.35*thin)*exp(18.*h);
        red+=vec3(1.,.107,.011)*(rim*.87+thin*.4)*(.48+light);
        red+=vec3(.65,.065,.009)*smoothstep(.02,.52,q.x)*(.31+light+thin);
        red*=smoothstep(-.04,.27,gap)*.95+.045;
        if(DEBUG_MODE!=5)c*=1.-.78*exp(-max(d,0.)*39.);
        if(DEBUG_MODE==5)red=vec3(rim);
        c=mix(c,red,cover(d));
    }
    return c;
}
float shell(float y){
    float h=(y-.697)/.697;
    float w=.065+.408*sqrt(max(0.,1.-h*h))*(1.+.18*h);
    return mix(.053+.009*cos(y*3.),w,1.-exp(-18.*sqrP(max(y,0.))));
}
float opening(vec2 q){
    float seam=q.x+.055-.075*sin(q.y*5.);
    return q.y-.542-1.23*abs(seam)+.014*sin(q.y*24.+q.x*6.)+.008*simplexNoise(q*25.);
}
// Tapered trichomes in arc coordinates. Search adjacent root intervals.
vec3 whiskers(vec3 c,float x,float y,float facing,float t){
    float side=sign(x);
    float stepY=.011;
    for(int j=-6;j<=6;j++){
        float cell=floor(y/stepY)+float(j);
        vec2 r=hash22(vec2(cell,side+stepY));
        float root=(cell+r.x)*stepY;
        if(root>1.29)continue;
        float w=shell(root);
        if(root>.85 && opening(vec2(side*w,root))>0.)continue;
        float len=(.038+.075*r.y*r.y)*(.8+.2*cos(root*7.));
        float f=(abs(x)-w+.006)/len;
        if(f<0.||f>1.)continue;
        float bend=(.18+.51*(r.x-.5)+.12*sin(t+root*4.))*f+.13*f*f;
        float dist=abs(y-root-bend*len);
        float a=cover(dist+.00016)*smoothstep(-.03,.13,f)*(1.-smoothstep(.36,1.,f));
        c+=sun*a*(.18+facing*3.9)*(.4+r.y);
    }
    return c;
}


// Small pinned dew lenses, with a dark meniscus, lower caustic and sky reflection.
vec3 dew(vec3 c,vec2 p,float radius,float angle){
    vec2 r=rot2(angle)*p/radius;
    float l=length(r);
    if(l>1.9)return c;
    vec3 n=vec3(r,sqrt(max(0.,1.-l*l)));
    float reflection=rimLight(normalize(n),vec3(0,0,1),2.3);
    float focus=exp(-10.*dot(r+vec2(.54,-.17),r+vec2(.54,-.17)));
    vec3 glass=c*(.28+.23*r.x)+vec3(.34,.55,.095)*focus;
    glass+=vec3(.17,.33,.36)*reflection+sun*7.*exp(-77.*sqrP(length(r-vec2(.52,-.38))));
    glass+=vec3(.51,.68,.77)*exp(-38.*sqrP(length(r-vec2(.18,-.65))));
    c*=1.-.83*exp(-1.8*sqrP(length(r+vec2(.49,-.08))));
    return mix(c,glass,cover((l-1.)*radius));
}

// Foreshortened bristles, rooted on the face of the sepal.
vec3 downy(vec3 col,vec2 q,float u,float rim,float key){
    vec2 grid=vec2(.043,.049);
    vec2 cell=floor(q/grid);
    for(int i=-1;i<=1;i++)
    for(int j=-1;j<=1;j++){
        vec2 id=cell+vec2(i,j);
        vec2 r=hash22(id);
        vec2 root=(id+r)*grid;
        float k=hash12(id+7.);
        if(k<.25||abs(root.x)>shell(root.y)-.004)continue;
        vec2 b=vec2(u*.044+.018*(r.y-.5),.013+.021*r.x)*(.53+.56*k);
        vec2 delta=q-root;
        float h=clamp(dot(delta,b)/dot(b,b),0.,1.);
        float a=cover(length(delta-b*h)+.00019)*(1.-h*h);
        col*=1.-.52*exp(-sqrP(length(delta)*204.));
        col+=sun*a*(.18+key+rim)*k;
    }
    return col;
}
vec3 photograph(vec2 p,float t){
    vec3 c=meadow(p,t);
    if(DEBUG_MODE==5)c=vec3(0);
    p.x-=.063*sin(t)*(p.y+1.);
    vec2 b=p-vec2(-.71,.115);
    float a=.73+.069*sin(t-.65);
    vec2 axis=vec2(cos(a),sin(a));
    vec2 q=vec2(dot(b,axis)-.622,dot(b,vec2(axis.y,-axis.x)));
    float x=q.x,y=q.y;
    if(y<0.||b.x<-.16){
        vec2 B=vec2(b.x,max(b.y,.0001));
        x=length(B)-.622;
        y=-.622*(atan(B.y,B.x)-a)+min(0.,b.y);
        axis=normalize(B);
    }
    float w=shell(y);
    float face=max(0.,dot(axis,vec2(.68,.77))*sign(x));
    float seam=x+.055-.075*sin(y*5.);
    float gap=opening(vec2(x,y));
    // A moving penumbra from grass between the bud and the sun.
    float beam=.19+.81*smoothstep(-.23,.21,p.x-.55*p.y+.57*sin(t+.15)+.12);
    if(y>.23&&abs(x)<.68&&y<1.62)c=silk(c,q,t,gap);
    if(abs(x)>w+.14||y>1.29)return c;
    float u=clamp(x/w,-1.,1.);
    float az=asin(u);
    vec2 s=vec2(az*mix(.06,.44,smoothstep(.02,.32,y)),y);
    float grain=simplexNoise(s*vec2(88.,51.));
    float d=max(abs(x)-w+.002*grain,gap);
    if(d<.014){
        float slope=(shell(y+.004)-shell(y-.004))/.008;
        float ridge=az*14.+.6*sin(6.*y)+.38*simplexNoise(s*5.);
        float vein=cos(ridge);
        float lip=exp(-abs(gap)*84.);
        float z=sqrt(max(0.,1.-u*u));
        vec3 n=normalize(vec3(u-sign(seam)*lip*.58+.08*sin(ridge)+grain*.069,
                               -slope+.5*lip+.055*simplexNoise(s*91.),z+.001));
        vec3 L=normalize(vec3(dot(axis,vec2(.78,.95)),dot(axis,vec2(-.95,.78)),-.48));
        float rim=rimLight(n,vec3(0,0,1),POWER);
        float key=max(0.,dot(n,L))*sqrt(beam);
        float fiber=simplexNoise(s*vec2(163.,23.));
        vec3 skin=mix(vec3(.026,.052,.01),vec3(.259,.33,.048),.43+.23*vein+.26*simplexNoise(s*vec2(21.,6.))+.13*grain+.1*fiber);
        vec3 col=skin*(vec3(.28,.44,.47)+3.*key+lip*.9);
        col+=rim*BACK*(sun*(.017+key*key)+vec3(.019,.039,.055)*max(0.,-n.x));
        col+=sun*.32*lip;
        if(y>.12){
            float tilt=a-.73+.063*sin(t);
            col=downy(col,q,u,rim,key);
            col=dew(col,q-vec2(.116,.415),.053,tilt);
            col=dew(col,q-vec2(.209,.468),.023,tilt);
            col=dew(col,q-vec2(.165,.335),.012,tilt);
            col=dew(col,q-vec2(-.238,.59),.026,tilt);
        }
        if(DEBUG_MODE==5)col=vec3(rim);
        c=mix(c,col,cover(d));
    }
    if(DEBUG_MODE!=5&&abs(abs(x)-w)<.135)c=whiskers(c,x,y,face*beam,t);
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    px=1.05/iResolution.y;
    vec2 p=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2)-.5,float(i/2)-.5)/iResolution.y;
        vec3 sampleColor=photograph(p+offset,6.2831853*fract(iTime/3.));
        if(DEBUG_MODE==5)c+=.25*sampleColor;
        else c+=.25*tonemapAgXPunchy(sampleColor*1.23/(1.+.18*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
