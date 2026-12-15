#version 300 es
// vec3 quinticFade(vec3 f) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-028-quinticFade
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
// The train | peacock covert in a passing breeze
// @render time=1.2
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: hash ----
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
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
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
const float turn = 6.28318530718;

// Each corner stores local displacement, tilt and flex.
vec3 planeField(vec3 c, vec2 w) {
    return mix(mix(hash33(c),hash33(c+vec3(1,0,0)),w.x),
               mix(hash33(c+vec3(0,1,0)),hash33(c+vec3(1,1,0)),w.x),w.y);
}
vec3 field(vec3 p) {
    vec3 w = quinticFade(fract(p));
    vec3 c = floor(p);
    c.z = mod(c.z,4.0);
    vec3 low = planeField(c,w.xy);
    c.z = mod(c.z+1.0,4.0);
    return mix(low,planeField(c,w.xy),w.z)-0.5;
}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
// Defocused train behind the focal feather.
vec3 understory(vec2 uv,float a){
    vec2 q=uv+.025*vec2(cos(a),sin(a));
    float r=length((q-vec2(-1.53,.85))*vec2(.8,1.0));
    vec3 c=vec3(.003,.009,.009)+vec3(.006,.052,.043)*bell((r-.84)*4.0)
         +vec3(.064,.029,.006)*bell((r-.65)*9.0);
    for(int i=0;i<21;i++){
        vec3 k=hash33(vec3(i,52,17));
        float d=length(q-(k.xy-.5)*vec2(3.9,2.25));
        c+=vec3(.041,.112,.095)*sq(k.z)*(1.0-smoothstep(.04,.16,d));
    }
    float b=q.x-.46*q.y+.18*sq(q.y);
    return c+vec3(.008,.024,.021)*bell((b-1.52)*3.0)*(.6+.26*sin(29.0*b)+.14*sin(40.0*b));
}
vec3 pigment(vec2 p,float tilt,float grain){
    float x=p.x,y=p.y;
    float r=length(vec2(x*(1.09+.19*y),y+.012))+.022*grain;
    float heart=length(vec2(x*1.05,y+.097+.102*bell(x*11.0)))+.011*grain;
    vec3 col=mix(vec3(.014,.106,.047),vec3(.14,.21,.033),smoothstep(-.4,.5,tilt));
    col=mix(col,vec3(.51,.4,.062),1.0-smoothstep(.718,.78,r));
    col=mix(col,vec3(.038,.023,.009),1.0-smoothstep(.697,.71,r));
    col=mix(col,vec3(.68,.221,.032),1.0-smoothstep(.64,.691,r));
    col=mix(col,vec3(.21,.085,.028),1.0-smoothstep(.525,.62,r));
    col=mix(col,vec3(.005,.59,.38),1.0-smoothstep(.5,.536,r));
    col=mix(col,mix(vec3(.004,.028,.31),vec3(.002,.195,.54),smoothstep(-.6,.5,tilt)),1.0-smoothstep(.36,.431,r));
    return mix(col,vec3(.002,.002,.012),1.0-smoothstep(.21,.23,heart));
}
vec3 photo(vec2 uv,float t,float px,vec3 bg){
    float a=t*turn;

    vec2 p=uv-vec2(.14,-.015);
    p=mat2(.56,.82849,-.82849,.56)*p;
    vec3 wind=field(vec3(1.54*p,4.0*t));
    p.x+=.064*sin(a-1.6*p.y)+.055*wind.x+.025*sq(p.y);
    p.y+=.023*wind.z;
    vec3 grain=field(vec3(14.0*p,1.6));
    float y=p.y;
    // Inverse vane coordinates. Round the chevron above the shaft.
    float taper=1.0+.66*sq(max(0.0,y+.04));
    float gap=.048*smoothstep(-.43,-.04,y);
    float x=sqrt(sq(p.x+.022*gap*sin(14.0*y))+sq(gap))*taper;
    float root=y-x*(.63+.49*y)-.91*x*x;
    float loose=smoothstep(.68,1.14,-root);
    float u=x/(1.0+.24*abs(root));
    // Bend bundles in unison before resolving the individual filaments.
    root+=u*(.065*wind.z+.019*sin(5.0*y+1.0+a)*loose);
    root=max(root,-.66)-1.38*log(1.0+max(0.0,-root-.66)/1.38);
    vec3 clump=field(vec3(root*9.0,5.0,u*1.6));
    float bent=root+(.035+.01*loose)*min(.82,u)*clump.x+.005*grain.y;
    float b=bent*55.0+270.0;
    vec3 id=hash33(vec3(floor(b),1.0,8));
    float h=fract(b)-.5;
    float end=1.12-.22*loose+.45*clump.z+.41*(id.y-.5);
    float cover=(1.0-smoothstep(end-.045,end,u))*(1.0-smoothstep(.87,1.11,y+.16*id.x+.09*clump.z));
    cover*=1.0-smoothstep(1.04,1.29,x+.14*id.y);
    float tilt=wind.y+.25*sin(a+y*3.0)+.24*p.x/sqrt(.016+sq(p.x))+clump.y*.57+grain.x*.23;
    float light=.15+3.4*bell((p.x-.45*y+.13+tilt*.42)*4.3);
    light+=1.85*bell((y+.24+.27*p.x+tilt*.22)*7.0)+.97*bell((y-.68+tilt*.36)*6.0);
    // Paired rows of tiny hooked branches along each barb.
    float node=(x+.12*y)*74.0-abs(h)*1.75+id.y+grain.z*1.35;
    float rib=.5+.5*cos(turn*node)*exp(-sq(134.0*px));
    float tuft=loose*(.66+.36*id.x);
    float fluff=.07*grain.x+.085*cos(turn*node)*exp(-sq(140.0*px));
    float web=1.0-smoothstep(.39-.35*tuft,.50-.26*tuft,abs(h)+fluff*tuft);
    // Occlusion across a rounded barb and a narrow longitudinal reflection.
    float glint=bell((tilt+.45*grain.y+id.z-.66)*9.0);
    vec3 dye=pigment(p+.016*grain.xy,tilt,id.x+grain.z-.5);
    vec3 vane=dye*(.21+1.42*id.z)*light*(.28+rib*.88+glint*2.8*sq(rib));
    vane*=.28+.72*bell(h*3.4);
    vane+=sqrt(dye)*vec3(.73,.63,.39)*bell((h+.074)*14.0)*(.13+glint*1.8)*(.45+rib);
    float shaft=.038*smoothstep(.25,1.7,-y);
    float v=p.x/max(shaft,.0001);
    vane*=1.0-.79*bell((v-1.1)*1.22);
    vec3 c=mix(bg*(1.0-.52*cover),vane,web*cover);
    // Cool reflection along the exposed side of the vane.
    c+=vec3(.055,.19,.14)*web*cover*glint*loose*(.26+rib);
    vec3 quill=vec3(.39,.236,.095)*(.06+bell((v+.38)*1.8)+.3*bell((v-.73)*7.0));
    quill*=.79+.14*cos(24.0*v+grain.x)+.14*grain.y;
    quill+=vec3(.48,.37,.21)*bell((v+.55+.12*wind.y)*13.0)*(.6+grain.z);
    c=mix(c,quill,(1.0-smoothstep(shaft,shaft+.001,abs(p.x)))*smoothstep(.0,.003,shaft));
    #if DEBUG_MODE == 5
    return wind+.5;
    #endif
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    const int N=6;
    float px=2.0/iResolution.y;
    vec2 center=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float t=fract(iTime/3.0);
    vec3 bg=understory(center,t*turn);
    float blur=.011*smoothstep(.62,1.63,length(center-vec2(.14,0)));
    // Peripheral focus rolloff, with a fixed sampling pattern to keep the loop stable.
    for(int j=0;j<N;j++)for(int i=0;i<N;i++){
        vec2 grid=(vec2(i,j)+.5)/float(N)-.5;
        vec2 lens=vec2(grid.x+.16*grid.y,grid.y-.16*grid.x);
        vec2 uv=center+grid*px+blur*lens*(1.6-1.7*dot(lens,lens));
        sum+=tonemapAgX(photo(uv,t,px,bg));
    }
    fragColor=vec4(linearToSrgb(sum/float(N*N))+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
