#version 300 es
// E-ink microcapsule stipple | No. 05
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-electronics-lib-05-e-ink-microcapsule-stipple
// Hoskins hashes, Quilez tetrahedral normal, Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

out vec4 fragColor;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

// ============================================================================
// Constants & E-Reader Industrial Dimensions
// ============================================================================
const float PI = 3.14159265359;
const vec3 BODY_HALF = vec3(0.44, 0.022, 0.57); // Slim 88x114x4.4 scale ratio
const float CORNER_R = 0.042;
const float EDGE_BEVEL = 0.0045;

// Screen active area in local XZ (asymmetric right-hand ergonomic grip bezel)
const vec2 SCR_MIN = vec2(-0.385, -0.505);
const vec2 SCR_MAX = vec2( 0.315,  0.475);

// ============================================================================
// Hash & Procedural Noise Utilities
// ============================================================================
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
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec2(13.7, 9.2);
        a *= 0.5;
    }
    return v;
}

// ============================================================================
// 2D / 3D SDF Primitives
// ============================================================================
mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float sdRoundedBox2D(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

float sdBox3D(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

vec3 toLocal(vec3 p){ return p-vec3(0,BODY_HALF.y,0); }
float mapHero(vec3 p) {
    vec3 q = toLocal(p);

    // 1. Main slim unibody chassis (rounded rectangle in XZ, chamfered in Y)
    float dPlan = sdRoundedBox2D(q.xz, BODY_HALF.xz - EDGE_BEVEL, CORNER_R);
    vec2 w = vec2(dPlan, abs(q.y) - (BODY_HALF.y - EDGE_BEVEL));
    float dBody = min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - EDGE_BEVEL;

    // Subtle micro-step recess for the flush-bonded anti-glare display window
    vec2 scrCenter = 0.5 * (SCR_MIN + SCR_MAX);
    vec2 scrHalf = 0.5 * (SCR_MAX - SCR_MIN);
    float dScrPlan = sdRoundedBox2D(q.xz - scrCenter, scrHalf, 0.008);
    // Shallow optical glass step at top face
    float scrRecess = (1.-smoothstep(-0.004, 0.004, dScrPlan)) * smoothstep(0.004, 0.014, q.y);
    dBody += 0.0015 * scrRecess;

    // Subtle perimeter seam groove between magnesium mid-frame and matte front bezel
    float bezelSeam = exp(-abs(dPlan + 0.006) * 260.0) * smoothstep(0.008, 0.015, q.y);
    dBody += 0.0004 * bezelSeam;

    // 2. Two machined tactile page-turn buttons on the ergonomic right grip bezel
    vec2 btn1Pos = vec2(0.378, -0.095);
    vec2 btn2Pos = vec2(0.378,  0.055);
    float dBtn1XZ = sdRoundedBox2D(q.xz - btn1Pos, vec2(0.014, 0.058), 0.012);
    float dBtn2XZ = sdRoundedBox2D(q.xz - btn2Pos, vec2(0.014, 0.058), 0.012);
    float dBtnXZ = min(dBtn1XZ, dBtn2XZ);
    vec2 wBtn = vec2(dBtnXZ, abs(q.y - (BODY_HALF.y + 0.0012)) - 0.0022);
    float dButtons = min(max(wBtn.x, wBtn.y), 0.0) + length(max(wBtn, 0.0)) - 0.0014;

    // 4. Tiny power button on top-right aluminum edge
    vec3 pPwr = q - vec3(0.31, 0.0, -BODY_HALF.z - 0.001);
    float dPwr = sdBox3D(pPwr, vec3(0.028, 0.0032, 0.0025)) - 0.0015;

    float d = min(dBody, dButtons);

    d = min(d, dPwr);
    return d;
}

vec3 calcNormalHero(vec3 p) {
    const float h = 0.00032;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * h) +
        k.yyx * mapHero(p + k.yyx * h) +
        k.yxy * mapHero(p + k.yxy * h) +
        k.xxx * mapHero(p + k.xxx * h)
    );
}

