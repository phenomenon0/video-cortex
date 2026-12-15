#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// 07_pulsing_emp_electromagnetic_grid.glsl
// Seamless 3.0s animated sci-fi EMP electromagnetic shockwave dome expanding over a circuit deck.
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// --- Fast sin-free integer hashes & value noise ---
float hash11(float p) {
    uint n = uint(int(floor(p))) * 1597334673u;
    n = (n ^ (n >> 13u)) * 3812015801u;
    return float(n) * (1.0 / 4294967295.0);
}

float hash12(vec2 p2) {
    uvec2 q = uvec2(ivec2(floor(p2))) * uvec2(1597334673u, 3812015801u);
    uint n = (q.x ^ q.y) * 1597334673u;
    return float(n) * (1.0 / 4294967295.0);
}

float hash13(vec3 p3) {
    uvec3 q = uvec3(ivec3(floor(p3))) * uvec3(1597334673u, 3812015801u, 2798796415u);
    uint n = (q.x ^ q.y ^ q.z) * 1597334673u;
    return float(n) * (1.0 / 4294967295.0);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float vnoise3(vec3 p) {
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
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * vnoise3(p);
        p = p * 2.04 + vec3(17.3, -9.1, 11.7);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}
// --- Exact Hexagonal Grid ---
vec4 hexGrid(vec2 p, out float edgeDist, out float vertexDist) {
    const vec2 s = vec2(1.0, 1.7320508);
    const vec2 h = s * 0.5;
    vec2 a = mod(p, s) - h;
    vec2 b = mod(p - h, s) - h;
    vec2 gv = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 id = floor((p - gv) / h + 0.5);

    vec2 ap = abs(gv);
    float hd = max(ap.x, ap.x * 0.5 + ap.y * 0.8660254);
    edgeDist = 0.5 - hd;

    float dv1 = length(ap - vec2(0.0, 0.57735027));
    float dv2 = length(ap - vec2(0.5, 0.28867513));
    vertexDist = min(dv1, dv2);

    return vec4(gv, id);
}

// --- Seamless 3.0s EMP Wave Kinematics ---
struct EmpState {
    float phase;
    float tauPhase;
    float r1;
    float env1;
    float p1;
    float r2;
    float env2;
    float p2;
    float corePulse;
};

float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

float mapScene(vec3 p, float tauPhase, out int matId) {
    float r=length(p.xz);
    float d=min(length(max(vec2(r-.91,abs(p.y-.035)-.03),0.))-.022,
                length(max(vec2(r-.70,abs(p.y-.113)-.04),0.))-.019);
    d=min(d,length(max(vec2(r-.38,abs(p.y-.19)-.03),0.))-.016);
    matId=1;

    // Central EMP emitter containment rings (pure VFX, no character)
    vec3 q = p - vec3(0.0, 0.66, 0.0);
    if (length(q) < 0.92) {
        vec3 q1 = q;
        q1.xz = rot2(tauPhase * 1.0) * q1.xz;
        q1.xy = rot2(0.55) * q1.xy;
        float dRing1 = sdTorus(q1, vec2(0.44, 0.016));

        vec3 q2 = q;
        q2.xz = rot2(-tauPhase * 2.0) * q2.xz;
        q2.yz = rot2(-0.72) * q2.yz;
        float dRing2 = sdTorus(q2, vec2(0.30, 0.013));

        float dRings = min(dRing1, dRing2);
        if (dRings < d) {
            d = dRings;
            matId = 2;
        }
    }

    return d;
}

float mapSceneDist(vec3 p, float tauPhase) {
    int dummy;
    return mapScene(p, tauPhase, dummy);
}

// Unit-sign tetrahedral normal
vec3 calcNormal(vec3 p, float tauPhase, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapSceneDist(p + k.xyy * eps, tauPhase) +
        k.yyx * mapSceneDist(p + k.yyx * eps, tauPhase) +
        k.yxy * mapSceneDist(p + k.yxy * eps, tauPhase) +
        k.xxx * mapSceneDist(p + k.xxx * eps, tauPhase)
    );
}

