#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-04-torn-paper-edge
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 04 · tornPaperEdge — Handmade cotton-rag paper torn into cellulose fibrils
// =============================================================================
// Physical & literature grounding:
//   - Split rag stock, exposed pulp and clustered cellulose pullouts.
//   - Primary references:
//     * Kubelka & Munk (1931), "Ein Beitrag zur Optik der Farbanstriche",
//       Z. Tech. Phys. 12 — turbid-medium diffuse reflectance & transmittance
//       of fibrous paper sheets.
//     * Donner & Jensen (2005), "Light Diffusion in Multi-Layered Translucent
//       Materials", ACM TOG 24(3) — thin-bevel subsurface/transmitted warmth.
//     * Niskanen (2008), "Paper Physics", Paperi ja Puu — cellulose fibre
//       flocculation, delaminated tear zone, and feathered fibril pull-out.
//
// Optical approximations (explicit):
//   - Subsurface diffusion through the tapered deckle bevel is modeled via an
//     analytic local thickness estimate (thinning smoothly from full sheet
//     thickness to zero at the frayed margin) driving Beer-Lambert warm-cream
//     transmission rather than multi-dipole integration.
//   - Curled fibres are segmented, coverage filtered and depth tested.
precision highp int;
uniform int uCamMode, uLightMode;
uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uInternalLight;
uniform float uExposure;
uniform int   uLightMask;
uniform float uSeed;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
const int   NUM_FIBRILS = 768;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}
vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}
float hash12(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), f.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}
float fbm2(vec2 p) {
    float s = 0.0, a = 0.5;
    mat2 rot = mat2(0.8, -0.6, 0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = rot * p * 2.05 + vec2(5.7, 11.3);
        a *= 0.5;
    }
    return s;
}

// Pull-out front. Larger steps represent bundles failing together.
float front(float y,float seed,int octaves){
    float q=y+seed*3.1;
    float x=.057-.44*y+.17*(vnoise2(vec2(q*4.,7.))-.5);
    float amp=.093;
    for(int i=0;i<octaves;i++){
        float h=vnoise2(vec2(q*12.,float(i)+.27));
        x+=amp*(mix(h,smoothstep(.37,.62,h),.54)-.5);
        q=q*2.13+1.27;
        amp*=.61;
    }
    return x;
}
float tearLineX(float y,float seed){return front(y,seed,7);}
float sheetZ(vec2 p){
    return .056*sin(p.y*4.+p.x*2.)*smoothstep(-.9,.3,p.x)+.042*p.x*p.x;
}
float paperSheetY(vec2 p){return sheetZ(p);}
float widthAt(float y){
    return .045+.23*fbm2(vec2(y*5.6+uSeed,3.1));
}
// The split under the face follows the broad crack with independent
// variation from pulp density, filtering out the last few edge scales.
float ply(vec2 p){
    float y=p.y+.031*(fbm2(p*12.)-.5);
    float h=(front(y,uSeed,3)-p.x)/widthAt(y)+.75*(fbm2(p*19.)-.5);
    return .31*smoothstep(-.16,.42,h)+.69*smoothstep(.39,.88,h);
}
float paperSDF(vec3 p,out float bevel,out float thick){
    float d=tearLineX(p.y,uSeed)-p.x;
    float t=ply(p.xy);
    thick=.21+.79*t;
    bevel=1.-t;
    return max(max(-d,max(abs(p.y)-1.23,-1.6-p.x)),abs(p.z-sheetZ(p.xy)+.004)-.009*thick);
}
float paperSDFOnly(vec3 p){float a,b;return paperSDF(p,a,b);}
vec3 paperNormal(vec3 p){
    vec2 e=vec2(.001,0);
    return normalize(vec3(paperSDFOnly(p+e.xyy)-paperSDFOnly(p-e.xyy),
        paperSDFOnly(p+e.yxy)-paperSDFOnly(p-e.yxy),paperSDFOnly(p+e.yyx)-paperSDFOnly(p-e.yyx)));
}
// Four strands share a pull direction but separate as their free ends untwist.
vec3 evalFibril(int id,float s,float seed,out vec3 tanDir,out float rad){
    float group=floor(float(id)*.25);
    vec3 a=hash31(group+seed+3.46), b=hash31(float(id)*1.83+seed+.37);
    float y=(group+a.x-96.)*.012+b.x*.009;
    float inset=.003+.016*b.z;
    float x=tearLineX(y,seed)-inset;

    float z=sheetZ(vec2(x,y))-.004;
    float span=(.021+.137*a.y*a.y*a.y)*(.43+.65*b.y);
    if(id%4==0) span*=.46;
    float phase=5.*a.z+2.*b.x;
    float k=phase+s*(4.+5.*b.z);
    float slope=1.5*(a.z-.5)+.72*(b.z-.5);
    float curl=.115*(sin(k)-sin(phase));
    tanDir=normalize(vec3(1.,slope+.115*(4.+5.*b.z)*cos(k),.2+.026*(4.+5.*b.z)*cos(k)));
    rad=(.00028+.00093*b.x)*(1.-.84*s)*(.84+.16*cos(2.*k));
    return vec3(x,y,z)+span*vec3(s,s*slope+curl,.2*s+.026*(sin(k)-sin(phase)));
}

