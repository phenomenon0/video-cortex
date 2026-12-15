#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// VFX Realistic Study 07: Artillery Dirt Geyser Impact
// Procedural blasted soil crater + 48 ballistic fractured mud/rock clods +
// dense Beer-Lambert under-lit dirt-and-dust geyser plume + airborne dirt grit
// spray + razor-sharp tapered hot shrapnel streaks.
// ============================================================================

const float PI = 3.14159265359;

// --- Fast deterministic hashes & value noise ---
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

// Interleaved gradient noise for clean volumetric jitter
float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    return mix(
        mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
        mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
        u.z
    );
}

const mat2 ROT2 = mat2(0.80, -0.60, 0.60, 0.80);

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 5; i++) {
        v += a * noise2(p);
        p = ROT2 * p * 2.04 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = vec3(
            0.80 * p.x - 0.60 * p.z,
            p.y * 1.02 + 13.7,
            0.60 * p.x + 0.80 * p.z
        ) * 2.03 + vec3(7.3, 19.1, 11.4);
        a *= 0.5;
    }
    return v;
}

// Rotation matrix around arbitrary unit axis
mat3 rotAxis(vec3 ax, float a) {
    float s = sin(a);
    float c = cos(a);
    float oc = 1.0 - c;
    return mat3(
        oc * ax.x * ax.x + c,        oc * ax.x * ax.y - ax.z * s, oc * ax.z * ax.x + ax.y * s,
        oc * ax.x * ax.y + ax.z * s, oc * ax.y * ax.y + c,        oc * ax.y * ax.z - ax.x * s,
        oc * ax.z * ax.x - ax.y * s, oc * ax.y * ax.z + ax.x * s, oc * ax.z * ax.z + c
    );
}

// ============================================================================
// 1. Procedural Blasted Cratered Earth Terrain
// ============================================================================
struct ClodKin {
    vec3 pos;
    float rad;
    vec3 axis;
    float angle;
    float seed;
};

float sdJaggedClod(vec3 p, ClodKin k) {
    if (k.rad < 0.01) return 1e5;
    vec3 q = p - k.pos;
    float bound = length(q) - k.rad * 1.45;
    if (bound > 0.20) return bound;

    q = rotAxis(k.axis, k.angle) * q;
    vec3 s = q / k.rad;

    // Sharp fractured polyhedral earth clod (6 cleavage planes)
    vec3 h = hash31(k.seed);
    vec3 dims = vec3(
        mix(0.70, 1.15, h.x),
        mix(0.55, 0.96, h.y),
        mix(0.68, 1.10, h.z)
    );
    vec3 bq = abs(s) - dims;
    float d = length(max(bq, 0.0)) + min(max(bq.x, max(bq.y, bq.z)), 0.0);

    // Hard angular rock/soil fracture planes
    float c1 = dot(s, normalize(vec3(0.66, 0.54, -0.52))) - 0.66;
    float c2 = dot(s, normalize(vec3(-0.74, 0.40, 0.54))) - 0.62;
    float c3 = dot(s, normalize(vec3(0.18, -0.82, 0.54))) - 0.60;
    float c4 = dot(s, normalize(vec3(-0.42, -0.60, -0.68))) - 0.64;
    float c5 = dot(s, normalize(vec3(0.78, -0.25, 0.57))) - 0.68;
    d = max(d, max(max(c1, c2), max(c3, max(c4, c5))));

    // Craggy, dry crumbly stratified earth displacement
    float n1 = noise3(s * 3.4 + vec3(k.seed)) - 0.5;
    float n2 = abs(noise3(s * 7.8 + vec3(k.seed * 1.7)) * 2.0 - 1.0) - 0.5;
    float n3 = noise3(s * 15.5 + vec3(k.seed * 2.9)) - 0.5;
    float strata = sin(s.y * 13.0 + n1 * 5.0) * 0.045;
    d += n1 * 0.23 + n2 * 0.085 + n3 * 0.032 + strata;

    return d * k.rad * 0.58;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 mapped = clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
    return mapped / (1.0 + 0.035 * mapped);
}