// --- Analytic Ray-Sphere Intersection ---
vec2 intersectSphere(vec3 ro, vec3 rd, vec3 center, float radius) {
    vec3 oc = ro - center;
    float b = dot(oc, rd);
    float c = dot(oc, oc) - radius * radius;
    float h = b * b - c;
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
}

// --- Closest Vector Between Ray (ro, rd) and 3D Segment (a, b) ---
// Outputs closest 3D offset vector (pRay - pSeg), ray t, and segment u.
vec3 raySegmentClosest(vec3 ro, vec3 rd, vec3 a, vec3 b, out float tOut, out float uOut) {
    vec3 ba = b - a;
    vec3 oa = ro - a;
    float dotBA = dot(ba, ba);
    float dotRD = dot(rd, ba);
    float dotOA_RD = dot(oa, rd);
    float dotOA_BA = dot(oa, ba);
    float denom = max(dotBA - dotRD * dotRD, 1e-5);

    float u = clamp((dotOA_BA - dotOA_RD * dotRD) / denom, 0.0, 1.0);
    float t = max(0.0, dot(a + ba * u - ro, rd));
    u = clamp(dot(ro + rd * t - a, ba) / max(dotBA, 1e-5), 0.0, 1.0);
    t = max(0.0, dot(a + ba * u - ro, rd));

    tOut = t;
    uOut = u;
    return (ro + rd * t) - (a + ba * u);
}

// --- 3D Radial Plasma & Amber Ember Sparks (100% Seamless 3.0s) ---
vec3 evalSparks(vec3 ro, vec3 rd, float tMax, EmpState st, bool isGray) {
    vec3 acc = vec3(0.0);
    const int NUM_SPARKS = 28;
    for (int i = 0; i < NUM_SPARKS; i++) {
        float fi = float(i);
        float h1 = hash11(fi * 13.7 + 1.0);
        float h2 = hash11(fi * 29.3 + 5.0);
        float h3 = hash11(fi * 47.1 + 9.0);

        float life = fract(st.phase + h1);
        float env = smoothstep(0.0, 0.12, life) * (1.0 - smoothstep(0.76, 1.0, life));

        float az = h2 * TAU;
        float el = mix(0.08, 1.20, h3);
        vec3 dir = vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el));

        float distR = mix(0.75, 3.90, pow(life, 0.78));
        vec3 pA = vec3(0.0, 0.66, 0.0) + dir * distR;
        vec3 pB = pA + dir * (0.045 + 0.04 * (1.0 - life));

        float tS, uS;
        vec3 diff = raySegmentClosest(ro, rd, pA, pB, tS, uS);
        if (tS < tMax) {
            float d = length(diff);
            float glow = exp(-d * 78.0) * env;
            float halo = exp(-d * 24.0) * env;
            bool isAmber = (mod(fi, 3.0) < 1.9);
            if (isGray) {
                acc += vec3(glow * 0.45);
            } else if (isAmber) {
                acc += (vec3(1.0, 0.62, 0.14) * glow * 1.15 + vec3(0.95, 0.30, 0.02) * halo * 0.22);
            } else {
                acc += (vec3(0.35, 0.90, 1.0) * glow * 1.05 + vec3(0.05, 0.45, 1.0) * halo * 0.22);
            }
        }
    }
    return acc;
}

