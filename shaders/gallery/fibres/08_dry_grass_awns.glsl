#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-08-dry-grass-awns
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

// =============================================================================
// 08 · dryGrassAwns — Irregular dry grass seed clusters with bent stiff awns
// =============================================================================
// Physical & literature grounding:
//   - Architecture: Dried wild-oat / needlegrass (Avena / Stipa-like) panicle
//     culm bearing 12 irregular overlapping papery spikelet husks (glumes &
//     lemmas) and 44 sparse, stiff, silica-sheathed awns. Each awn roots
//     directly inside a spikelet lemma, rises as a stiff lower column, then
//     breaks at a geniculate knee bend into a slender tapered upper subule.
//   - Primary references:
//     * Elbaum et al. (2007), "The Role of Wheat Awns in the Seed Dispersal
//       Unit", Science 316 — hygroscopic awn column, geniculate bend & silica
//       epidermal stiffness.
//     * Marschner et al. (2003), ACM TOG — cylindrical R/TT scattering lobes
//       adapted for waxy silica-cuticle plant bristles (eta ~ 1.52).
//     * Artiukh (2026), Cocoon notes — minimum-1-pixel energy-preserving
//       ribbon coverage for orbit-stable silhouettes.
//
// Optical approximations (explicit):
//   - Waxy silica epidermis on dry grass awns produces a strong grazing rim
//     highlight and warm golden forward-scattered TT glow; modeled analytically
//     with cylindrical Fresnel R + forward TT + warm straw diffuse.
//   - Spikelet husks (glumes/lemmas) use an analytic translucent papery wrap
//     and thin-edge backlight transmission rather than subsurface path tracing.
//   - Visibility against tapered spikelet envelopes and local fold occlusion.
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen;
// Documented entry points:
//   vec3  culmCenter(float y)
//   void  spikeletPose(int idx, float seed, out vec3 root, out vec3 tip, out vec3 dir, out float rad)
//   float clusterSDF(vec3 p, out int hitPart, out float huskU)
//   vec3  evalAwn(int id, float s, float seed, out vec3 tangent, out float rad)
//   vec3  shadeAwn(vec3 p, vec3 T, vec3 V, float strawVar, float sh, LightRig rig)
//
// Supported uniform controls:
//   uResolution, uTime, uCamPos, uCamTarget, uCamFov,
//   uLightPreset (0=Hero, 1=Front/Key, 2=Grazing, 3=Backlit, 4=Custom),
//   uLightDir, uInternalLight (backlit/rim accent), uExposure, uLightMask,
//   uSeed, uDebugMode (0=Beauty, 1=Tangent/Normal, 2=Component/Awn ID, 3=Coverage/Rim)
// =============================================================================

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
const int   NUM_SPIKELETS = 12;
const int   NUM_AWNS      = 44;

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
float vnoise3(vec3 p) {
    vec3 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n = i.x + i.y * 57.0 + i.z * 113.0;
    return mix(
        mix(mix(hash11(n + 0.0),   hash11(n + 1.0),   f.x),
            mix(hash11(n + 57.0),  hash11(n + 58.0),  f.x), f.y),
        mix(mix(hash11(n + 113.0), hash11(n + 114.0), f.x),
            mix(hash11(n + 170.0), hash11(n + 171.0), f.x), f.y), f.z);
}

