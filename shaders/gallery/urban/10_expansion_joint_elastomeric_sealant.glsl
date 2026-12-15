#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-urban-lib-10-expansion-joint-elastomeric-sealant
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 10_expansion_joint_elastomeric_sealant.glsl
// 3D cutaway architectural joint assembly: two chamfered broomed-concrete
// sidewalk slabs grounded on a studio bench, bridged by a smooth concave
// dark-gray polyurethane elastomeric sealant bead seated over a visible
// closed-cell polyethylene foam backer rod in the front cutaway cross-section.
// uOpen (0..1) pulls the slabs apart to demonstrate elastic tensile necking
// and concave deepening of the rubberized sealant bead.
// ============================================================================

const float PI = 3.14159265359;

// Material IDs
const float MAT_CONCRETE_TOP  = 1.0;
const float MAT_CONCRETE_CUT  = 2.0;
const float MAT_SEALANT       = 3.0;
const float MAT_BACKER_ROD    = 4.0;

// Assembly constants
const float SLAB_W    = 0.92;
const float SLAB_H    = 0.72;
const float SLAB_Z    = 0.88;
const float CHAMFER   = 0.034;

// ----------------------------------------------------------------------------
// Procedural hashes, noise & Voronoi
// ----------------------------------------------------------------------------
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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}


// Original study credits retained: Hoskins hashes, Worley cells, Quilez
// distance blends / tetrahedral normal, GGX and Narkowicz ACES curve.
float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + 11.7;
        a *= 0.5;
    }
    return v;
}

// Voronoi returning (minDist, secondMinDist, cellID)
vec3 voronoi2(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);
    float md1 = 8.0;
    float md2 = 8.0;
    float id = 0.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md1) {
                md2 = md1;
                md1 = d;
                id = hash12(n + g + 19.3);
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    return vec3(sqrt(md1), sqrt(md2), id);
}

// ----------------------------------------------------------------------------
// SDF primitives & smooth boolean helpers
// ----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// ----------------------------------------------------------------------------
// Work in a frame with a fixed cut at +SLAB_Z. The rod is a confined
// ellipse with flat sides. The single internal interface is never marched.
float gap, rx, ry, cy, sag, strain;
const float lip=.670;
void loadJoint(){
    float cycle=.5-.5*cos(6.28318530718*fract(uTime/3.));
    strain=mix(cycle,1.,clamp(uOpen,0.,1.));
    gap=.120+.050*strain;
    float k=.82+.12*strain*(1.58-.58*strain);
    rx=gap/k;
    ry=.19-.016*strain;
    float edge=sqrt(1.-k*k);
    cy=.47-ry*edge;
    // Mean height of an elliptical cap above its chord. Mean depth
    // of the parabolic tooling trough is 2/3 its central depth.
    float cap=.5*ry*(asin(k)/k-edge);
    sag=1.5*(.20-cap-.0144/gap);
}
float crown(float x){
    float u=x/rx;
    return cy+ry*sqrt(max(0.,1.-u*u));
}
vec2 mapHero(vec3 p){
    float x=abs(p.x)-gap;
    vec3 q=vec3(x-SLAB_W*.5,p.y-SLAB_H*.5,p.z);
    float slab=sdRoundBox(q,vec3(.5*SLAB_W,.5*SLAB_H,SLAB_Z),.005);
    slab=smax(slab,(CHAMFER-x+p.y-SLAB_H)*.70710678,.009);
    float t=min(1.,abs(p.x)/gap);
    float top=lip-(sag+.0015*sin(10.*p.z)*(.12/gap))*(1.-t*t);
    float bottom=(length(vec2(p.x/rx,min(p.y-cy,0.)/ry))-1.)*min(rx,ry);
    float joint=max(bottom,max(x,(p.y-top)*.84));
    joint=smax(joint,abs(p.z)-SLAB_Z,.003);
    return slab<joint ? vec2(slab,MAT_CONCRETE_TOP):vec2(joint,MAT_SEALANT);
}
// Unit-weight tetrahedral normal (Rule 1)
// ----------------------------------------------------------------------------
vec3 calcNormal(vec3 p) {
    const float e = 0.00075;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e).x +
        k.yyx * mapHero(p + k.yyx * e).x +
        k.yxy * mapHero(p + k.yxy * e).x +
        k.xxx * mapHero(p + k.xxx * e).x
    );
}