float sdLetterE(vec2 p) {
    float d = sdSegment2D(p, vec2(-0.32, -0.45), vec2(-0.32, 0.45));
    d = min(d, sdSegment2D(p, vec2(-0.32,  0.45), vec2( 0.30, 0.45)));
    d = min(d, sdSegment2D(p, vec2(-0.32,  0.02), vec2( 0.20, 0.02)));
    d = min(d, sdSegment2D(p, vec2(-0.32, -0.45), vec2( 0.32,-0.45)));
    return d - 0.095;
}

float sdLetterI(vec2 p) {
    float d = sdSegment2D(p, vec2(0.0, -0.45), vec2(0.0, 0.45));
    d = min(d, sdSegment2D(p, vec2(-0.20,  0.45), vec2(0.20,  0.45)));
    d = min(d, sdSegment2D(p, vec2(-0.20, -0.45), vec2(0.20, -0.45)));
    return d - 0.090;
}

float sdLetterN(vec2 p) {
    float d = sdSegment2D(p, vec2(-0.32, -0.45), vec2(-0.32, 0.45));
    d = min(d, sdSegment2D(p, vec2(-0.32,  0.45), vec2( 0.32,-0.45)));
    d = min(d, sdSegment2D(p, vec2( 0.32, -0.45), vec2( 0.32, 0.45)));
    return d - 0.090;
}

float sdLetterK(vec2 p) {
    float d = sdSegment2D(p, vec2(-0.32, -0.45), vec2(-0.32, 0.45));
    d = min(d, sdSegment2D(p, vec2(-0.30, -0.02), vec2( 0.30, 0.45)));
    d = min(d, sdSegment2D(p, vec2(-0.10,  0.14), vec2( 0.32,-0.45)));
    return d - 0.090;
}

float sdDigit0(vec2 p) {
    vec2 q = vec2(p.x * 1.25, p.y);
    return abs(sdRoundedBox2D(q, vec2(0.34, 0.45), 0.24)) - 0.085;
}