float phase;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float gust(float t){return sin(t)+.23*sin(2.*t+.4);}
vec3 culmCenter(float y){
    float h=y+.85;
    return vec3(.058*h*h,y,.035*sin(h*3.));
}
void spikeletPose(int idx,float seed,out vec3 root,out vec3 tip,out vec3 dir,out float rad){
    float i=float(idx),f=i/11.;
    vec3 r=hash31(4.13*i+seed*13.7+2.5);
    float y=-.448+.665*f+.027*(r.x-.5);
    float az=i*2.4+.78*(r.y-.5)+.32;
    root=culmCenter(y);
    float spread=(.79-.48*f)*(.72+.54*r.z);
    dir=normalize(vec3(.09+cos(az)*spread,1.,sin(az)*spread));
    tip=root+dir*(.305-.085*f)*(.87+.26*r.x);
    rad=(.032-.009*f)*(.85+.27*r.y);
}
vec3 flank(vec3 d){return normalize(cross(d,vec3(.15,0.,1.)));}
vec3 awnNode(int id,int node,float seed,vec3 a,vec3 b,vec3 d,float w){
    float j=float(id/12),i=float(id);
    vec3 r=hash31(i*2.71+seed*19.3+4.1),v=hash31(i*6.13+seed*11.9+8.7);
    vec3 side=flank(d);
    vec3 foot=mix(a,b,.84-.105*j);
    float len=(.38+.31*r.y)*(1.-.145*j);
    vec3 bias=normalize(d+vec3(.08,.16,0.)+(r-.5)*.25+side*(j-1.3)*.154);
    vec3 knee=foot+bias*len*.42;
    vec3 axis=normalize(cross(bias,vec3(v.x-.5,.04,v.y-.5)));
    float bend=.24+.52*v.z;
    vec3 upper=normalize(bias*cos(bend)+axis*sin(bend)+vec3(.078*gust(phase-.75-r.z),-.065,0.));
    if(node==0)return foot;
    if(node==1)return knee;
    float t=float(node-1)/4.;
    return knee+len*.58*t*(upper+(1.-t)*vec3(-.033,.093,.028));
}
vec3 evalAwn(int id,float s,float seed,out vec3 tangent,out float rad){
    vec3 a,b,d;float w;spikeletPose(id%12,seed,a,b,d,w);
    float q=s<.42?s/.42:1.+4.*(s-.42)/.58;
    int k=min(4,int(q));
    vec3 p=awnNode(id,k,seed,a,b,d,w),e=awnNode(id,k+1,seed,a,b,d,w);
    tangent=normalize(e-p);rad=.0025*(1.-.95*s);
    return mix(p,e,q-float(k));
}
float clusterSDF(vec3 p,out int hitPart,out float huskU){
    huskU=clamp(p.y,-1.8,.22);hitPart=0;
    float best=distance(p,culmCenter(huskU))-.011;
    for(int i=0;i<12;i++){
        vec3 a,b,d;float w;spikeletPose(i,uSeed,a,b,d,w);
        float u=clamp(dot(p-a,d)/length(b-a),0.,1.);
        float dist=length(p-mix(a,b,u))-w*sin(PI*u);
        if(dist<best){best=dist;hitPart=i+1;huskU=u;}
    }
    return best;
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
    vec3 diff = (ro + rd * t) - (a + ab * u);
    return vec3(length(diff), t, u);
}

struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    LightRig rig;
    int preset=uLightMode>1?uLightMode:uLightPreset;
    float mKey  = (((uLightMask==0 && length(uCamPos)==0.?7:uLightMask) & 1) != 0) ? 1.0 : 0.0;
    float mFill = (((uLightMask==0 && length(uCamPos)==0.?7:uLightMask) & 2) != 0) ? 1.0 : 0.0;
    float mRim  = (((uLightMask==0 && length(uCamPos)==0.?7:uLightMask) & 4) != 0) ? 1.0 : 0.0;
    float rimBoost = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        // Front / Key
        rig.keyDir  = normalize(vec3(0.42, 0.55, 0.72));
        rig.keyCol  = vec3(1.00, 0.94, 0.84) * 3.1 * mKey;
        rig.fillDir = normalize(vec3(-0.70, 0.28, 0.65));
        rig.fillCol = vec3(0.48, 0.60, 0.82) * 0.48 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.2, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (preset == 2) {
        // Grazing / Raking: strong golden-white grazing highlight along stiff awns & chaff ribs
        rig.keyDir  = normalize(vec3(0.95, 0.18, 0.24));
        rig.keyCol  = vec3(1.00, 0.88, 0.68) * 3.8 * mKey;
        rig.fillDir = normalize(vec3(-0.65, 0.30, 0.65));
        rig.fillCol = vec3(0.40, 0.54, 0.76) * 0.28 * mFill;
        rig.rimDir  = normalize(vec3(-0.88, 0.18, -0.44));
        rig.rimCol  = vec3(1.00, 0.92, 0.76) * 0.85 * mRim;
    } else if (preset == 3) {
        // Backlit: late-afternoon golden-hour glow through awns and papery glume margins
        rig.keyDir  = normalize(vec3(-0.22, 0.34, -0.91));
        rig.keyCol  = vec3(1.00, 0.88, 0.66) * (3.4 + 1.4 * rimBoost) * mKey;
        rig.fillDir = normalize(vec3(0.35, 0.32, 0.88));
        rig.fillCol = vec3(0.45, 0.56, 0.78) * 0.28 * mFill;
        rig.rimDir  = normalize(vec3(0.38, 0.22, -0.90));
        rig.rimCol  = vec3(1.00, 0.94, 0.80) * (1.6 + 0.9 * rimBoost) * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.45, 0.5, 0.7));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.94, 0.84) * 3.3 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.32, 0.60));
        rig.fillCol = vec3(0.46, 0.58, 0.80) * 0.36 * mFill;
        rig.rimDir  = normalize(vec3(-ld.x * 0.5, 0.32, -0.85));
        rig.rimCol  = vec3(1.00, 0.92, 0.76) * (1.3 * rimBoost) * mRim;
    } else {
        // Hero: warm low-angle side key + crisp opposite rim for golden-hour grass grazing highlight
        rig.keyDir  = normalize(vec3(0.68, 0.42, 0.60));
        rig.keyCol  = vec3(1.00, 0.91, 0.76) * 2.9 * mKey;
        rig.fillDir = normalize(vec3(-0.72, 0.28, 0.62));
        rig.fillCol = vec3(0.45, 0.58, 0.80) * 0.38 * mFill;
        rig.rimDir  = normalize(vec3(-0.42, 0.36, -0.83));
        rig.rimCol  = vec3(1.00, 0.93, 0.80) * (2.6 + 1.2 * rimBoost) * mRim;
    }
    return rig;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec3 ro,rd;
