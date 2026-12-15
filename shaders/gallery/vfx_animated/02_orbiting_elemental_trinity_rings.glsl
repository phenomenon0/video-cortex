#version 300 es
// Orbiting elemental trinity rings | original methods and look credits
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_animated-lib-02-orbiting-elemental-trinity-rings
// Quadratic blend and tetrahedral normal after Inigo Quilez. ACES fit by K. Narkowicz.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Exact 3.0s seamless loop state
float gPhase;
float gLoop;

// Ring transforms (world -> ring-local) and centers
mat3 gR1, gR2, gR3;
vec3 gC1, gC2, gC3;
vec3 gCrysPos;
mat2 gCrysRot;

// --- Utility math ---
mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

mat3 rotX(float a) {
    float c = cos(a), s = sin(a);
    return mat3(1.0, 0.0, 0.0,
                0.0,   c,   s,
                0.0,  -s,   c);
}

mat3 rotZ(float a) {
    float c = cos(a), s = sin(a);
    return mat3(  c,   s, 0.0,
                 -s,   c, 0.0,
                0.0, 0.0, 1.0);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdBox2(vec2 p, vec2 b, float r) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Fast 3D Gyroid & Domain-Warped Curl-fBM (zero seams, fast on SwiftShader)
float gyroid(vec3 p) {
    return dot(sin(p), cos(p.yzx));
}

float fbmCurl(vec3 p) {
    // Domain warp for roaring turbulent curling motion
    vec3 w = vec3(
        gyroid(p),
        gyroid(p + vec3(1.7, 3.1, 2.3)),
        gyroid(p - vec3(2.4, 1.3, 3.7))
    );
    p += 0.45 * w;

    float v = 0.0;
    float a = 0.54;
    const mat3 mRot = mat3(
         0.80,  0.48,  0.36,
        -0.60,  0.64,  0.48,
         0.00, -0.60,  0.80
    );
    for (int i = 0; i < 3; i++) {
        v += a * gyroid(p);
        p = mRot * p * 2.05 + vec3(1.3, 2.7, 0.9);
        a *= 0.48;
    }
    return v;
}

// Double-terminated faceted hexagonal crystal core
float sdCrystal(vec3 p) {
    vec3 q = p - gCrysPos;
    q.y*=1.23;
    q.xz = gCrysRot * q.xz;

    float ay = abs(q.y);

    const vec2 h1 = vec2(1.0, 0.0);
    const vec2 h2 = vec2(0.5, 0.8660254);
    const vec2 h3 = vec2(-0.5, 0.8660254);

    float hexR = max(abs(dot(q.xz, h1)), max(abs(dot(q.xz, h2)), abs(dot(q.xz, h3))));
    vec2 qRot = vec2(q.x * 0.8660254 - q.z * 0.5, q.x * 0.5 + q.z * 0.8660254);
    float hexR2 = max(abs(dot(qRot, h1)), max(abs(dot(qRot, h2)), abs(dot(qRot, h3))));

    float dPrism = hexR - 0.255;
    float dPyr   = (hexR * 0.76822 + (ay - 0.255) * 0.64018) - 0.255 * 0.76822;
    float dCrown = (hexR2 * 0.83205 + (ay - 0.205) * 0.55470) - 0.266 * 0.83205;
    float dBelt  = hexR2 - 0.266;

    float d = smax(dPrism, dPyr, 0.003);
    d = smax(d, dCrown, 0.0025);
    d = smax(d, dBelt, 0.0025);
    return d*.81;
}

const vec3 blue=vec3(.022,.38,1.), coal=vec3(1.,.13,.009), jade=vec3(.018,1.,.45);
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float px;
vec3 light;
void rig(){
    gPhase=fract(uTime/3.);
    gLoop=TAU*gPhase;
    gCrysRot=rot2(gLoop+.26);
    gCrysPos=vec3(0,.043*sin(gLoop),0);
    gC1=vec3(0,1.175+.024*sin(gLoop),0);
    gC2=vec3(0,.02*cos(gLoop),0);
    gC3=vec3(0,-1.09+.026*cos(gLoop),0);
    gR1=rotX(.292+.027*cos(gLoop))*rotZ(-.086+.035*sin(gLoop));
    gR2=rotX(-.185+.021*cos(gLoop))*rotZ(-.282+.072*cos(gLoop));
    gR3=rotX(-.13+.023*sin(gLoop))*rotZ(.064+.058*cos(gLoop));
    light=normalize(uLightMode==2?vec3(1,.09,.16):uLightMode==3?vec3(.2,.45,-1):vec3(-.55,.82,.48));
}
vec2 tor(vec3 q,float r){return vec2(length(q.xz)-r,q.y);}
vec3 env(vec3 d){
    vec3 c=vec3(.012,.021,.055);
    c+=blue*1.8*exp(-sq((d.y-.51)/.105));
    c+=coal*1.55*exp(-sq((d.y-.34*d.x)/.092));
    c+=jade*.86*exp(-sq((d.y+.53)/.108));
    c+=vec3(3.)*pow(max(0.,dot(d,light)),50.);
    return c;
}
vec3 gemNormal(vec3 p){
    vec2 k=vec2(1,-1);float h=.0024;
    return normalize(k.xyy*sdCrystal(p+h*k.xyy)+k.yyx*sdCrystal(p+h*k.yyx)
                    +k.yxy*sdCrystal(p+h*k.yxy)+k.xxx*sdCrystal(p+h*k.xxx));
}
vec3 jewel(vec3 p,vec3 ray){
    vec3 n=gemNormal(p);
    if(uLightMode==1)return vec3(.09+.6*max(dot(n,light),0.));
    vec3 col=env(reflect(ray,n))*(.14+.85*pow(sat(1.+dot(n,ray)),5.));
    vec3 v=refract(ray,n,.63);
    vec3 tint=vec3(.44,.69,1.);
    for(int j=0;j<4;++j){
        vec3 start=p;
        p+=v*.003;
        for(int i=0;i<26;i++){
            float d=-sdCrystal(p);
            if(d<.00035)break;
            p+=v*d;
        }
        float path=length(p-start);
        vec3 r=gCrysPos-start;
        float miss=length(r-v*clamp(dot(r,v),0.,path));
        tint*=exp(-path*vec3(1.75,.86,.28));
        col+=tint*vec3(.48,.81,1.)*exp(-miss*22.)*(5.4+1.3*sin(2.*gLoop));
        n=gemNormal(p);
        vec3 outRay=refract(v,-n,1.5873);
        if(dot(outRay,outRay)>.5){
            col+=tint*env(outRay)*.88;
            tint*=.18;
        }
        v=reflect(v,n);
    }
    return col+vec3(.006,.015,.053);
}
// Advect a breaking sheet around the upper orbit. Shear the lip forward.
float sea(vec3 q){
    vec2 c=tor(q,1.72);
    vec2 a=rot2(gLoop-.52*c.y)*normalize(q.xz);
    float wave=fbmCurl(vec3(a*5.7,1.3*sin(gLoop)+c.x*6.));
    float cap=.42*gyroid(vec3(a*52.,c.y*26.+c.x*51.+wave*4.))+gyroid(vec3(a*19.,c.y*12.+c.x*21.+wave*2.));
    c.y-=.055*wave+.018*cap+.32*c.x;
    c.x-=.037*wave;
    return length(c*vec2(.66,1.))-.083-.027*wave-.009*cap;
}
vec3 surf(vec3 q,vec3 rd){
    vec2 k=vec2(1,-1);float h=max(.002,px);
    vec3 n=normalize(k.xyy*sea(q+k.xyy*h)+k.yyx*sea(q+k.yyx*h)
                    +k.yxy*sea(q+k.yxy*h)+k.xxx*sea(q+k.xxx*h));
    vec3 l=gR1*light;
    float lit=max(0.,dot(n,l));
    if(uLightMode==1)return vec3(.09+.56*lit);
    vec3 r=reflect(rd,n);
    float f=pow(sat(1.+dot(n,rd)),3.);
    vec3 a=vec3(rot2(gLoop-.52*q.y)*q.xz,q.y*3.);
    float froth=fbmCurl(a*32.);
    float foam=smoothstep(.106,.196,q.y+.094*froth);
    vec3 c=mix(vec3(.004,.029,.15),vec3(.009,.32,.88),sat(.11+.31*lit+q.y*2.8+.18*froth));
    c+=env(transpose(gR1)*r)*(.054+.56*f)+vec3(.57,.91,1.)*(f*.52+2.4*pow(max(dot(r,l),0.),48.));
    return mix(c,vec3(.74,.93,1.)*(.74+lit+froth*.55),foam);
}
vec3 stage(vec3 ro,vec3 rd){
    vec3 c=vec3(.004,.005,.012);
    float fall=exp(-sq(ro.x*.57));
    c+=vec3(.008,.014,.029)*fall*exp(-sq(ro.y-.36)*.57)*(uLightMode==3?4.:1.);
    if(rd.y<-.0001){
        float t=(-1.77-ro.y)/rd.y;
        vec2 p=ro.xz+rd.xz*t;
        float r=length(p);
        float grain=.5*vnoise2(11.*p)+.3*vnoise2(47.*p)+.2*vnoise2(p*118.);
        float ring=abs(r-2.01);
        float joint=min(ring,abs(r-2.14));
        float cut=smoothstep(.002,.022,joint);
        float bounce=exp(-sq((r-1.72)*1.56))*(.78+.22*sin(atan(p.y,p.x+.00001)*4.-gLoop));
        vec3 floorCol=vec3(.013,.021,.032)+jade*.11*bounce+coal*.06*exp(-r*r);
        floorCol*=(.32+grain*grain*.85)*(.24+.76*cut);
        c=mix(c,floorCol,1.-smoothstep(2.2,5.,r));
    }
    return c;
}
vec3 trace(vec3 ro,vec3 rd,out float depth){
    vec3 bg=stage(ro,rd),sum=vec3(0);
    float tr=1.,t=1.63;
    float gain=uLightMode==1?.23:uLightMode==2?.71:uLightMode==3?.82:1.;
    for(int i=0;i<360;i++){
        if(tr<.02||t>6.37)break;
        vec3 p=ro+t*rd;
        vec3 a=gR1*(p-gC1),b=gR2*(p-gC2),c=gR3*(p-gC3);
        vec2 w=tor(a,1.72),h=tor(b,1.18),e=tor(c,1.76);
        float dw=length(w),dh=length(h-vec2(.035,.09)),de=length(e);
        float d=sdCrystal(p);
        if(d<.0006){bg=jewel(p,rd);break;}
        float rim=min(sdBox2(w+vec2(.15,.031),vec2(.012,.023),.006),
                  min(sdBox2(h+vec2(.081,.045),vec2(.014,.02),.006),sdBox2(e+vec2(.132,.019),vec2(.011,.017),.005)));
        if(rim<.0007){
            vec2 u=dw<.25?w+vec2(.15,.031):de<.25?e+vec2(.132,.019):h+vec2(.081,.045);
            vec3 tint=dw<.25?blue:de<.25?jade:coal;
            bg=vec3(.012,.016,.025)+tint*(.054+.54*smoothstep(.012,.026,abs(u.y))+.035*sin(510.*u.y));
            break;
        }
        d=min(d,rim);
        if(dw<.29){
            float surfD=sea(a);
            if(surfD<.001){bg=surf(a,gR1*rd);break;}
            d=min(d,surfD*.29);
        }
        float bound=min(dw-.275,min(dh-.348,de-.308));
        if(bound>.009){t+=min(d,bound);continue;}
        float dt=min(d,min(dh<.36?.009:.046,de<.32?.007:.046));
        vec3 em=vec3(0);
        float absorb=0.;
        if(dw<.29)em+=blue*.74*exp(-dw*10.)*(1.-smoothstep(.12,.28,dw));
        if(dh<.36){
            vec3 s=b+gR2*rd*(dt*.5);
            vec2 uv=tor(s,1.18);
            float y=(uv.y+.036)*1.15;
            vec2 v=rot2(-gLoop+y*.78)*normalize(s.xz);
            vec3 f=vec3(v*15.,y*9.+sin(gLoop)*1.6+uv.x*4.);
            float noise=fbmCurl(f);
            float fine=gyroid(f*3.15+noise*1.7);
            float x=uv.x-.28*y-(.035+.23*max(y,0.))*noise;
            float heat=sat(1.-y*2.9+.49*noise+.21*fine-abs(x)*7.5);
            float mask=smoothstep(-.05,.031,y)*(1.-smoothstep(.27,.35,dh));
            float flame=mask*smoothstep(.04,.35,heat);
            float core=exp(-length(uv*vec2(1.,1.65))*22.);
            vec3 hot=mix(vec3(1.,.034,.001),vec3(1.,.32,.019),heat*heat);
            em+=hot*flame*(3.+9.*heat)+vec3(1,.63,.18)*core*11.+coal*1.45*exp(-length(uv)*12.)*(1.-smoothstep(.15,.35,dh));
            absorb+=flame*4.;
        }
        if(de<.32){
            vec3 s=c+gR3*rd*(dt*.5);
            vec2 uv=tor(s,1.76);
            vec2 v=rot2(gLoop)*normalize(s.xz);
            vec3 f=vec3(v*4.,uv.y*16.+uv.x*7.+sin(gLoop));
            float gust=fbmCurl(f);
            float str=gyroid(f*2.4+gust)+.5*gyroid(f*4.8+gust*2.);
            float body=exp(-length(vec2(uv.x,2.5*uv.y-.112*gust))*13.);
            em+=jade*body*(.46+3.8*smoothstep(-.4,.6,str+.55*gust));
            absorb+=body*2.;
            for(int j=0;j<3;j++){
                float z=float(j);
                vec3 k=vec3(v*(7.+z*2.),z*13.+1.2*cos(2.*gLoop+z));
                vec2 arc=vec2(gyroid(k),gyroid(k+2.))*.077
                        +vec2(gyroid(k*3.2),gyroid(k*3.2+1.8))*.031
                        +vec2(gyroid(k*15.),gyroid(k*15.+3.))*.015;
                float gap=length(uv-arc);
                float intensity=(j==0?1.:.48*smoothstep(-.6,.5,gyroid(k*.5)));
                em+=intensity*(vec3(.52,1.,.8)*96.*exp(-sq(gap/.008))+jade*3.2*exp(-gap*27.));
            }
            em*=1.-smoothstep(.255,.32,de);
        }
        sum+=tr*em*gain*dt;
        tr*=exp(-absorb*dt);
        t+=dt;
    }
    depth=t; return sum+tr*bg;
}

// Short, phase-staggered ballistic spray and buoyant embers, in emitter space.
vec3 ejecta(vec3 ro,vec3 rd,float depth){
    vec3 sum=vec3(0.);
    for(int i=0;i<168;i++){
        float id=float(i);
        float seed=fract(id*.75487766);
        float rnd=hash21(vec2(id,12.3));
        float life=fract(seed+gPhase*(i<92?3.:4.));
        bool water=i<92;
        float a=TAU*rnd+(water?gLoop:-gLoop)+(water?.16:-.21)*life;
        float lift=hash21(vec2(id,91.));
        float r=(water?1.72:1.18)+(.04+.18*seed)*life;
        float y=water?.032+life*(.61+.56*lift-1.21*life):life*(.18+.34*lift);
        vec3 q=vec3(cos(a)*r,y,sin(a)*r);
        mat3 m=water?gR1:gR2;
        vec3 v=transpose(m)*q+(water?gC1:gC2)-ro;
        vec3 d=v-dot(v,rd)*rd;
        if(dot(d,d)>.004||dot(v,rd)>depth)continue;
        vec3 dir=transpose(m)*vec3(-sin(a),water?.34-.73*life:-.46,cos(a));
        dir=normalize(dir-dot(dir,rd)*rd+vec3(1.e-6));
        float span=water?.002:.011*seed;
        float dist=length(d-dir*clamp(dot(d,dir),-span,span));
        float size=max(.56*px,.002+.006*lift*lift);
        sum+=(water?vec3(.33,.76,1.):vec3(1.,.27,.03))*
             (1.8*exp(-sq(dist/size))+.13*exp(-sq(dist/.021)))*sin(PI*life);
    }
    return sum;
}
void main(){
    rig();
    px=(uCamMode==1?1.56:4.32)/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    mat3 basis=rotX(-.093);
    vec3 ro=basis*vec3(uv,4.);
    vec3 rd=basis*vec3(0,0,-1);
    vec3 shift=basis*vec3(.23,-.21,0.)*px;
    float nearA,nearB;
    vec3 x=.5*(trace(ro+shift,rd,nearA)+trace(ro-shift,rd,nearB));
    if(uLightMode!=1)x+=ejecta(ro,rd,min(nearA,nearB));
    if(uLightMode==1)x=vec3(dot(x,vec3(.25,.6,.15)));
    x=max(x,vec3(.004));
    vec3 y=(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);
    fragColor=vec4(pow(min(.965*y,vec3(.985)),vec3(1./2.2)),1.);
}