// ----------------------------------------------------------------------------
// Clean hero-only soft shadow (Rule 3: no ph, bias p+N*0.014, tMin=0.025, step max(h,0.015))
// ----------------------------------------------------------------------------
float softShadow(vec3 ro, vec3 rd, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + rd * t).x;
        if (h < 0.0007) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > 5.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Ambient Occlusion (hero + bench)
// ----------------------------------------------------------------------------
float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.015 + 0.055 * float(i);
        vec3 sp = p + n * h;
        float d = min(mapHero(sp).x, sp.y);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.14, 1.0);
}

// ----------------------------------------------------------------------------
// GGX Microfacet PBR helpers
// ----------------------------------------------------------------------------
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_SchlickGGX(float NoV, float NoL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) / 8.0;
    float gv = NoV / (NoV * (1.0 - k) + k);
    float gl = NoL / (NoL * (1.0 - k) + k);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

vec3 shadePBR(
    vec3 N, vec3 V, vec3 L, vec3 lightCol,
    vec3 albedo, float roughness, vec3 F0, float clearcoat, float clearcoatRough
) {
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0) return vec3(0.0);

    float NoV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float a = max(roughness * roughness, 0.004);
    float D = D_GGX(NoH, a);
    float G = G_SchlickGGX(NoV, NoL, roughness);
    vec3  F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / (4.0 * NoV * NoL + 0.001);
    vec3 kD   = (vec3(1.0) - F);
    vec3 diff = kD * albedo / PI;

    vec3 outCol = (diff + spec) * lightCol * NoL;

    // Optional elastomeric clearcoat sheen layer
    if (clearcoat > 0.001) {
        float ca = max(clearcoatRough * clearcoatRough, 0.003);
        float cD = D_GGX(NoH, ca);
        float cG = G_SchlickGGX(NoV, NoL, clearcoatRough);
        float cF = 0.04 + 0.96 * pow(clamp(1.0 - VoH, 0.0, 1.0), 5.0);
        float cSpec = (cD * cG * cF) / (4.0 * NoV * NoL + 0.001);
        outCol += vec3(cSpec * clearcoat) * lightCol * NoL;
    }

    return outCol;
}

// ----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ----------------------------------------------------------------------------
void getLights(
    int mode,
    out vec3 keyDir, out vec3 keyCol,
    out vec3 fillDir, out vec3 fillCol,
    out vec3 rimDir, out vec3 rimCol
) {
    if (mode == 1) {
        // Pure neutral grayscale studio (D65 achromatic)
        keyDir  = normalize(vec3(-0.60, 0.72, 0.44));
        keyCol  = vec3(2.35);
        fillDir = normalize(vec3(0.76, 0.44, 0.48));
        fillCol = vec3(0.72);
        rimDir  = normalize(vec3(0.18, 0.50, -0.84));
        rimCol  = vec3(0.95);
    } else if (mode == 2) {
        // Grazing raking light across broomed concrete ridges & concave sealant channel
        keyDir  = normalize(vec3(-0.91, 0.27, 0.31));
        keyCol  = vec3(2.95, 2.74, 2.46);
        fillDir = normalize(vec3(0.80, 0.48, 0.36));
        fillCol = vec3(0.46, 0.52, 0.62);
        rimDir  = normalize(vec3(0.24, 0.40, -0.88));
        rimCol  = vec3(1.10, 1.14, 1.20);
    } else if (mode == 3) {
        // Backlit rim sweeping along the glossy concave elastomeric channel
        keyDir  = normalize(vec3(-0.24, 0.50, -0.83));
        keyCol  = vec3(3.15, 3.06, 2.94);
        fillDir = normalize(vec3(0.55, 0.46, 0.69));
        fillCol = vec3(0.68, 0.74, 0.84);
        rimDir  = normalize(vec3(-0.75, 0.42, 0.50));
        rimCol  = vec3(0.72, 0.70, 0.68);
    } else {
        // Mode 0: Hero architectural studio lighting
        keyDir  = normalize(vec3(-0.58, 0.70, 0.42));
        keyCol  = vec3(2.48, 2.38, 2.24);
        fillDir = normalize(vec3(0.76, 0.44, 0.48));
        fillCol = vec3(0.64, 0.72, 0.84);
        rimDir  = normalize(vec3(0.20, 0.48, -0.85));
        rimCol  = vec3(1.05, 1.10, 1.18);
    }
}