// Retained Hoskins hashes, Jimenez IGN and Narkowicz filmic curve.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-realistic-lib-07-artillery-dirt-geyser-impact
float age, rise, spread, fade, heat, pixel;
vec3 sun;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float ground(vec2 q){
    float r=length(q)+.32*(noise2(q*2.3)-.5);
    float lip=exp(-sq((r-1.17)*3.2));
    return -.54*(1.-smoothstep(.42,1.18,r))+lip*(.14+.29*noise2(q*5.))
      +.23*(noise2(q*.82)-.5)+.114*(noise2(q*4.)-.5)
      +.057*noise2(q*10.)+.032*noise2(q*26.)+.011*noise2(q*65.);
}
vec3 sky(vec3 d){
    vec2 uv=d.xy/-d.z;
    float haze=exp(-abs(uv.y)*4.);
    float cloud=fbm2(uv*vec2(3.,7.)+4.);
    vec3 c=mix(vec3(.037,.071,.134),vec3(.58,.48,.37),haze)*(.18+cloud*.84)*(.6+.64*haze);
    c+=vec3(.64,.48,.31)*exp(-5.*length(uv-vec2(-.51,.18)));
    for(int i=0;i<3;i++){
        float f=float(i);
        float ridge=.022*fbm2(vec2(uv.x*28.,f*5.))+fbm2(vec2(uv.x*(3.+f*2.),3.2+f*4.))*(.21-.05*f)-.055-.018*f;
        c=mix(c,vec3(.185,.194,.203)*(1.-.26*f)*(.81+.39*fbm2(uv*vec2(39.,18.)+f)),1.-smoothstep(ridge-.003,ridge+.002,uv.y));
    }
    return c;
}
// Expanding coordinates follow entrained air. Each finger has its own lean and reach.
float jet(vec3 q,vec2 slope,float reach,float width){
    float h=max(q.y,0.);
    vec2 off=q.xz-slope*h;
    return 1.-length(vec3(off/(width*(.65+.18*h)),max(0.,h-reach)/(.58*width)));
}
float dust(vec3 p){
    vec3 q=p/vec3(spread,rise,spread);
    float late=smoothstep(.58,2.63,age);
    q.x-=.098*age*age;
    q.y+=late*.42*smoothstep(.28,2.,q.y);
    q.xz/=1.+late*.12;
    float r=length(q.xz);
    float boundary=(1.-smoothstep(3.16,4.57,r))*(1.-smoothstep(4.58,5.23,q.y))*(1.-smoothstep(2.76,3.72,abs(p.z)/spread));
    if(q.y>5.25||q.y<-.48||r>4.7)return 0.;
    vec3 a=q*1.45-vec3(0.,age*.68,0.);
    vec3 w=vec3(noise3(a),noise3(a+17.),noise3(a+31.))-.5;
    q+=(.58+.55*late)*w;
    q+=.22*(vec3(noise3(a*3.8),noise3(a*3.8+17.),noise3(a*3.8+31.))-.5);
    q.xz/=(1.+late*.14);
    float body=max(jet(q,vec2(.16,-.08),3.73,.65),jet(q,vec2(-.26,.08),2.87,.66));
    body=max(body,jet(q,vec2(-.89,-.21),2.51,.35));
    body=max(body,jet(q,vec2(1.14,.18),1.95,.39));
    body=max(body,jet(q,vec2(.41,.52),1.86,.51));
    body=max(body,jet(q,vec2(-1.81,.32),1.23,.24));
    float skirt=1.-length(vec2((length(q.xz)-1.22)/1.24,(q.y-.18)/.45));
    body=max(body,jet(q,vec2(-.58,.24),2.83,.18));
    body=max(body,jet(q,vec2(.46,.06),3.03,.2));
    body=max(body,jet(q,vec2(-1.49,-.18),1.65,.14));
    float veil=1.-length(vec3(q.x*.49,(q.y-1.69)*.51,q.z*.78));
    float field=max(max(body,skirt*.79),veil-.31+.33*late);
    if(field<-.65)return 0.;
    float n=fbm3(q*5.4+w*.81-vec3(0,age,0));
    return boundary*fade*9.*smoothstep(-.12,.49,field+(n-.52)*2.37)*(1.-smoothstep(4.7,5.25,q.y));
}
vec3 fire=vec3(1.,.218,.027);
vec3 lightDust(vec3 p,float density){
    float optical=.19*dust(p+sun*.105)+.35*dust(p+sun*.34)+.72*dust(p+sun*.82)+.87*dust(p+sun*1.62);
    vec3 light=vec3(.028,.029,.034)+vec3(.52,.34,.193)*exp(-optical*.86);
    light+=fire*heat*exp(-1.07*dot(p-vec3(0,.31,0),p-vec3(0,.31,0)))*(.27+2.7*noise3(p*4.-age));
    return light*(1.-.49*sat(density*.15));
}
vec3 earth(vec3 p,vec3 n,float grain){
    float occlusion=1.;
    for(int i=1;i<=7;i++){
        float t=.024*float(i*i);
        vec3 s=p+sun*t;
        occlusion=min(occlusion,sat((s.y-ground(s.xz)+.012)*5./t));
    }
    float sh=exp(-.65*dust(p+sun*.67)-dust(p+sun*1.71));
    vec3 bounce=fire*heat/(.36+dot(p,p))*sat(dot(n,normalize(vec3(0,.62,0)-p))+.12);
    return vec3(.15,.104,.069)*(.35+grain)*(vec3(.16,.22,.32)*(.5+.5*n.y)+
       vec3(1.24,1.04,.84)*sat(dot(n,sun))*occlusion*sh+bounce);
}
vec3 landscape(vec3 ro,vec3 rd,inout float end){
    vec3 bg=sky(rd);
    if(rd.y>=-.025)return bg;
    float t=(ro.y-.66)/-rd.y;
    for(int i=0;i<185;i++){
        vec3 p=ro+t*rd;
        float h=p.y-ground(p.xz);
        if(h<.002){
            end=t;
            vec2 e=vec2(.005,0.);
            vec3 n=normalize(vec3(ground(p.xz-e)-ground(p.xz+e),.01,ground(p.xz-e.yx)-ground(p.xz+e.yx)));
            n=normalize(n+.48*(vec3(noise2(p.xz*102.),noise2(p.xz*78.),noise2(p.xz*91.))-.5));
            return mix(earth(p,n,fbm2(p.xz*33.)),bg,smoothstep(6.7,17.,t));
        }
        t+=.43*h;
        if(t>25.)break;
    }
    return bg;
}
void debris(vec3 ro,vec3 rd,inout float end,inout vec3 col){
    for(int i=0;i<48;i++){
        float id=float(i);
        vec3 v=hash31(id*3.24+3.),b=hash31(id*7.93+1.);
        float t=max(0.,age-.09*b.y);
        vec3 speed=vec3((fract(v.x+id*.28)-.5)*7.21,3.2+v.y*5.1,.22+2.65*(v.z-.41))*(1.+.04*uOpen);
        vec3 center=speed*t+vec3(0,-.19-4.9*t*t,0);
        float radius=(i<16?.042+.069*b.x:.021+.031*b.x);
        vec3 delta=center-ro;
        float m=dot(rd,delta);
        if(length(delta-m*rd)>radius*1.56||m>end+radius*1.56||center.y<-.35)continue;
        ClodKin k=ClodKin(center,radius,normalize(b+.01),id+t*(v.z*13.-6.),id+.93);
        float s=m-radius*1.56;
        for(int j=0;j<35;j++){
            vec3 p=ro+rd*s;
            float d=sdJaggedClod(p,k);
            if(d<.0015){
                vec2 e=vec2(.003,0);
                vec3 n=normalize(vec3(sdJaggedClod(p+e.xyy,k)-sdJaggedClod(p-e.xyy,k),sdJaggedClod(p+e.yxy,k)-sdJaggedClod(p-e.yxy,k),sdJaggedClod(p+e.yyx,k)-sdJaggedClod(p-e.yyx,k))+1.e-7);
                if(s<end){end=s;col=earth(p,n,noise3(rotAxis(k.axis,k.angle)*(p-center)*61.));}
                break;
            }
            s+=d*.78;
            if(s>m+1.56*radius)break;
        }
    }
}
// Inverse projection onto expanding sheets of ballistic fines.
float fines(vec3 ro,vec3 rd){
    float g=0.;
    for(int i=0;i<3;i++){
        float f=float(i),t=max(.01,age-.027*f);
        vec2 p=(ro+rd*((t*(.3+.78*f)-ro.z)/rd.z)).xy;
        vec2 v=(p+vec2(0,.09+4.9*t*t))/t;
        vec2 cell=v*(6.+f*3.);
        vec3 h=hash33(vec3(floor(cell),f));
        float limit=length(v*vec2(.133,.112));
        float clusters=fbm2(floor(cell)*.086+f*34.);
        float group=smoothstep(.28,.68,clusters)*step(h.z*.61,clusters);
        float weight=smoothstep(.2,2.,v.y)*(1.-smoothstep(.83,1.14,limit))*smoothstep(.08,.44,p.y);
        float rad=min(.215,(.014+.124*sq(h.x))/(.55+t));
        float aa=min(.259-rad,pixel*(6.+f*3.)/t);
        g+=group*weight*(1.-smoothstep(rad-aa,rad+aa,length(fract(cell)-.26-.48*h.yz)))*min(1.,rad/max(.001,aa));
    }
    return sat(g);
}
void main(){
    age=mod(mod(uTime,3.)+2.45,3.);
    rise=.11+.91*(1.-exp(-4.4*age))+.056*age;
    spread=(.15+.89*(1.-exp(-3.2*age))+.083*age)*(1.+.08*uOpen);
    fade=smoothstep(0.,.062,age)*(1.-smoothstep(1.,2.84,age));
    heat=uLightMode==1?0.:smoothstep(0.,.05,age)*13.*exp(-3.1*age)*(1.-smoothstep(1.42,2.3,age));
    sun=normalize(uLightMode==2?vec3(.95,.23,.14):uLightMode==3?vec3(-.21,.33,-1.):vec3(-.86,.56,-.34));
    vec3 ro=vec3(0,1.58,8.5),target=vec3(0,2.12,0);
    float fl=1.3;
    if(uCamMode==1){ro.x=-2.;target=vec3(-.88,1.76,0);fl=2.67;}
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    pixel=8.5/(fl*uResolution.y);
    vec3 fw=normalize(target-ro),rt=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*fl+rt*uv.x+cross(rt,fw)*uv.y);
    float end=40.;
    vec3 bg=landscape(ro,rd,end);
    debris(ro,rd,end,bg);
    float dt=7.6*spread/148.,s=(-ro.z+3.8*spread)/rd.z+dt*(.484+.032*ign(gl_FragCoord.xy));
    vec3 col=vec3(0);
    float tr=1.;
    for(int i=0;i<182;i++){
        if(s>=end||tr<.015)break;
        vec3 p=ro+rd*s;
        float den=dust(p);
        if(den>.001){
            float a=1.-exp(-den*dt);
            col+=tr*a*lightDust(p,den);
            tr*=1.-a;
        }
        s+=dt;
    }
    col+=tr*bg;
    col=mix(col,vec3(.013,.01,.009),fines(ro,rd)*(.45+.5*tr));
    col+=fire*.088*heat*exp(-1.42*sq(length(cross(ro-vec3(0,.37,0),rd))));
    // Hot fragments cool during flight. Integrate a short shutter interval.
    if(age<1.12 && uLightMode!=1){
        for(int i=0;i<37;i++){
            vec3 h=hash31(float(i)*41.17+2.71);
            vec3 v=vec3((h.x-.5)*13.,1.6+h.y*7.,h.z*3.);
            float t=max(0.,age-.12*h.y);
            vec3 head=v*t-vec3(0,4.9*t*t,0);
            vec3 tail=head-(.009+.022*h.z)*(v-vec3(0,9.8*t,0));
            vec3 u=cross(head-ro,rd),l=cross(tail-head,rd);
            float k=sat(-dot(u,l)/max(1.e-7,dot(l,l)));
            float d=length(u+k*l);
            if(dot(head-ro,rd)<end)
              col+=vec3(1.,.31,.05)*(exp(-sq(d/(.003+.004*h.z)))*3.+.24*exp(-sq(d/.019)))*(1.-k*.91)
              *smoothstep(.02,.21,head.y)*(1.-smoothstep(.42,1.12,age))*(.14+.86*tr)*(.28+.95*h.z);
        }
    }
    col=pow(acesToneMap(col+.003),vec3(.45455));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}
