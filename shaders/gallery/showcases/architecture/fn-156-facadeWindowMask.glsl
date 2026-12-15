#version 300 es
// float facadeWindowMask(vec2 uv, vec2 fill, vec2 footprint) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/architecture/fn-156-facadeWindowMask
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
const float TAU = 6.28318530717959;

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
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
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
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}

// ---- shader-skills library: architecture ----
// Box-filtered rectangular windows centered on integer facade coordinates. fill is the opening fraction per cell in [0,1]; footprint is the pixel's width/height in cell units. At large footprints it converges to fill.x*fill.y.
float facadeWindowMask(vec2 uv, vec2 fill, vec2 footprint) {
    fill = clamp(fill,0.0,1.0);
    vec2 w = max(footprint,vec2(0.0001));
    vec2 a = uv + 0.5*fill + 0.5*w;
    vec2 b = uv + 0.5*fill - 0.5*w;
    vec2 ia = floor(a)*fill + min(fract(a),fill);
    vec2 ib = floor(b)*fill + min(fract(b),fill);
    vec2 coverage = clamp((ia-ib)/w,0.0,1.0);
    return coverage.x*coverage.y;
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
// Last service • single exposure looking through a canyon of flats
// @render time=1.2
const vec3 steel=vec3(.026,.062,.088);
const vec3 amber=vec3(1.,.35,.076);
const float travel=720.; // carriage pitch
const float slope=.114;
float rect(vec2 p,vec2 b,float px){
    vec2 d=abs(p)-b;
    return 1.-smoothstep(-px*.55,px*.55,max(d.x,d.y));
}
float line(float p,float b,float px){
    return 1.-smoothstep(-px*.55,px*.55,abs(p)-b);
}
float glow(vec2 d){return 1./(1.+dot(d,d));}
float repeatX(float x,float pitch){return mod(x+.5*pitch,pitch)-.5*pitch;}

vec3 air(vec2 p){
    float cloud=fbm(p*vec2(.004,.008),5);
    return mix(vec3(.046,.133,.19),vec3(1.55,.58,.19),glow((p-vec2(437.,369.))/vec2(148.,125.)))*(.62+.53*cloud);
}

vec3 block(vec3 back,vec2 p,float left,float width,float roof,float pitch,float haze,float px,float phase){
    float x=p.x-left;
    float corner=width*(left<405.?.69:.28);
    float side=step(corner,x);
    float sun=left<405.?side:1.-side;
    float y=p.y-roof-.095*abs(x-corner);
    if(x<0.||x>width||y>0.){
        // Lift house, aerial and aviation beacon
        vec2 r=vec2(x-width*.52,p.y-roof-width*.04);
        float a=rect(r,vec2(.25*width,pitch),px);
        vec2 service=r-vec2(-width*.14,pitch);
        a=max(a,rect(service,vec2(.064*width,.46*pitch),px));
        a=max(a,rect(r,vec2(.7,3.4*pitch),px));
        a=max(a,rect(r-vec2(.32*width,0.),vec2(.5,1.9*pitch),px));
        if(x>=0.&&x<=width)a=max(a,line(y,1.,px));
        vec3 b=mix(back,mix(steel*.15,air(p),haze),a);
        vec2 lamp=r-vec2(0.,3.4*pitch);
        return b+vec3(1.,.021,.004)*glow(lamp/1.5)*(.09+.7*pow(.5+.5*cos(phase+left),6.));
    }
    float broad=step(.5,hash12(vec2(left,3.)));
    vec2 size=pitch*vec2(mix(.93,.49,sun)*mix(.81,1.25,broad),1.);
    vec2 uv=vec2(x-corner,y)/size+vec2(-.5,.5);
    vec2 id=floor(uv+.5);
    vec2 q=uv-id;
    vec3 h=hash32(id+left);
    vec2 f=mix(vec2(.64,.55),vec2(.85,.7),broad);
    vec2 w=px/size;
    float mask=facadeWindowMask(uv,f,w);
    float trim=facadeWindowMask(uv,f+.105,w);
    float frame=facadeWindowMask(uv*vec2(3.,1.),vec2(.9,1.),w*vec2(3.,1.));
    float stain=valueNoise(p*vec2(.21,.021));
    vec3 wall=steel*(.095+1.1*sun)*(.38+.65*stain);
    wall*=.6+.55*hash12(vec2(id.y,left));
    wall*=1.-.87*trim;
    wall*=.43+.57*smoothstep(-.49,-.29,q.y);
    wall+=(steel+sun*amber*.06)*line(q.y+.419,.019,w.y);
    vec3 room=mix(amber,vec3(.32,.86,.96),step(.58,h.y));
    room*=2.5*pow(h.x,7.)*(.18+.82*smoothstep(-.28,.23,q.y));
    room*=mix(1.,.16,step(h.z-.5,q.x));
    room*=1.-.76*line(q.y-.19,.021,w.y);
    room*=1.-.7*rect(q-vec2(h.y-.5,-.25),vec2(.16,.23),w.y);
    vec3 c=mix(wall,(room+steel*(.035+.16*sun*h.y))*frame,mask);
    c+=room*.08*trim;
    // Air conditioners with a raised lip, fan and a cast shadow.
    if(h.z>.61&&pitch>15.){
        vec2 d=q-vec2(.245,-.29);
        c*=1.-.78*rect(d+vec2(.04,.08),vec2(.21,.13),w.y);
        vec3 casing=steel*(.58+sun+.9*line(d.y-.084,.015,w.y));
        casing*=1.-.85*line(length(d-vec2(.052,0.)),.081,w.y);
        c=mix(c,casing,rect(d,vec2(.164,.104),w.y));
    }
    float riser=repeatX(uv.x+.5,4.);
    c*=1.-.77*line(riser+.048,.071,w.x);
    c=mix(c,steel*(.18+1.4*line(riser-.025,.012,w.x)),line(riser,.052,w.x));
    c*=.22+.78*smoothstep(0.,.12,min(x,width-x)/width);
    vec3 mist=air(p);
    return mix(c,mist,haze);
}

// Backlit passengers, poles and suspended grips
vec3 interior(vec2 s,float px){
    vec3 light=vec3(3.8,2.08,.79)*(.36+.64*smoothstep(39.,80.,s.y));
    light+=vec3(3.)*line(s.y-76.,1.2,px);
    light*=1.-.58*line(repeatX(s.x,45.),1.,px);
    vec2 grip=vec2(repeatX(s.x+8.,22.5),s.y-70.);
    light*=1.-.42*max(line(length(grip)-2.4,.71,px),rect(grip-vec2(0.,6.),vec2(.63,4.),px));
    for(int k=0;k<2;k++){
        float row=float(k);
        float j=floor((s.x+row*10.)/24.);
        vec3 h=hash32(vec2(mod(j,30.),row+9.));
        vec2 d=vec2(mod(s.x+row*10.,24.)-12.,s.y-54.-15.*h.x);
        d.y+=step(.65,h.y)*15.;
        d.x+=clamp(d.y,-12.,0.)*(h.z-.5)*.25;
        d.x+=3.*(h.y-.5);
        float head=length(d*vec2(1.,.79))-3.65-h.z;
        float hair=length((d-vec2(.7,2.))*vec2(.93,1.28))-4.6-h.z;
        float nose=length(d-vec2(-3.8,-.75))-1.;
        head=min(head,min(nose,hair));
        if(h.z>.61)head=min(head,length((d-vec2(2.,-3.))*vec2(1.,.56))-3.3);
        float body=length(vec2(d.x*.68,max(0.,d.y+15.)))-6.7;
        float person=min(min(head,body),max(abs(d.x)-2.7,abs(d.y+6.)-4.));
        if(h.y>.4)light=mix(light,steel*(.15+h.z)+amber*.05, (1.-smoothstep(-px,px,person))*(.94+.055*row));
    }
    return light;
}

vec3 rail(vec3 c,vec2 p,float t,float px){
    // Inverse perspective on the vertical track plane
    float scale=1.19-.00043*p.x;
    vec2 u=vec2(p.x/1.19,p.y-175.+slope*p.x)/scale;
    px/=scale;
    float y=u.y;
    float x=repeatX(u.x-travel*t,travel);
    float ax=abs(x);
    float gleam=glow(vec2((p.x-382.)/103.,0.));
    if(y<0.){
        float pier=repeatX(u.x-165.,550.);
        float pierW=32.+max(0.,y+101.)*.66;
        vec3 concrete=steel*(.15+.09*valueNoise(u*vec2(.14,.021))+.42*step(18.,pier));
        c=mix(c,concrete*smoothstep(53.,104.,-y),line(pier,pierW,px));
        vec3 beam=steel*(.11+.27*gleam)*(.47+.53*valueNoise(u*.088));
        beam*=.21+.79*smoothstep(9.,29.,-y);
        float rib=repeatX(u.x,54.);
        beam*=1.-.84*line(rib+3.,4.,px);
        beam+=steel*(.37+gleam)*line(rib-2.,.9,px);
        beam+=steel*.62*line(y+43.,1.,px);
        beam*=1.-.8*line(y+49.,4.,px);
        beam+=steel*line(y+4.,1.,px);
        beam*=.8+.34*valueNoise(u*.56);
        beam+=steel*rect(vec2(repeatX(u.x,9.),y+40.),vec2(.62,.58),px);
        beam+=amber*.17*glow(vec2((pier-34.)/15.,(y+10.)/21.));
        beam*=1.-.74*line(y+32.-1.3*sin(u.x*.06),1.3,px);
        c=mix(c,beam,line(y+26.,26.,px));
    }
    vec3 dark=steel*.07;
    c=mix(c,dark,line(y-9.,9.,px));
    c=mix(c,dark,rect(vec2(ax-354.,y-54.),vec2(7.,40.),px));
    float a=repeatX(x+90.,180.);
    vec2 ac=vec2(a,y-107.);
    vec3 vent=steel*(.33+gleam+line(ac.y-5.,1.,px));
    vent*=1.-.7*line(repeatX(ac.x,4.),1.,px);
    c=mix(c,vent,rect(ac,vec2(47.,6.),px));
    float z=clamp((y-91.)/14.,0.,1.);
    vec3 paint=vec3(.46,.025,.009)*(.19+gleam*.78+.17*sin(u.x*.043));
    paint+=vec3(.85,.13,.026)*glow(vec2((p.x-745.)/50.,(y-38.)/49.));
    paint+=steel*(.19+1.5*gleam)*line(y-26.,6.,px);
    paint+=vec3(.48,.38,.24)*line(y-39.,1.25,px);
    paint+=steel*(.55+gleam)*line(y-87.,.82,px);
    paint=mix(paint,steel*(.16+z*z*2.6+gleam),smoothstep(90.,92.,y));
    paint+=vec3(.34,.47,.53)*line(y-102.,.93,px);
    paint*=.48+.52*smoothstep(0.,6.,354.-ax);
    // A pair of sliding doors separates each pair of picture windows.
    float door=line(a,32.,px);
    paint=mix(paint,steel*(.39+.62*gleam+.42*sin(y*.065)),door*line(y-54.,37.,px));
    paint*=1.-.94*max(line(abs(a)-31.,1.4,px),line(a,1.1,px))*line(y-54.,37.,px);
    vec2 grid=vec2((x+90.)/60.-.5,(y-62.)/100.);
    vec2 fill=vec2(.82,.38);
    if(abs(a)<33.){
        grid.x=(a-sign(a)*15.)/60.;
        fill.x=.33;
    }
    // Shorter end bay leaves room for the gangway.
    if(ax>300.){
        grid.x=(ax-326.)/60.;
        fill.x=.61;
    }
    vec2 fw=px/vec2(60.,100.);
    float pane=facadeWindowMask(grid,fill,fw);
    float rubber=facadeWindowMask(grid,fill+vec2(.069,.045),fw);
    vec2 edge=(abs(fract(grid+.5)-.5)-.5*fill)*vec2(60.,100.);
    float radius=length(max(edge+4.,0.));
    pane*=1.-smoothstep(4.-px,4.+px,radius);
    rubber*=1.-smoothstep(6.-px,6.+px,radius);
    paint=mix(paint,dark,rubber);
    // Pressed seams, scuffing on the skirt, door kick plates
    paint*=.89+.19*valueNoise(vec2(x*.53,y*.16));
    paint*=1.-.44*line(y-21.,.6,px);
    paint+=steel*.86*line(y-19.8,.38,px);
    paint+=vec3(.53,.18,.033)*rect(vec2(abs(a)-25.,y-34.),vec2(3.,1.),px);
    float reflection=pow(valueNoise(vec2(u.x*.036,3.)),4.);
    paint+=vec3(.31,.56,.72)*reflection*line(y-32.,5.,10.);
    vec3 glass=interior(vec2(x+8.-.021*p.x,y),px);
    glass+=steel*(.3+gleam*2.+valueNoise(vec2(u.x*.105,y*.012)));
    glass*=.31+.77*smoothstep(.0,.085,min(fill.x*.5-abs(grid.x-floor(grid.x+.5)),fill.y*.5-abs(grid.y)));
    glass*=.75+.26*valueNoise(vec2(x*.35,y*.08));
    glass+=vec3(.21,.54,.85)*reflection;
    vec2 mirror=vec2(u.x*.039,y*.051+.001*u.x);
    float reflected=facadeWindowMask(mirror,vec2(.69,.52),vec2(.14,.23));
    glass+=vec3(.2,.4,.53)*reflected*hash12(floor(mirror+.5));
    paint=mix(paint,glass,pane);
    paint+=vec3(.5,.64,.68)*rect(vec2(abs(a)-58.,y-42.),vec2(24.,.55),px);
    paint+=steel*.69*line(ax-348.,.75,px);
    paint*=1.-.77*line(ax-345.,.84,px);
    float body=rect(vec2(x,y-60.),vec2(352.-5.*z*z,45.),px);
    c=mix(c,paint,body);
    c+=amber*.035*line(y-62.,24.,12.)*line(x,347.,12.);
    // Trackside safety rails and cable ducts
    float fence=max(line(y-18.,1.,px),line(y-9.,.74,px));
    fence=max(fence,rect(vec2(repeatX(u.x,55.),y-8.),vec2(1.,12.),px));
    c=mix(c,steel*(.11+.75*line(y-18.8,.52,px)),fence);
    // Lineside sodium lamps, fixed to the front of the girder
    float mast=repeatX(u.x-199.,550.);
    vec2 lamp=vec2(mast,y-31.);
    c=mix(c,steel*.13,rect(lamp+vec2(0.,22.),vec2(1.8,23.),px));
    c=mix(c,steel*.18,rect(lamp,vec2(6.,5.),px));
    c+=amber*(5.*rect(lamp,vec2(4.,2.),px)+2.2*glow(lamp/4.)+.36*glow(lamp/17.));
    return c;
}
vec3 scene(vec2 p,float t,float px){
    float phase=6.2831853*t;
    vec3 c=air(p)*1.52;
    for(int i=0;i<9;i++){
        float a=float(i);
        c=block(c,p,271.+a*50.,53.,279.+171.*hash12(vec2(a,1.)),5.,.69,px,phase);
    }
    c=block(c,p,300.,126.,359.,11.,.33,px,phase);
    c=block(c,p,544.,143.,437.,12.,.23,px,phase);
    c=block(c,p,658.,212.,590.,19.,.065,px,phase);
    c=block(c,p,110.,224.,565.,21.,.043,px,phase);
    c=block(c,p,-62.,228.,640.,36.,.003,px,phase);
    c=block(c,p,812.,288.,614.,32.,.003,px,phase);
    // Hanging wire runs and support hardware
    float dx=p.x-485.;
    float wire=p.y-346.+.099*dx-.00026*dx*dx;
    c=mix(c,steel*.12,.84*line(wire,.65,px));
    c=mix(c,steel*.12,.8*line(wire+8.+.018*dx,.46,px));
    c=mix(c,steel*.12,.7*line(p.y-385.+.106*dx,.58,px));
    vec2 clampPos=vec2(repeatX(dx-65.,308.),wire);
    c=mix(c,steel*.16,rect(clampPos,vec2(4.,1.65),px));
    c=rail(c,p,t,px);
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float px=540./iResolution.y;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(mod(float(i)*.5+.125,1.)+.25*floor(float(i)*.5),fract(float(i)*.75+.375))-.5;
        vec2 p=(fragCoord+offset)*px;
        vec3 light=scene(p,fract(fract(iTime/3.)+(float(i)-1.5)*.00055),px*.62);
        light*=1.45-.77*dot((p-vec2(480.,270.))/660.,(p-vec2(480.,270.))/660.);
        c+=light/(1.+light);
    }
    fragColor=vec4(linearToSrgb(.25*c),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