float sdDigit5(vec2 p) {
    float d = sdSegment2D(p, vec2(0.28, 0.45), vec2(-0.26, 0.45));
    d = min(d, sdSegment2D(p, vec2(-0.26, 0.45), vec2(-0.26, 0.04)));
    d = min(d, sdSegment2D(p, vec2(-0.26, 0.04), vec2(0.14, 0.04)));
    float arc = abs(length(p - vec2(0.06, -0.20)) - 0.24);
    if (p.x < 0.06 && p.y > -0.18) arc = 1.0;
    d = min(d, arc);
    d = min(d, sdSegment2D(p, vec2(-0.26, -0.44), vec2(0.08, -0.44)));
    return d - 0.085;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ============================================================================
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}
// Lunar plate, printed in a single reflective pigment channel.
// Page coordinates are in units of the short side.
float plate(vec2 p,float w){
    vec2 h=(p-vec2(.109,1.205))/.161;
    float type=min(sdLetterI(h),min(sdLetterN(h-vec2(.79,0)),sdLetterK(h-vec2(1.77,0))));
    vec2 n=(p-vec2(.784,1.203))/.054;
    float folio=min(sdDigit0(n),sdDigit5(n-vec2(.98,0)));
    float ink=cover(min(type*.161,folio*.054),w);
    ink=max(ink,cover(abs(length(p-vec2(.811,1.203))-.105)-.003,w));
    float rule=abs(p.y-1.034)-.003;
    ink=max(ink,cover(max(rule,abs(p.x-.5)-.431),w));
    vec2 q=p-vec2(.5,.602);
    float box=max(abs(q.x)-.431,abs(q.y)-.393);
    if(box<w){
        vec2 m=q-vec2(-.054,.058);
        float r=length(m);
        float t=.995-.095*exp(-6.*abs(r-.22));
        vec2 star=q*13.,id=floor(star);
        float st=length(fract(star)-.2-.6*hash22(id));
        t*=1.-cover(st-.015-.038*hash12(id),w*13.);
        float orbit=min(abs(r-.299)-.0019,abs(r-.312)-.0009);
        t=mix(t,.12,cover(orbit,w));
        float crater=fbm2(m*24.)*.66+.34*fbm2(m*90.);
        float light=smoothstep(-.008,.008,length(m-vec2(.095,.057))-.206);
        float lunar=mix(.78,.045,light)+(.47-crater)*.45;
        t=mix(t,lunar,cover(r-.218,w));
        t*=1.-cover(abs(r-.218)-.002,w);
        for(int i=0;i<4;i++){
            float j=float(i);
            vec2 s=vec2(q.x*5.4,11.1*j+6.7);
            float ridge=-.137-j*.079+(.51-fbm2(s))*.245+.057*cos(q.x*8.+j*2.3)
                        +.042*(fbm2(s*9.)-.5);
            float d=ridge-q.y;
            float rock=.41+.16*j+.105*smoothstep(0.,.18,d)+.125*(fbm2(vec2(q.x*58.+d*24.,d*15.))-.5);
            t=mix(t,rock,smoothstep(-w,w,d));
        }
        ink=mix(ink,clamp(t,0.,1.),cover(box,w));
    }
    // Eight reference patches with their own keyline.
    float x=(p.x-.069)/.10775;
    float sw=max(abs(fract(x)-.5)*.10775-.048,abs(p.y-.129)-.031);
    float swatch=max(cover(sw,w)*clamp(floor(x)/7.,0.,1.),.77*cover(abs(sw)-.0018,w));
    return max(ink,swatch*step(0.,x)*step(x,8.));
}
vec3 film(vec2 page,float pixel){
    const float density=320.;
    vec2 v=page*density;
    vec2 cell=floor(v),off=vec2(0),owner=cell;
    float nearD=8.,farD=8.;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        vec2 id=cell+vec2(i,j);
        vec2 delta=id+.17+.66*hash22(id)-v;
        float d=dot(delta,delta);
        if(d<nearD){ farD=nearD;nearD=d;off=delta;owner=id; }
        else farD=min(farD,d);
    }
    vec2 rand=hash22(owner+17.34);
    float footprint=pixel*density;
    float resolved=1.-smoothstep(.10,.55,footprint);
    vec2 center=(v+off)/density;
    float ink=plate(mix(page,center,resolved),max(.00085,pixel*.56));
    // Two row-addressed writes per cycle. Local pigment mobility varies
    // slightly, but the binder and all nuclei remain fixed.
    float t=3.*fract(uTime/3.);
    float row=1.-center.y/1.4+.065*(rand.x-.5);
    float write=smoothstep(.04,.34,t-.75*row);
    float erase=smoothstep(1.48,1.78,t-.75*row);
    float inverse=1.-write+erase;
    if(uOpen>0.) inverse=smoothstep(-.095,.095,1.3*uOpen-.15-row);
    float amount=mix(ink,1.-ink,inverse);
    float grit=vnoise(v*5.7)-.5;
    float local=rand.y+.42*grit+dot(off,rand-.5)*.34;
    float carbon=mix(amount,smoothstep(local-.16,local+.16,amount),4.*amount*(1.-amount)*(.235+.545*resolved));
    // Pressed shells flatten against neighbours but retain curved shoulders.
    float radius=sqrt(nearD);
    float edge=sqrt(farD)-radius;
    float shell=min(.57-radius,edge*.52);
    float blend=max(.14-abs(.57-radius-edge*.52),0.);
    shell-=blend*blend/.56;
    float wall=cover(shell-.022,.037+footprint*.56)*resolved;
    vec3 color=mix(vec3(.67,.65,.583),vec3(.016,.019,.023),carbon);
    color*=1.+.085*(rand.x-.5)+.11*grit-resolved*(.26*nearD+.13*wall+.12*dot(off,vec2(.63,.77)));
    return mix(color,vec3(.29,.284,.26)*(.95-.78*amount),.72*wall);
}
vec3 render(vec2 fc){
    vec2 uv=(fc-.5*uResolution)/min(uResolution.x,uResolution.y);
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(-.148,.042,-.022):vec3(.028,.022,.079);
    vec3 eye=target+(macro?vec3(.046,.256,.186):vec3(.98,1.94,1.69));
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    float lens=macro?3.0:2.075;
    vec3 ray=normalize(f*lens+right*uv.x+cross(right,f)*uv.y);
    float t=(.051-eye.y)/ray.y,end=-eye.y/ray.y;
    bool hit=false;
    for(int i=0;i<84;i++){
        float d=mapHero(eye+ray*t);
        if(d<.00007){hit=true;break;}
        t+=.88*d;
        if(t>end) break;
    }
    vec3 p=eye+ray*(hit?t:end);
    vec3 L=normalize(uLightMode==2?vec3(1,.23,.3):uLightMode==3?vec3(-.2,.46,-1):vec3(-.83,.98,-.54));
    float daylight=.47+.62*smoothstep(-.66,.53,-p.x-p.z*.65);
    vec3 col;
    if(!hit){
        vec2 shift=.044*L.xz/L.y;
        float shadow=1.;
        for(int i=0;i<16;i++){
            float h=float(i)/15.;
            float d=sdRoundedBox2D(p.xz+shift*h,BODY_HALF.xz,.046);
            shadow=min(shadow,smoothstep(-.002-.022*h,.002+.022*h,d));
        }
        float gap=max(0.,sdRoundedBox2D(p.xz,BODY_HALF.xz,.046));
        float tooth=.21*(vnoise(p.xz*450.)-.5)+.08*(fbm2(p.xz*35.)-.5);
        float shade=.31+.69*shadow;
        shade*=1.-.78*exp(-gap*76.);
        col=vec3(.24,.19,.158)*daylight*shade*(1.+tooth);
    }else{
        vec3 q=toLocal(p),N=calcNormalHero(p),R=reflect(ray,N);
        float light=max(0.,dot(N,L));
        float sky=smoothstep(-.9,.95,R.y-.35*R.x);
        float card=smoothstep(.57,.94,dot(R,normalize(vec3(-.75,.48,-.56))));
        float strip=exp(-25.*abs(R.x+.65*R.z-.32));
        vec3 env=vec3(.82,.905,1.)*(.045+.36*sky+1.2*card+strip);
        float screen=sdRoundedBox2D(q.xz-.5*(SCR_MIN+SCR_MAX),vec2(.35,.49),.008);
        float grain=hash12(floor(q.xz*960.))-.5;
        vec2 key=q.xz-vec2(.378,-.02);
        key.y=abs(key.y)-.075;
        float button=sdRoundedBox2D(key,vec2(.0154,.0594),.0134);
        float rim=sdRoundedBox2D(q.xz,BODY_HALF.xz,.0465);
        float illum=(.38+.94*light)*daylight;
        if(screen<0. && q.y>.017){
            vec2 page=vec2(q.x+.385,.475-q.z)/.70;
            col=film(page,t/(lens*uResolution.y*.70))*(illum+.09);
            col*=.74+.26*smoothstep(0.,.006,-screen);
            col+=env*.007;
        }else if(q.y>.018 && rim<-.004){
            col=vec3(.018,.023,.03)*illum*(1.+grain*.28)+env*(.008+.023*smoothstep(-.35,.4,-q.x-q.z*.62));
            col*=.24+.76*smoothstep(.0006,.0035,screen);
            if(button<.003){
                col*=.21;
                if(button<0.){
                    col=vec3(.031,.038,.046)*illum+env*.052;
                    float arrow=abs(key.y+.63*abs(key.x)-.002);
                    col+=.22*cover(max(arrow-.00085,abs(key.x)-.008),.00085);
                }
            }
            float logo=abs(length(q.xz-vec2(-.035,.522))-.008);
            col+=.14*cover(logo-.0013,.001);
        }else{
            col=(vec3(.094,.102,.115)*illum+env*.49)*(1.+.11*grain);
            col*=.26+.74*smoothstep(.0006,.002,abs(q.y-.009));
            col*=.36+.64*smoothstep(0.,.019,p.y);
        }
    }
    return col;
}
void main(){
    vec3 c=vec3(0);
    for(int i=0;i<4;i++) c+=.25*render(gl_FragCoord.xy+vec2(i&1,i>>1)*.5-.25);
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(pow(acesToneMap(c),vec3(1./2.2)),1.);
}