vec3 raySegClosest(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 ab = b - a;
    vec3 ao = ro - a;
    float ab2 = dot(ab, ab);
    float rdab = dot(rd, ab);
    float rdao = dot(rd, ao);
    float abao = dot(ab, ao);
    float denom = max(ab2 - rdab * rdab, 1e-8);
    float u = clamp((abao - rdab * rdao) / denom, 0.0, 1.0);
    float t = max(u * rdab - rdao, 0.0);
    u = clamp((abao + t * rdab) / max(ab2, 1e-8), 0.0, 1.0);
    return vec3(length((ro + rd * t) - (a + ab * u)), t, u);
}

struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    LightRig rig;
    int mask=length(uCamPos)<.001 && uLightMask==0?7:uLightMask;
    int preset=uLightMode>0?uLightMode:uLightPreset;
    float mKey  = ((mask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((mask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((mask & 4) != 0) ? 1.0 : 0.0;
    float transBoost = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        // Front / Key (reveals matte cotton paper surface & subtle bevel shadow)
        rig.keyDir  = normalize(vec3(-0.35, 0.45, 0.82));
        rig.keyCol  = vec3(1.00, 0.96, 0.90) * 3.1 * mKey;
        rig.fillDir = normalize(vec3(0.65, 0.25, 0.65));
        rig.fillCol = vec3(0.58, 0.66, 0.82) * 0.45 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.1, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (preset == 2) {
        // Grazing / Raking (carves dramatic paper flocculation relief & fibril shadows)
        rig.keyDir  = normalize(vec3(0.96, 0.18, 0.20));
        rig.keyCol  = vec3(1.00, 0.91, 0.78) * 3.6 * mKey;
        rig.fillDir = normalize(vec3(-0.60, 0.35, 0.50));
        rig.fillCol = vec3(0.45, 0.56, 0.76) * 0.25 * mFill;
        rig.rimDir  = normalize(vec3(0.45, -0.15, -0.88));
        rig.rimCol  = vec3(1.00, 0.88, 0.70) * 0.75 * mRim;
    } else if (preset == 3) {
        // Backlit (strong warm-cream translucency through thinned deckle bevel & fibrils!)
        rig.keyDir  = normalize(vec3(0.18, 0.20, -0.96));
        rig.keyCol  = vec3(1.00, 0.92, 0.76) * (3.4 + 1.2 * transBoost) * mKey;
        rig.fillDir = normalize(vec3(-0.35, 0.40, 0.85));
        rig.fillCol = vec3(0.44, 0.54, 0.72) * 0.24 * mFill;
        rig.rimDir  = normalize(vec3(0.52, 0.15, -0.84));
        rig.rimCol  = vec3(1.00, 0.88, 0.66) * (1.4 + 0.8 * transBoost) * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.5, 0.4, 0.7));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.95, 0.88) * 3.3 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.35, 0.55));
        rig.fillCol = vec3(0.48, 0.58, 0.76) * 0.35 * mFill;
        rig.rimDir  = normalize(vec3(0.4, 0.2, -0.9));
        rig.rimCol  = vec3(1.00, 0.90, 0.74) * (1.2 * transBoost) * mRim;
    } else {
        // Hero: raking warm key + soft back-edge rim to showcase deckle & fibrils
        rig.keyDir  = normalize(vec3(0.76, 0.44, 0.48));
        rig.keyCol  = vec3(1.00, 0.94, 0.85) * 2.9 * mKey;
        rig.fillDir = normalize(vec3(-0.70, 0.32, 0.55));
        rig.fillCol = vec3(0.48, 0.58, 0.78) * 0.36 * mFill;
        rig.rimDir  = normalize(vec3(0.32, 0.18, -0.93));
        rig.rimCol  = vec3(1.00, 0.88, 0.68) * (2.2 + 1.1 * transBoost) * mRim;
    }
    float a=TAU*fract(uTime/3.)-2.51;
    if(preset!=4){
        float angle=1.32*sin(a);
        rig.keyDir.xy=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*rig.keyDir.xy;
        rig.keyDir.z*=.95+.53*cos(a);
        rig.keyDir=normalize(rig.keyDir);
    }
    return rig;
}