// ----------------------------------------------------------------------------
// Broken stone in a sawn plane: truncate cells by an independent radius,
// leave a paste film between grains, vary mineral colours within each cut.
vec3 stone(vec2 uv,float scale,float grain,out float mask){
    vec3 c=voronoi2(uv*scale);
    float seed=fract(c.z*53.81);
    float d=min(.24+.38*seed-c.x,.63*(c.y-c.x)-.028);
    mask=smoothstep(-.014,.035,d+.047*(grain-.5));
    vec3 rock=mix(vec3(.065,.07,.073),vec3(.39,.36,.32),c.z);
    if(c.z>.72)rock=mix(vec3(.22,.164,.118),vec3(.55,.52,.456),seed);
    return rock*(.78+.37*grain+.19*smoothstep(.69,.78,grain));
}
float comb(vec2 uv){
    float z=uv.y+.014*(fbm2(uv*vec2(3.,6.))-.5);
    return .58*vnoise2(vec2(uv.x*6.,z*116.))+.42*vnoise2(vec2(uv.x*19.,z*244.));
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 ta=macro?vec3(0.,.485,.855):vec3(-.077,.292,.255);
    vec3 ro=macro?vec3(.24,.98,2.52):vec3(1.06,1.56,3.68);
    vec3 f=normalize(ta-ro), r=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize(f*(macro?2.33:1.69)+uv.x*r+uv.y*cross(r,f));
    float floorT=-ro.y/rd.y;
    float t=max((SLAB_Z-ro.z)/rd.z,(SLAB_H-ro.y)/rd.y);
    vec2 hit;
    for(int i=0;i<128;i++){
        hit=mapHero(ro+t*rd);
        if(hit.x<.00008 || t>=floorT)break;
        t+=hit.x*.94;
    }
    bool bench=t>=floorT||hit.x>=.00008;
    vec3 p=ro+rd*(bench?floorT:t);
    vec3 n=bench?vec3(0,1,0):calcNormal(p);
    vec3 N=n, albedo;
    float rough=.8;
    float x=abs(p.x)-gap;
    bool seal=false;
    if(bench){
        float spot=exp(-.34*dot(p.xz+vec2(1.,.2),p.xz+vec2(1.,.2)));
        albedo=vec3(.037,.052,.069)*(.43+.85*spot+.12*fbm2(p.xz*8.));
    }else if(hit.y==MAT_CONCRETE_TOP){
        float X=sign(p.x)*(x+.763);
        bool cut=p.z>SLAB_Z-.0051;
        vec2 st=cut?vec2(X,p.y):vec2(X+sign(X)*(p.y-SLAB_H),p.z);
        float dust=vnoise2(st*386.);
        float sand=vnoise2(st*168.);
        float grit=fbm2(st*47.);
        float mottling=fbm2(st*5.);
        float pore=smoothstep(.822,.99,vnoise2(st*55.+7.)+.13*(sand-.5));
        float pin=smoothstep(.82,.97,sand);
        float b=0.;
        vec3 bump=vec3(dust-.5,vnoise2(st*217.+13.)-.5,sand-.5);
        if(cut){
            vec2 warped=st+.009*vec2(grit-.5,fbm2(st*58.+5.)-.5);
            float a,h;
            vec3 coarse=stone(warped,10.6,grit,a);
            vec3 fine=stone(warped+7.,32.,sand,h);
            a*=smoothstep(.007,.046,min(x,SLAB_H-p.y)+.013*(grit-.5));
            albedo=mix(mix(vec3(.338,.32,.281),fine,.69*h),coarse,a);
            pore*=1.-a;
            bump*=.27*(1.-.8*a);
            rough-=.24*a;
        }else{
            float brushed=smoothstep(.10,.128,x+.012*grit)*smoothstep(.76,.96,n.y);
            b=comb(st);
            albedo=vec3(.345,.321,.277)*(.83+brushed*(.15+.45*(b-.5)));
            bump*=.4;
            bump.z+=brushed*1.75*(comb(st-vec2(0,.002))-comb(st+vec2(0,.002)));
            albedo*=1.-.26*exp(-max(x,0.)*70.);
        }
        albedo*=max(.2,1.+.53*(mottling-.48)+.51*(grit-.48)+.42*(sand-.5)+.43*(dust-.5));
        albedo*=1.-.64*pore;
        albedo*=1.-.55*pin;
        N=normalize(n+bump-n*dot(n,bump));
    }else if(p.y<crown(p.x)){
        float rel=p.x/gap;
        float fy=(p.y-cy)/ry;
        vec2 cell=vec2(.9*rel,fy*sqrt(max(.001,1.-.81*rel*rel)/max(.001,1.-p.x*p.x/(rx*rx))));
        vec3 v=voronoi2(cell*21.2+2.+.16*vec2(vnoise2(cell*17.),vnoise2(cell*25.)));
        float web=1.-smoothstep(.01,.19,v.y-v.x);
        float micro=vnoise2(cell*57.);
        albedo=vec3(.29,.323,.35)*(.45+.47*v.z+.28*web+.36*(micro-.5));
        albedo*=.54+.46*smoothstep(0.,.14,min(1.-length(vec2(p.x/rx,fy)),-x/gap));
        N=normalize(n+vec3(.44*(v.z-.5),.53*(micro-.5),0));
    }else{
        seal=true;
        float face=smoothstep(.4,.92,n.z);
        float u=p.x/gap;
        float skin=vnoise2(vec2(u*38.,p.z*7.));
        float grain=vnoise2(vec2(u*52.,p.y*390.+p.z*213.));
        float tooling=vnoise2(vec2(110.*u,p.z*3.5));
        albedo=vec3(.026,.031,.038)*(.83+.32*grain+.1*strain+.19*tooling);
        albedo*=1.-.46*exp(-max(p.y-crown(p.x),0.)*380.);
        N=normalize(n+vec3(.036*(skin-.5)+.016*(tooling-.5),.014*(grain-.5),.016*(grain-.5)));
        rough=.395+.16*face;
    }
    vec3 K,k,F,h,R,rim;
    getLights(uLightMode,K,k,F,h,R,rim);
    vec3 base=p+n*.006;
    float ao=calcAO(p,n);
    float sk=softShadow(base,K,6.);
    float sr=softShadow(base,R,5.);
    vec3 V=-rd;
    if(seal){
        float wall=1.-.64*exp(-max(0.,-x)*61.);
        ao*=wall;
        sr*=wall*.38;
        sk*=wall;
    }
    vec3 col=shadePBR(N,V,K,k,albedo,rough,vec3(.035),0.,.3)*sk;
    col+=shadePBR(N,V,F,h*.63,albedo,rough,vec3(.035),0.,.3)*ao;
    col+=shadePBR(N,V,R,rim*.68,albedo,rough,vec3(.035),0.,.3)*sr;
    col+=albedo*vec3(.114,.143,.178)*ao;
    if(seal){
        vec3 d=reflect(rd,N);
        float strip=exp(-89.*(d.x+.18)*(d.x+.18))*smoothstep(.06,.32,d.y);
        float fres=.043+.957*pow(clamp(1.-dot(N,V),0.,1.),5.);
        col+=vec3(.79,.89,1.)*fres*(.72*strip+.056)*ao;
    }
    if(bench){
        float nearEdge=length(max(vec2(max(-x,x-SLAB_W),abs(p.z)-SLAB_Z),0.));
        col*=.28+.72*smoothstep(0.,.32,nearEdge);
    }
    float pool=exp(-.56*dot(p.xz+vec2(.36,.22),p.xz+vec2(.36,.22)));
    col*=.77+.54*pool;
    col=acesToneMap(col*(.98-.19*dot(uv,uv)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return pow(max(col,vec3(.00024)),vec3(1./2.2));
}
void main(){
    loadJoint();
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 d=vec2(.32,.16)/uResolution.y;
    fragColor=vec4(.25*(render(uv+d)+render(uv-d)+render(uv+vec2(-d.y,d.x))+render(uv+vec2(d.y,-d.x))),1.);
}