float px;
LightRig rig;
float shadow(vec3 p,vec3 l){
    float sh=1.;
    for(int i=0;i<12;i++){
        vec3 a,b,d;float w;spikeletPose(i,uSeed,a,b,d,w);
        vec3 h=raySegClosest(p,l,a,b);
        float r=w*sin(PI*h.z);
        sh=min(sh,mix(1.,smoothstep(-.008,.008+.13*h.y,h.x-r),smoothstep(.008,.038,h.y)));
    }
    return .17+.83*sh;
}
vec3 shadeAwn(vec3 p,vec3 T,vec3 V,float strawVar,float sAlong,LightRig lights){
    vec3 pigment=mix(vec3(.16,.067,.023),vec3(.78,.54,.26),.28*strawVar+.72*sAlong);
    float glint=dot(T,lights.rimDir+V);
    float sh=shadow(p,lights.rimDir);
    return pigment*(lights.keyCol*.19+lights.fillCol*.4+lights.rimCol*sh*(.24+.56*exp(-12.*glint*glint)));
}
vec4 front,behind;vec3 solid;float solidZ;
float z1,z2;
void layer(float t,float cov,vec3 c,vec3 n,float id,bool hair){
    if(uDebugMode==1)c=.5+.5*n;
    if(uDebugMode==2)c=.5+.45*cos(id*4.1+vec3(0.,2.,4.));
    if(uDebugMode==3)c=vec3(hair?cov:0.,hair?0.:.4,.15);
    if(cov>.995 && t<solidZ){solid=c;solidZ=t;}
    if(t<z1){behind=front;z2=z1;front=vec4(c,cov);z1=t;}
    else if(t<z2){behind=vec4(c,cov);z2=t;}
}
void straw(vec3 a,vec3 b,float w,float endW,float id,int kind,float start,float stop){
    vec3 h=raySegClosest(ro,rd,a,b);
    float u=h.z,pix=px*h.y;
    if(h.x>w+pix || h.y<.001 || h.y>z2+w)return;
    float r=mix(w,endW,u);
    if(kind==1)r=w*(.085*(1.-u)+sin(PI*(u+.12*sin(PI*u)))*(1.-.32*u));
    float filterW=(kind==2?1.02:.78)*pix;
    float cov=smoothstep(-filterW,filterW,h.x+r)-smoothstep(-filterW,filterW,h.x-r);
    if(cov<.001)return;
    vec3 T=normalize(b-a),V=-rd;
    float depth=sqrt(max(0.,r*r-h.x*h.x));
    float t=h.y-depth;
    vec3 p=ro+t*rd;
    float rand=hash11(id*3.19+2.);
    if(kind==2){
        float along=mix(start,stop,u);
        vec3 c=shadeAwn(p,T,V,rand,along,rig);
        float x=dot(p-a,normalize(cross(T,V)+vec3(1.e-7)))/max(r,.0001);
        float torsion=sin(54.*along+rand*17.+x*3.);
        float core=1.-smoothstep(.24,.56,along);
        float edge=mix(.25,smoothstep(.35,1.,abs(x)),smoothstep(.65,1.8,r/pix));
        c*=mix(vec3(1.),vec3(.38,.25,.17),core)*(.75+.22*torsion*core+.58*edge);
        c+=rig.rimCol*vec3(.32,.22,.105)*edge*(.35+.65*along);
        if(id<40.)c*=.45+.35*along;
        layer(t,cov,c,T,id,true);return;
    }
    vec3 q=p-mix(a,b,u);
    vec3 N=normalize(q-T*dot(q,T)+V*.00001);
    vec3 side=flank(T),across=cross(T,side);
    float ang=atan(dot(N,across),dot(N,side)+.00001);
    float v=kind==1?u:p.y;
    float ribs=ang*8.+rand*17.+v*(rand-.5)*4.;
    float crease=pow(.5+.5*cos(ribs+.4*sin(ang*4.)),4.);
    float stain=vnoise3(vec3(9.*cos(ang),9.*sin(ang),v*7.+id));
    float frost=smoothstep(.64,.91,stain);
    float specks=vnoise3(vec3(66.*cos(ang),66.*sin(ang),v*164.+id));
    float micro=vnoise3(vec3(42.*cos(ang),42.*sin(ang),v*21.+id));
    float grain=.13*sin(ribs)+.22*(micro-.5)+.078*cos(ribs*3.);
    N=normalize(N+.17*cos(ribs)*cross(T,N)+T*(kind==1?.28*(u-.5):0.));
    vec3 base=mix(vec3(.19,.076,.024),vec3(.75,.5,.23),clamp(rand*.31+.78*v,0.,1.));
    if(kind==0)base=vec3(.41,.277,.097);
    float scale=kind==1?1.:.3;
    base*=1.+grain+scale*(.24*crease-.24+.44*(stain-.5)+.42*(specks-.5));
    base*=mix(vec3(1.),vec3(.35,.19,.125),scale*frost);
    if(kind==1 && int(id)%3==2)base*=vec3(.56,.41,.36);
    if(kind==0){
        float collar=exp(-abs(v+.505)*98.);
        base*=vec3(.77,.8,.68)*(1.-.8*collar);
        base*=.35+.65*smoothstep(.40,.53,-v);
    }
    float sh=shadow(p,rig.keyDir);
    float rim=1.-max(0.,dot(N,V));
    vec3 c=base*(rig.keyCol*(.04+.34*max(0.,dot(N,rig.keyDir)))*sh+rig.fillCol*.26+
       rig.rimCol*(.055+.39*rim*rim+.16*max(0.,dot(rig.rimDir,N)))*shadow(p,rig.rimDir));
    c*=.54+.64*max(0.,dot(N,rig.keyDir))+.17*sh;
    float flash=max(0.,dot(N,normalize(V+rig.keyDir+vec3(.0001))));
    c+=rig.keyCol*.11*sh*pow(flash,27.)*(.5+specks);
    if(kind==0){
        float shade=1.;
        for(int rootIdx=0;rootIdx<12;rootIdx++){
            vec3 root,tip,axis;float width;spikeletPose(rootIdx,uSeed,root,tip,axis,width);
            vec3 off=p-root;
            shade=min(shade,smoothstep(.006,.033,length(off-axis*clamp(dot(off,axis),0.,.052))));
        }
        c*=.34+.66*shade;
    }
    if(kind==1){
        c+=base*rig.keyCol*(.08+.55*u+.35*rim)*max(0.,-dot(V,rig.keyDir))*sh;
        c+=base*rig.rimCol*(.19*crease+.68*pow(rim,3.))*(.12+u);
        c*=.17+.83*smoothstep(0.,.48,u);
    }
    layer(t,cov,c,N,id,false);
}
vec3 meadow(vec2 uv){
    vec3 p=vec3(uv*3.,8.12);
    float m=vnoise3(p)+.47*vnoise3(2.36*p)+.21*vnoise3(5.4*p);
    vec3 fog=mix(vec3(.006,.014,.018),vec3(.112,.117,.051),smoothstep(.44,1.66,m))*(.68+.52*uv.y);
    for(int i=0;i<38;i++){
        vec3 r=hash31(7.4*float(i)+3.1);
        float y=uv.y+.65, h=r.z*1.15+.12;
        float x=uv.x+1.-2.*r.x-y*(.75*r.y-.16+.025*gust(phase-3.*r.z))-.16*y*y;
        float blur=.022+.052*r.x;
        float stalk=exp(-x*x/(blur*blur))*(1.-smoothstep(h-blur,h+blur,y));
        float spray=0.;
        for(int j=0;j<6;j++){
            vec3 g=hash31(float(i*6+j)+12.);
            vec2 q=vec2(x-.12*(g.x-.5),y-h+.23*g.y);
            spray+=1.-smoothstep(.34*blur,1.3*blur,length(q));
        }
        fog+=vec3(1.,.68,.27)*(.032*stalk+.024*spray)*r.y*r.y;
    }
    return fog;
}
void main(){
    phase=TAU*fract(uTime/3.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    ro=length(uCamPos)>.001?uCamPos:vec3(.15,.25,2.55);
    vec3 target=length(uCamPos)>.001?uCamTarget:vec3(0,.1,0);
    float f=2.*tan(radians(uCamFov>1.?uCamFov:35.)*.5);
    if(uCamMode==1){target+=vec3(-.176,-.16,0.);f*=.403;}
    vec3 fw=normalize(target-ro);
    vec3 rt=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    rd=normalize(fw+f*(rt*uv.x+cross(rt,fw)*uv.y));px=f/uResolution.y;
    mat2 inv=turn(.79+.060*gust(phase));
    ro.xy=inv*(ro.xy-vec2(-.995,-.815))+vec2(0.,-1.18);
    rd.xy=inv*rd.xy;
    rig=getLightRig();
    if(uLightMode==2 || uLightPreset==2)rig.fillCol*=2.6;
    rig.keyDir.xy=inv*rig.keyDir.xy;rig.rimDir.xy=inv*rig.rimDir.xy;
    vec3 bg=meadow(uv);
    solid=bg;solidZ=102.;z1=100.;z2=101.;front=behind=vec4(bg,0.);
    for(int i=0;i<20;i++){
        float y=-1.78+.1*float(i);
        float collar=.0023*exp(-abs(y+.48)*49.);
        straw(culmCenter(y),culmCenter(y+.1),.009-.005*y+collar,.009-.005*(y+.1)+.0023*exp(-abs(y+.58)*49.),0.,0,0.,1.);
    }
    for(int i=0;i<12;i++){
        vec3 a,b,d;float w;spikeletPose(i,uSeed,a,b,d,w);
        vec3 side=flank(d);
        for(int j=-1;j<=1;j++){
            float l=float(j);
            float id=float(3*i+j+2);
            vec3 r=hash31(id+19.);
            vec3 tip=b+(side*(.58+1.52*r.x)+cross(d,side)*(r.z-.5)*2.)*l*w+d*abs(l)*(.116*r.y-.061);
            straw(a,tip,w*(1.-(.25+.26*r.z)*abs(l)),0.,id,1,0.,1.);
            vec3 test=raySegClosest(ro,rd,a,tip);
            if(test.x<.132){
                for(int k=0;k<15;k++){
                    vec3 g=hash31(17.31*id+float(k)*5.4);
                    float az=g.x*TAU;
                    vec3 outDir=side*cos(az)+cross(d,side)*sin(az);
                    float u=.10+.68*g.y;
                    vec3 foot=mix(a,tip,u)+outDir*w*(.31-.13*abs(l))*sin(PI*u);
                    vec3 end=foot+(tip-a)*(.13+.41*g.z)+outDir*w*(.48+.97*g.y);
                    straw(foot,end,.00084,.000066,id+g.x,2,.56,1.);
                }
            }
        }
        for(int j=0;j<4;j++){
            int id=i+12*j;if(id>=44)break;
            vec3 prev=awnNode(id,0,uSeed,a,b,d,w);
            float s=0.,r=.00265-.00032*float(j);
            for(int k=1;k<=5;k++){
                vec3 point=awnNode(id,k,uSeed,a,b,d,w);
                float t=.42+.145*float(k-1);
                straw(prev,point,r*(1.-.93*s),r*(1.-.93*t),float(id+40),2,s,t);
                prev=point;s=t;
            }
        }
    }
    vec3 c=mix(mix(solid,behind.rgb,behind.a),front.rgb,front.a);
    if(uDebugMode==0)c=pow(acesToneMap(max(c,vec3(.003))*(uExposure>.05?uExposure:1.)),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