// Compressed mat with crossed fibres, loosening towards the rupture.
float pulp(vec2 p){
    vec2 q=p+vec2(.015*fbm2(p*32.),.016*fbm2(p*31.+12.));
    float r=0.;
    for(int i=0;i<7;i++){
        r+=vnoise2(q*vec2(86.,429.))-.5;
        q=mat2(.747,.665,-.665,.747)*q+.43;
    }
    return .53*r+fbm2(p*139.)-.5;
}
vec3 stock(vec2 p){
    float f=pulp(p);
    float t=ply(p);
    float body=fbm2(p*34.);
    return vec3(sheetZ(p)+ .00711*t+.008*body+(.00079+.0011*(1.-t))*f,t,f);
}
vec3 shade(vec2 p,vec3 mat,vec3 n,LightRig r){
    float t=mat.y;
    float ao=.67+.33*t+.095*mat.z;
    vec3 base=mix(vec3(.95,.87,.72),vec3(.8,.735,.61),t);
    vec2 offset=p-.55*r.keyDir.xy;
    float nl=max(0.,dot(n,r.keyDir))*(1.37-.94*smoothstep(.15,1.55,length(offset)));
    vec3 light=.31*r.keyCol*nl+r.fillCol*.27+.025;
    float depth=.15+t*(.74+.52*fbm2(p*8.))+.13*mat.z;
    vec3 through=exp(-vec3(2.6,3.3,4.6)*depth)*(.22+.17*uInternalLight);
    return base*light*ao+through*(r.rimCol+r.keyCol*max(-r.keyDir.z,0.));
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / max(uResolution.y, 1.0);
    vec3 ro=length(uCamPos)<.001?vec3(.1,.42,2.25):uCamPos;
    vec3 fw=normalize(uCamTarget-ro);
    vec3 rt=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    float scale=2.*tan(.5*radians(uCamFov>1.?uCamFov:34.))/(uCamMode==1?2.5:1.);
    vec3 rd=normalize(fw+scale*(rt*uv.x+cross(rt,fw)*uv.y));
    float dz=abs(rd.z)<.0001?.0001:rd.z;
    float t=-ro.z/dz;
    for(int i=0;i<5;i++) t=(sheetZ((ro+t*rd).xy)-ro.z)/dz;
    vec2 p=(ro+t*rd).xy;
    float px=max(.00001,abs(t)*scale/uResolution.y);
    LightRig r=getLightRig();
    vec2 g=(ro+rd*((-.083-ro.z)/dz)).xy;
    vec2 projected=g+.097*r.keyDir.xy/max(.46,abs(r.keyDir.z));
    float shadow=smoothstep(-.065,.095,projected.x+.44*projected.y-.057-.1*(vnoise2(vec2(projected.y*4.+4.*uSeed,7.))-.5));
    vec3 col=vec3(.018,.03,.043)*(.19+1.18*shadow)*(.6+.65*fbm2(g*4.)+.1*vnoise2(g*280.));
    float d=min(tearLineX(p.y,uSeed)-p.x,min(1.23-abs(p.y),p.x+1.6));
    float cov=t>0.?smoothstep(-px,px,d):0.;
    vec3 N=vec3(0);
    float thick=0.,alpha=0.,id=0.;
    float hit=1e5;
    if(cov>0.){
        vec3 m=stock(p);
        vec2 e=vec2(max(.00073,px*.64),0);
        N=normalize(vec3(stock(p-e).x-stock(p+e).x,stock(p-e.yx).x-stock(p+e.yx).x,2.*e.x));
        if(rd.z>0.)N=-N;
        col=mix(col,shade(p,m,N,r),cov);
        thick=.21+.79*m.y;
        hit=(sheetZ(p)-.004-sign(dz)*.009*thick-ro.z)/dz;
        id=.42-.24*m.y;
    }
    if(abs(p.x+.44*p.y)<.49){
        int mid=int(floor(p.y/.012))+96;
        for(int i=max(0,mid-28)*4;i<min(192,mid+29)*4;i++){
            vec3 tang;float radius;
            vec3 a=evalFibril(i,0.,uSeed,tang,radius);
            if(distance(p,a.xy)>.34)continue;
            float best=1e4,s=0.,depth=0.;
            for(int j=1;j<=13;j++){
                vec3 b=evalFibril(i,float(j)/13.,uSeed,tang,radius);
                vec3 res=raySegClosest(ro,rd,a,b);
                if(res.x<best){best=res.x;depth=res.y;s=(float(j-1)+res.z)/13.;}
                a=b;
            }
            if(best>px+.002||depth>hit)continue;
            evalFibril(i,s,uSeed,tang,radius);
            float c=(1.-smoothstep(radius-.71*px,radius+.71*px,best))*min(1.,2.*radius/px);
            float scatter=sqrt(max(0.,1.-dot(tang,r.keyDir)*dot(tang,r.keyDir)));
            vec3 fc=vec3(.97,.86,.69)*(.21*scatter*r.keyCol+.12*r.rimCol+.23*r.fillCol+.03)*(.57+.43*s);
            col=mix(col,fc,c);
            alpha+=c*(1.-alpha);
            if(c>.35){N=tang;id=.71+.26*hash11(float(i));}
        }
    }
    if(uDebugMode==1)col=.5+.5*N;
    else if(uDebugMode==2)col=id>0.?.5+.45*cos(TAU*(id+vec3(0,.33,.67))):vec3(.04);
    else if(uDebugMode==3)col=vec3(thick,cov*(1.-thick),alpha);
    else col=pow(acesToneMap(max(vec3(0),col*(uExposure>.05?uExposure:1.))),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}
