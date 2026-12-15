#version 300 es
// vec4 foliageContactStep(vec4 prevState, vec2 pushDisp, float pushWeight, float contactMask, float dt, float omega, float weightDecay, float maxDisp, float maxSpeed) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-225-foliageContactStep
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

// ---- shader-skills library: foliage ----
// Pack 2D velocity in [-maxSpeed, maxSpeed] into a float32-exact integer (0.0 encodes zero velocity). Uses 2x11-bit quantization so cleared vec4(0.0) texels decode directly to (0.0, 0.0).
float foliagePackVelocity(vec2 vel, float maxSpeed) {
    float s = max(maxSpeed, 1e-4);
    vec2 n = clamp(vel / s, -1.0, 1.0) * 0.5 + 0.5;
    ivec2 q = ivec2(clamp(floor(n * 2046.0 + 0.5), 0.0, 2046.0));
    return float((q.x - 1023) * 2048 + (q.y - 1023));
}
// Unpack a 2D velocity encoded by foliagePackVelocity.
vec2 foliageUnpackVelocity(float packed, float maxSpeed) {
    float s = max(maxSpeed, 1e-4);
    float shifted = clamp(floor(packed + 0.5) + 2096127.0, 0.0, 4192254.0);
    float qx = floor(shifted / 2048.0);
    float qy = shifted - qx * 2048.0;
    vec2 n = vec2(qx, qy) / 2046.0;
    return (n * 2.0 - 1.0) * s;
}
// Advance one fixed timestep of the grass contact field using exact analytical critically damped recovery. prevState stores (disp.x, disp.z, contactWeight, packedVel). Returns updated vec4 state.
vec4 foliageContactStep(vec4 prevState, vec2 pushDisp, float pushWeight, float contactMask,
                        float dt, float omega, float weightDecay, float maxDisp, float maxSpeed) {
    float m = clamp(contactMask, 0.0, 1.0);
    float safeDt = max(dt, 0.0);
    float w = max(omega, 0.0);
    vec2 disp = prevState.rg;
    vec2 vel = foliageUnpackVelocity(prevState.a, maxSpeed);
    float weight = clamp(prevState.b, 0.0, 1.0);

    float e = exp(-w * safeDt);
    vec2 j = vel + w * disp;
    disp = e * (disp + j * safeDt);
    vel = e * (vel - j * w * safeDt);
    weight *= exp(-max(weightDecay, 0.0) * safeDt);

    if (m > 0.0) {
        vec2 targetDisp = pushDisp;
        float tLen = length(targetDisp);
        if (tLen > maxDisp && tLen > 1e-6) targetDisp *= maxDisp / tLen;
        vec2 delta = targetDisp - disp;
        disp = mix(disp, targetDisp, clamp(m * 0.85, 0.0, 1.0));
        vec2 impulseVel = delta / max(safeDt, 1e-3) * 0.22;
        vel = mix(vel, impulseVel, clamp(m * 0.45, 0.0, 1.0));
        weight = max(weight, clamp(pushWeight, 0.0, 1.0));
    }

    float dLen = length(disp);
    if (dLen > maxDisp && dLen > 1e-6) disp *= maxDisp / dLen;
    float vLen = length(vel);
    if (vLen > maxSpeed && vLen > 1e-6) vel *= maxSpeed / vLen;
    return vec4(disp, clamp(weight, 0.0, 1.0), foliagePackVelocity(vel, maxSpeed));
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

// ---- shader ----
// Red rover | a soft track through haircap moss
// @render time=0.57
const float RATE=2.0943951;
vec2 trail(float t){return vec2(.94,.43)*vec2(cos(t*RATE),sin(t*RATE));}
vec2 side(vec2 v){return vec2(v.y,-v.x);}
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}
vec3 contact(vec2 r,float t){
    vec4 s=vec4(0.),prev=s;
    // Replay a complete lap at fixed dt, then interpolate only display channels.
    float tick=t*12.;
    for(int k=36;k>=0;k--){
        float a=mod(floor(tick)+1.-float(k),36.)/12.;
        vec2 d=r-trail(a);
        float m=cover(length(d)-.29,.13);
        vec2 dir=normalize(trail(a+.01)-trail(a-.01));
        prev=s;
        s=foliageContactStep(s,.11*dir+.35*d,m,m,1./12.,4.5,1.68,.16,1.6);
    }
    return mix(prev.xyz,s.xyz,fract(tick));
}
const vec2 SUN=vec2(-.8,.6);
// A cushion of spiral rosettes. Soft depth weighting lets overlapping
// leaves trade places without switching the winning fragment abruptly.
vec3 moss(vec2 p,float t,float blur){
    float pitch=.103;
    float cluster=valueNoise(p*3.1);
    float fine=valueNoise(p*180.);
    vec3 c=vec3(.008,.012,.007);
    float sum=1.;
    for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
        vec2 id=floor(p/pitch)+vec2(i,j);
        vec3 rnd=hash32(id);
        vec2 r=(id+.14+.72*rnd.xy)*pitch;
        vec2 q=p-r;
        if(length(q)>.213)continue;
        vec3 s=contact(r,t);
        float vigor=.68+.43*rnd.z;
        for(int b=0;b<15;b++){
            vec3 h=hash32(id+float(b)*vec2(17.,51.));
            float layer=float(b)/15.;
            float a=rnd.x*6.28+float(b)*2.4+.45*h.x;
            vec2 axis=vec2(cos(a),sin(a));
            vec2 v=axis*(.114-.075*layer+.024*h.y)*vigor*(1.-s.z*.64)+s.xy*.73;
            float len=max(.001,length(v));
            vec2 u=vec2(dot(q,side(v)),dot(q,v))/len;
            float y=clamp(u.y/len,0.,1.);
            u.x+=len*1.12*(h.z-.5)*y*(1.-y);
            float w=(.009+.008*h.x)*vigor*(.39+.69*sin(y*3.48)-.15*y);
            float d=length(vec2(u.x,u.y-len*y))-w;
            if(d>2.*blur)continue;
            float x=clamp(u.x/max(.002,w),-1.,1.);
            float z=(.35*layer+.26*y+.37*rnd.z+.12*h.z-.22*s.z);
            float alpha=exp2(19.*z-7.-6.*max(d,0.)/blur)*cover(d-1.5*blur,.5*blur);
            float light=dot(axis,SUN);
            float roll=dot(side(axis),SUN);
            float fold=.64+.31*light+.47*roll*x;
            float edge=smoothstep(.65,1.,abs(x));
            vec3 leaf=mix(vec3(.012,.093,.076),vec3(.28,.47,.071),
                         smoothstep(.34,1.23,.39*h.y+.46*cluster+.35*y+.13*layer));
            leaf*=.14+max(0.,fold)+.28*edge+.4*cover(abs(x)-.07,.13);
            leaf+=vec3(.38,.57,.32)*pow(max(0.,light),6.)*y*y;
            leaf*= (.045+1.12*y*y*y)*(.37+.79*rnd.z)*(.82+.32*fine)*(1.-s.z*.96);
            // A pinned bead rides the blade, including its spring displacement.
            if(h.z>.956 && layer>.3){
                float radius=.0075+.004*h.y;
                vec2 bead=vec2(u.x,u.y-.71*len)/radius;
                float dist=length(bead);
                vec2 key=vec2(dot(SUN,side(v)),dot(SUN,v))/len;
                leaf*=1.-.69*cover(length(bead+.39*key)-1.,blur/radius);
                vec3 water=leaf*(.38+3.2*cover(length(bead+.49*key)-.41,.44));
                water+=vec3(.13,.24,.28)*smoothstep(.52,1.,dist);
                water+=vec3(3.)*cover(length(bead-.38*key)-.24,blur/radius);
                leaf=mix(leaf,water,cover(dist-.95,blur/radius));
            }
            c+=alpha*leaf;
            sum+=alpha;
        }
    }
    c/=sum;
    vec2 dp=p-trail(t);
    float shade=cover(length(dp+SUN*.108)-.348,.13);
    float sun=smoothstep(.42,.94,valueNoise(p*2.2+1.)+.12*cluster);
    c*=vec3(.16,.32,.42)+vec3(1.23,1.02,.55)*sun*(1.-shade);
    c*=.06+.94*smoothstep(.25,.48,length(dp));
    return c;
}
// Reflected opening between overhanging leaves, sky fill and amber rim.
vec3 cuticle(vec3 base,vec3 n,vec2 l,float wear){
    vec3 r=reflect(vec3(0.,0.,-1.),n);
    vec2 uv=vec2(dot(r.xy,side(l)),dot(r.xy,l));
    float window=cover(length((uv-vec2(.0,.71))*vec2(.66,1.7))-.36,.09)
                 *smoothstep(-.2,.34,r.z);
    float trees=valueNoise(uv*6.+r.z)+.4*valueNoise(uv*14.);
    float fres=.043+.7*pow(1.-clamp(n.z,0.,1.),4.);
    float diff=max(0.,dot(n,vec3(l*.83,.55)));
    vec3 sky=vec3(.54,.79,1.)*(.3+2.*smoothstep(.25,.8,trees))*smoothstep(.01,.65,uv.y+.34);
    sky+=vec3(6.,6.,5.)*window*(.22+.78*smoothstep(.4,.88,trees));
    sky+=vec3(19.,14.,8.)*pow(max(0.,dot(r,vec3(l*.8,.6))),96.);
    sky+=vec3(2.,2.6,1.2)*smoothstep(.69,.95,trees)*max(0.,-r.z);
    return base*(vec3(.19,.22,.27)+vec3(1.55,1.23,.91)*diff)+sky*fres*wear;
}
vec3 limb(vec3 c,vec2 q,vec2 a,vec2 b,float radius,vec2 l){
    vec2 v=b-a;
    float f=clamp(dot(q-a,v)/max(1e-8,dot(v,v)),0.,1.);
    vec2 off=q-a-v*f;
    float d=length(off)-radius*(1.-.36*f);
    c*=1.-.68*cover(length(off+.029*l)-radius,.033);
    float ridge=dot(off,l)/radius;
    float shine=cover(abs(ridge-.43)-.08,.22)*(.5+.5*sin(3.14*f));
    shine+=.29*cover(abs(f-.86)-.048,.04);
    shine+=.24*cover(abs(f-.17)-.036,.033);
    return mix(c,vec3(.022,.011,.006)+vec3(.31,.225,.14)*shine,cover(d,.008));
}
vec3 beetle(vec3 c,vec2 p,float t,vec2 light){
    vec2 q=vec2(abs(p.x),p.y);
    vec2 l=light*vec2(sign(p.x),1.);
    float gait=t*RATE*14.;
    for(int i=-1;i<=1;i++){
        float f=float(i);
        // Alternate tripods. Keep the foot planted in world space during
        // stance and ease it to the next foothold during the return.
        float period=3./14.;
        float phase=fract(t/period+.5*abs(f)+.5*step(p.x,0.));
        float center=t+(.25-phase)*period;
        vec2 home=vec2(1.21-.27*f*f,.05+f*.94);
        vec2 foot=vec2(0.);
        for(int k=0;k<2;k++){
            float a=center+float(k)*period;
            vec2 forward=normalize(trail(a+.01)-trail(a-.01));
            vec2 world=trail(a)+.319*(side(forward)*sign(p.x)*home.x+forward*home.y);
            vec2 now=normalize(trail(t+.01)-trail(t-.01));
            vec2 local=(world-trail(t))*mat2(side(now),now)/.319;
            foot+=vec2(abs(local.x),local.y)*(k==0?cover(phase-.75,.25):smoothstep(.5,1.,phase));
        }
        float swing=foot.y-home.y;
        vec2 a=vec2(.57,.15+f*.54),b=vec2(1.06-.21*f*f,.19+f*.67+.42*swing);
        vec2 e=foot;
        c=limb(c,q,a,b,.091,l);
        c=limb(c,q,b,e,.055,l);
        vec2 toe=e+vec2(.092,.11*f-.04);
        c=limb(c,q,e,toe,.033,l);
        c=limb(c,q,toe,toe+vec2(.038,.057),.016,l);
        c=limb(c,q,toe,toe+vec2(.068,.01),.014,l);
    }
    vec2 tip=vec2(.52+.068*cos(gait*.5+sign(p.x)),1.47+.036*sin(gait));
    c=limb(c,q,vec2(.18,1.06),vec2(.335,1.36),.021,l);
    c=limb(c,q,vec2(.335,1.36),tip,.016,l);
    c=limb(c,q,tip,tip+vec2(.07,.025),.034,l);
    vec2 head=(p-vec2(0.,.987))/vec2(.36,.298);
    if(length(head)<1.02){
        vec3 n=vec3(head,sqrt(max(0.,1.-dot(head,head))));
        vec3 base=mix(vec3(.009),vec3(.89,.71,.4),cover(length(q-vec2(.145,1.173))-.056,.01));
        c=mix(c,cuticle(base,n,light,.72),cover(length(head)-1.,.015));
    }
    vec2 eye=(q-vec2(.316,1.093))/vec2(.085,.114);
    if(length(eye)<1.1)c=mix(c,cuticle(vec3(.006),vec3(eye,sqrt(max(0.,1.-dot(eye,eye)))),l,1.),cover(length(eye)-1.,.08));
    vec2 collar=(p-vec2(0.,.65))/vec2(.682,.48);
    collar.x*=1.+.17*collar.y;
    if(length(collar)<1.03){
        float ivory=min(length((q-vec2(.46,.95))*vec2(1.,1.23))-.227,
                        length((q-vec2(.28,1.1))*vec2(.7,1.4))-.085);
        vec3 base=mix(vec3(.006,.005,.004),vec3(.97,.807,.49),cover(ivory,.012));
        vec3 n=vec3(collar,sqrt(max(0.,1.-dot(collar,collar))));
        vec3 plate=cuticle(base,n,light,.48)*(.74+.35*valueNoise(q*93.));
        c=mix(c,plate,cover(length(collar)-1.,.014));
    }
    vec2 u=(p+vec2(0.,.194))/vec2(.92,1.022);
    u.x*=1.+.055*u.y;
    float rad=length(u);
    c*=.38+.62*smoothstep(.99,1.075,rad);
    if(rad>1.02)return c;
    float z=sqrt(max(0.,1.-dot(u,u)));
    float seam=abs(u.x);
    vec3 grain=valueNoiseD(p*74.);
    float pore=valueNoise(p*124.);
    vec3 n=vec3(u,z);
    n.x-=sign(u.x)*.14*cover(seam-.018,.022);
    n.xy+=.004*grain.yz;
    n=normalize(n);
    vec2 m=vec2(seam,u.y);
    float spot=min(length((m-vec2(.442,.368))*vec2(.96,1.))-.176,
                   length((m-vec2(.735,-.092))*vec2(1.25,.99))-.164);
    spot=min(spot,length((m-vec2(.338,-.505))*vec2(1.,1.16))-.185);
    spot=min(spot,length((m-vec2(0.,.757))*vec2(1.,1.31))-.203);
    spot+=.027*(valueNoise(p*14.)-.5)+.009*(grain.x-.5);
    float stripe=cover(seam-.008,.007);
    vec3 base=mix(vec3(.27,.005,.001),vec3(.96,.048,.002),.34+.53*z+.13*valueNoise(p*6.));
    base+=vec3(.52,.22,.04)*cover(abs(rad-.953)-.023,.039);
    base=mix(base,vec3(.008,.005,.004),max(stripe,cover(spot,.009)));
    base*=.84+.22*grain.x+.11*pore;
    vec3 wing=cuticle(base,n,light,.76+.25*pore);
    wing*=1.-.73*stripe;
    wing*=1.-.72*smoothstep(.969,1.,rad);
    return mix(c,wing,cover(rad-1.,.007));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float t=mod(iTime,3.);
    vec2 dir=normalize(trail(t+.01)-trail(t-.01));
    mat2 basis=mat2(side(dir),dir);
    vec2 p=uv*.725+trail(t)*vec2(.54,.66);
    vec2 q=(p-trail(t))*basis/.319;
    // Sample an aperture over the lower moss layer. Keep the carapace sharp.
    float coc=.0014+.010*smoothstep(.37,1.7,length(uv*vec2(.92,1.35)));
    vec3 c=vec3(0.);
    for(int i=0;i<12;i++){
        float a=float(i)*2.4;
        vec2 offset=coc*sqrt(float(i)/12.)*vec2(cos(a),sin(a));
        c+=moss(p+offset,t,.003+coc*.32);
    }
    c/=12.;
    if(length(q)<2.4){
        vec3 detail=vec3(0.);
        for(int j=0;j<4;j++){
            vec2 sub=vec2(float(j%2),float(j/2))-.5;
            detail+=beetle(c,q+sub*basis*(.725/(.319*iResolution.y)),t,SUN*basis);
        }
        c=detail*.25;
    }
    c*=1.-.63*smoothstep(.53,2.12,length(uv));
    fragColor=vec4(linearToSrgb(tonemapAgXPunchy(c*1.76)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