// --- ACES Filmic Tonemap ---
vec3 acesTonemap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// Original study credits in credit.md, vfx_animated/07.
// ACES curve: K. Narkowicz. SDF and tetrahedral normal methods: I. Quilez.
const vec3 blue=vec3(.012,.38,1.);
const vec3 ice=vec3(.28,.92,1.);
const vec3 gold=vec3(1.,.255,.025);
const vec3 origin=vec3(0,.66,0);
float sq(float x){return x*x;}
float band(float d,float w){return exp(-sq(d/w));}
float envelope(float p){return smoothstep(.04,.24,p)*(1.-smoothstep(.71,1.,p));}
float radius(float p){return .94+3.02*p*(1.52-.52*p);}
float spike(float d,float w){return exp(-abs(d)/w);}
float line(float x,float w,float px){return 1.-smoothstep(w-px,w+px,abs(x));}
vec3 key(){
    if(uLightMode==2)return vec3(.96,.18,.21);
    if(uLightMode==3)return vec3(-.12,.36,-.92);
    return vec3(-.68,.66,-.32);
}
vec3 deck(vec3 p,vec3 rd,EmpState s,float px){
    float e,v,m,h;
    vec4 tile=hexGrid(p.xz*2.5,m,h);
    vec2 cell=hexGrid(p.xz*.5,e,v).xy;
    float r=length(p.xz),seed=hash12(tile.zw);
    float a=r-s.r1,b=r-s.r2;
    float wave=band(a,.33)*s.env1+band(b,.33)*s.env2;
    float flash=spike(a,.038)*s.env1+spike(b,.038)*s.env2;
    float metal=.45+.42*seed+.13*vnoise2(p.xz*vec2(30,155));
    float node=line(v,.102,px*.5);
    float frame=max(node,line(e,.059,px*.5));
    float seam=line(m,.024,px*2.);
    float height=mix(smoothstep(.015,.065,m),.38+.52*band(e-.046,.011),frame);
    height=mix(height,.62+.36*band(v-.081,.012)-.45*band(v-.055,.006),node);
    // Facet normals in world space, independent of GPU derivative quads.
    vec2 bevel=abs(tile.x)>.5*abs(tile.x)+.8660254*abs(tile.y)?
        vec2(sign(tile.x),0.):sign(tile.xy)*vec2(.5,.8660254);
    vec2 corner=abs(cell)-vec2(0,.57735027);
    vec2 alt=abs(cell)-vec2(.5,.28867513);
    vec2 hub=(length(corner)<length(alt)?corner:alt)*sign(cell);
    vec2 slope=bevel*.28*band(m-.04,.024)*(1.-frame)
        +hub/max(v,.001)*node*(.46*band(v-.09,.008)-.32*band(v-.069,.006));
    vec3 n=normalize(vec3(slope.x,1.,slope.y));
    vec3 ref=reflect(rd,n);
    float spec=pow(max(0.,dot(ref,normalize(key()))),30.);
    float shine=pow(max(dot(ref,normalize(origin-p)),0.),40.);
    float groove=line(m-.097,.006,px*1.7)*step(.53,seed);
    float rim=band(m-.052,.014);
    float wire=(.75*line(e,.009,px*.5)+.22*line(e-.033,.003,px*.5))*(1.-node)
              +node*(line(v,.029,px*.5)+.4*line(v-.061,.004,px*.5));
    float bus=spike(min(e,v*.42),.041);
    float base=(.26+.74*height)*mix(metal,.68,frame)*(1.-.55*groove*(1.-frame));
    float angle=atan(hub.y,hub.x+1e-7);
    float tabs=smoothstep(.28,.56,cos(angle*12.));
    base*=1.-.84*node*band(v-.078,.014)*tabs;
    base*=1.-.87*line(v-.101,.004,px*.45);
    base*=1.-.62*line(e-.058,.004,px*.45)*(1.-node);
    vec3 c=vec3(.026,.041,.067)*base*(.62+.6*max(dot(n,key()),0.));
    c+=vec3(.3,.44,.65)*(spec*.22+.036*rim*(1.-frame)+.04*frame*height);
    c+=blue*shine*base*s.corePulse*.51;
    c+=vec3(.36,.50,.72)*node*(.19*band(v-.093,.003)+.1*band(v-.069,.003))*(.6+.4*sin(angle));
    c+=gold*(.18*band(e-.046,.003)*(1.-node)+.32*node*band(v-.047,.003));
    c+=vec3(1.,.56,.15)*node*band(v,.013)*(.53+wave);
    if(uLightMode==2)c+=gold*.15*max(n.x,0.)+.022*gold*base;

    c*=smoothstep(.88,1.15,r);
    if(uLightMode==1)return vec3(.03+base*.26+.14*spec+.05*wire+.07*flash);
    c+=gold*(wire*(.74+1.18*wave)+bus*.087)*smoothstep(.97,1.13,r);
    c+=blue*wave*(.14+(.43+.74*seed)*seam*(1.-frame)+.12*height);
    c+=ice*flash*(.28+.87*metal);
    return c;
}
// Optically thin front with folded filaments advected in angular coordinates.
vec3 field(vec3 ro,vec3 rd,float depth,float R,float amp,float t){
    float tc=clamp(-dot(ro,rd),0.,depth);
    float gap=length(ro+rd*tc)-R;
    if(amp<=0. || gap>.72)return vec3(0);
    vec3 c=blue*(.32*spike(gap,.081)+.055*spike(gap,.23));
    vec2 hit=intersectSphere(ro,rd,vec3(0),R);
    for(int i=0;i<2;i++){
        float d=hit[i];
        if(d<=0.||d>depth)continue;
        vec3 p=ro+rd*d,n=p/R;
        float f=1.-clamp(abs(dot(n,rd)),0.,1.);
        vec3 q=n*4.2+vec3(sin(t),-.6*R,cos(t));
        float w=fbm3(q);
        float k=fbm3(q*2.4+vec3(4.,-3.,2.)*w);
        float fire=spike(k-.49,.024)+.33*spike(k-.37,.012);
        float plume=smoothstep(.23,.66,w);
        float edge=f*f*f*f*f;
        vec3 light=blue*(.009+.18*f*f+.09*plume*k)
            +ice*(.033+1.19*f*f)*fire*plume
            +vec3(.06,.81,1.)*(.24+.93*plume)*edge
            +ice*(1.65*edge*edge+.47*spike(p.y,.044));
        c+=light*(i==0?1.:.21)*smoothstep(0.,.022,depth-d);
    }
    return c*amp;
}
// Forks share a parent vertex. Displacement vanishes at both terminals.
vec3 arc(vec3 ro,vec3 rd,float depth,vec3 end,float id,float t){
    float z,u;
    if(length(raySegmentClosest(ro,rd,origin,end,z,u))>.98)return vec3(0);
    vec3 side=normalize(cross(end-origin,vec3(0,0,1)));
    vec3 prev=origin,fork=origin;
    float dist=20.,branch=20.;
    for(int j=1;j<=32;j++){
        float x=float(j)/32.;
        float seed=id*117.+float(j);
        float kick=(hash11(seed)-.5)*.14+.13*sin(14.*x+id+t*2.)+.042*sin(seed+3.*t);
        vec3 p=mix(origin,end,x)+sin(PI*x)*(side*kick+vec3(0,.09+.10*(hash11(seed+52.)-.5),0));
        p.y=max(p.y,.05);
        p*=min(1.,length(end)/max(length(p),.001));
        float d=length(raySegmentClosest(ro,rd,prev,p,z,u));
        if(z<depth)dist=min(d,dist);
        if(j==15)fork=p;
        prev=p;
    }
    prev=fork;
    for(int j=1;j<=12;j++){
        float x=float(j)/12.;
        vec3 p=mix(fork,mix(fork,end,.56)+side*.36,x)+side*(hash11(id*71.+float(j))-.5)*.12;
        p.y=max(p.y,.05);
        p*=min(1.,length(end)/max(length(p),.001));
        float d=length(raySegmentClosest(ro,rd,prev,p,z,u));
        if(z<depth)branch=min(branch,d+.015*x);
        prev=p;
    }
    float d=min(dist,branch);
    float tip=length(ro+rd*clamp(dot(end-ro,rd),0.,depth)-end);
    return vec3(.69,.85,1.)*(2.*spike(d,.009)+spike(tip,.048))
      +vec3(.08,.23,1.)*(.64*spike(d,.04)+.17*spike(d,.12)+.8*spike(tip,.14));
}
void main(){
    EmpState s;
    s.phase=fract(uTime/3.);
    float t=TAU*s.phase;
    s.tauPhase=t;
    s.p1=fract(s.phase+.10);s.p2=fract(s.phase+.60);
    s.r1=radius(s.p1);s.r2=radius(s.p2);
    s.env1=envelope(s.p1);s.env2=.76*envelope(s.p2);
    s.corePulse=1.+.36*cos(2.*t+1.25);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(1.4,1.68,5.32):vec3(0,4.85,8.42);
    vec3 aim=macro?vec3(.12,.28,2.46):vec3(0,.56,0);
    vec3 f=normalize(aim-ro),right=normalize(cross(f,vec3(0,1,0)));
    float lens=macro?1.42:1.13;
    vec3 rd=normalize(lens*f+uv.x*right+uv.y*cross(right,f));
    float depth=-ro.y/min(rd.y,-.001);
    vec3 p=ro+rd*depth;
    vec3 col=deck(p,rd,s,depth/(lens*uResolution.y));
    vec3 haze=(vec3(.003,.006,.016)+vec3(.003,.009,.019)*band(rd.y+.08,.15))*(uLightMode==3?4.:1.);
    col=mix(col,haze,smoothstep(3.6,8.8,length(p.xz)));
    vec2 bounds=intersectSphere(ro,rd,vec3(0,.38,0),1.08);
    if(bounds.x>0.){
        float z=bounds.x;
        for(int i=0;i<78;i++){
            if(z>min(depth,bounds.y))break;
            int mat;
            p=ro+rd*z;
            float d=mapScene(p,t,mat);
            if(d<.0014){
                depth=z;
                vec3 n=calcNormal(p,t,.001);
                float r=length(p.xz);
                float a=atan(p.z,p.x+1e-7);
                float glint=pow(max(dot(reflect(rd,n),normalize(key())),0.),12.);
                col=vec3(.055,.085,.13)*(.32+.65*max(dot(n,key()),0.))+glint*.5;
                float slots=smoothstep(-.85,-.62,cos(24.*a));
                if(mat==1){
                    float vent=smoothstep(.1,.43,cos(48.*a));
                    col*=.44+.36*abs(n.y)+.13*vnoise2(p.xz*97.);
                    col*=1.-.78*band(r-.596,.056)*vent;
                    col*=1.-.74*band(r-.807,.065);
                    col+=gold*band(r-.805,.026)*(1.16-1.1*slots);
                    col+=vec3(.11,.18,.21)*(band(r-.872,.008)+band(r-.739,.006)+band(r-.531,.005));
                    col+=gold*.36*band(p.y-.04,.011)*vent;
                    col*=1.-.8*band(r,.21);

                    col+=blue*(band(r-.47,.017)+.78*band(p.y-.116,.016)+.62*band(r-.29,.012));
                }else col+=ice*(.17+.68*abs(dot(n,rd)));
                break;
            }
            z+=d;
        }
    }
    vec3 rel=ro+rd*clamp(dot(origin-ro,rd),0.,depth)-origin;
    float d=length(rel);
    vec3 energy=(ice*(3.*band(d,.118)+spike(d,.154))+blue*.37*spike(d,.48))*s.corePulse;
    energy+=field(ro,rd,depth,s.r1,s.env1,t)+field(ro,rd,depth,s.r2,s.env2,t);
    for(int i=0;i<8;i++){
        float id=float(i);
        bool first=i<4;
        float R=first?s.r1:s.r2;
        float env=first?s.env1:s.env2;
        float az=id*2.4+.25;
        vec3 dir=normalize(vec3(cos(az),.19+1.6*hash11(id*19.+7.),sin(az)));
        if(env>.0001)energy+=arc(ro,rd,depth,dir*R,id,t)*env*(.57+.41*sin(4.*t+id*7.4));
    }
    bool gray=uLightMode==1;
    energy+=evalSparks(ro,rd,depth,s,gray);
    col+=energy*(gray?.13:1.);
    col=acesTonemap(col*(1.-.38*dot(uv,uv)));
    if(gray)col=vec3(dot(col,vec3(.299,.587,.114)));
    fragColor=vec4(pow(max(col,vec3(.001)),vec3(1./2.2)),1.);
}
