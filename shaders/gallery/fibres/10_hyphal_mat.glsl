#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-10-hyphal-mat
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

precision highp int;
// Hyphal mat | oblique microscopy of a septate network
uniform int uLightMode;
uniform int uCamMode;
uniform float uOpen;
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

float hash12(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
vec3 hash33(vec3 q) {
    q = fract(q * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.xxy + q.yxx) * q.zyx);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

mat2 rotate(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Each lane carries an unbroken leader. The height varies independently
// of its lateral drift. Daughter origins sample this same centreline.
vec3 nodePos(vec2 ij,int layer,float seed){
    float x=ij.x, lane=ij.y;
    vec3 h=hash33(vec3(lane,layer,seed+1.5));
    float z=(lane+h.x*.59+.19)*.216;
    float y=.09-.106*float(layer)+.11*(h.z-.5);
    return vec3(x,y+.039*sin(7.*x+28.*h.x),z+.062*sin(6.*x+24.*h.y)+.021*sin(14.*x+42.*h.z));
}
vec3 distort(vec3 p){
    return p+.032*sin(8.*p.zxy+4.*p.yzx)+.007*sin(23.*p.yzx-9.*p.xyz)+.0024*sin(51.*p.zxy+31.*p.yzx);
}
float hyphalSDF(vec3 p,out int layerId,out vec3 tanDir,out float septaMask){
    p=distort(p);
    float d=1.;
    layerId=0; tanDir=vec3(1,0,0); septaMask=0.;
    for(int l=0;l<5;l++){
        float level=.09-.106*float(l);
        float bound=abs(p.y-level)-.18;
        if(bound>d+.01)continue;
        if(bound>.08){d=min(d,bound);continue;}
        mat2 m=rotate(float(l)*2.12-1.04);
        vec3 q=p;q.xz=m*p.xz;
        for(int j=-2;j<=2;j++){
            float lane=floor(q.z/.216)+float(j);
            vec3 h=hash33(vec3(lane,l,uSeed+1.5));
            if(abs(q.z-(lane+.5)*.216)>.49)continue;
            float r=(.007+.009*h.y)/(1.+.16*float(l));
            vec3 c=nodePos(vec2(q.x,lane),l,uSeed);
            vec3 t=vec3(1.,.273*cos(7.*q.x+28.*h.x),.372*cos(6.*q.x+24.*h.y)+.294*cos(14.*q.x+42.*h.z));
            float u=dot(q-c,t)/dot(t,t);
            float arc=q.x+u;
            float sep=pow(max(0.,cos(arc*(32.+17.*h.z)+32.*h.x+.54*sin(12.*arc))),65.);
            float a=length(q-c-u*t)-r*(1.+.063*sin(72.*arc+h.x*53.)-.042*sep);
            if(a<d){layerId=l+1;tanDir=normalize(t);septaMask=sep;}
            d=smin(d,a,.006);
            float k=floor(q.x/.32-h.y+.5);
            for(int i=-1;i<=1;i++){
                float cell=k+float(i);
                vec3 b=hash33(vec3(cell+1.2,lane+6.4,float(l)+uSeed));
                float x=.32*(cell+h.y+.62*(b.x-.5));
                if(abs(x-q.x)>.46)continue;
                vec3 root=nodePos(vec2(x,lane),l,uSeed);
                float side=b.y<.5?-1.:1.;
                vec3 tip=root+vec3(.08+.186*b.z,.136*(b.x-.55),side*(.082+.138*b.x));
                bool join=b.z>.69;
                if(join)tip=nodePos(vec2(tip.x,lane+side),l,uSeed);
                if(b.z<.15 && l<4){
                    mat2 rel=rotate(2.12);
                    vec2 next=rel*tip.xz;
                    tip=nodePos(vec2(next.x,floor(next.y/.216)),l+1,uSeed);
                    tip.xz=transpose(rel)*tip.xz;
                    if(abs(tip.x-x)>.39 || abs(tip.z-(lane+.5)*.216)>.417)
                        tip=nodePos(vec2(x+.15,lane+side),l,uSeed);
                    join=true;
                }
                vec3 ab=tip-root;
                float v=clamp(dot(q-root,ab)/dot(ab,ab),0.,1.);
                vec3 bend=vec3(-.018,.045*(b.z-.42),.047*(b.y-.5));
                vec3 ct=root+ab*v+bend*(4.*v*(1.-v));
                vec3 slope=ab+4.*bend*(1.-2.*v);
                v=clamp(v+dot(q-ct,slope)/max(.00001,dot(slope,slope)),0.,1.);
                ct=root+ab*v+bend*(4.*v*(1.-v));
                float radius=r*mix(.78,join?.72:.28,smoothstep(.36,1.,v));
                float wall=pow(max(0.,cos(v*length(ab)*43.+b.y*7.)),54.);
                float sd=length(q-ct)-radius*(1.-.035*wall);
                if(sd<d){layerId=l+1;tanDir=normalize(ab+4.*bend*(1.-2.*v));septaMask=wall;}
                d=smin(d,sd,.007);
                // A younger secondary fork diverges partway along long laterals.
                if(b.z>.46 && b.y>.23 && length(ab)>.165){
                    float f=.38+.31*b.x;
                    vec3 fork=root+ab*f+bend*(4.*f*(1.-f));
                    vec3 axis=vec3(ab.x*.47+ab.z*.42, .081*(b.x-.54), ab.z*.42-ab.x*.47);
                    axis*=min(1.,.123/max(.0001,length(axis)));
                    if(abs(fork.x+axis.x-x)>.415 || abs(fork.z+axis.z-(lane+.5)*.216)>.45)continue;
                    float w=clamp(dot(q-fork,axis)/max(.0001,dot(axis,axis)),0.,1.);
                    vec3 offset=q-fork-w*axis;
                    offset.y+=.052*w*(1.-w);
                    float twig=length(offset)-r*mix(.51,.235,w*w);
                    if(twig<d){layerId=l+1;tanDir=normalize(axis);septaMask=0.;}
                    d=smin(d,twig,.004);
                }
            }
        }
        if(layerId==l+1)tanDir.xz=transpose(m)*tanDir.xz;
    }
    return d;
}
float hyphalSDFOnly(vec3 p){int id;vec3 t;float s;return hyphalSDF(p,id,t,s);}
vec3 hyphalNormal(vec3 p){
    const vec2 k=vec2(1,-1);float e=.00065;
    return normalize(k.xyy*hyphalSDFOnly(p+k.xyy*e)+k.yyx*hyphalSDFOnly(p+k.yyx*e)+
                     k.yxy*hyphalSDFOnly(p+k.yxy*e)+k.xxx*hyphalSDFOnly(p+k.xxx*e));
}

struct LightRig {
    vec3  keyDir;   vec3 keyCol;
    vec3  fillDir;  vec3 fillCol;
    vec3  transDir; vec3 transCol; // transmitted condenser light from below/behind
    float transBg;                 // brightfield condenser glow visible through pores
};

LightRig getLightRig() {
    LightRig rig;
    int preset=uLightMode>=2 ? uLightMode:uLightPreset;
    int mask=uLightMask==0 && length(uCamPos)==0. ? 7:uLightMask;
    float mKey  = ((mask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((mask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((mask & 4) != 0) ? 1.0 : 0.0;
    float transBoost = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        // Front / Key (epi-illumination from above-front)
        rig.keyDir   = normalize(vec3(0.35, 0.78, 0.52));
        rig.keyCol   = vec3(1.00, 0.97, 0.92) * 3.1 * mKey;
        rig.fillDir  = normalize(vec3(-0.65, 0.55, 0.45));
        rig.fillCol  = vec3(0.55, 0.68, 0.85) * 0.48 * mFill;
        rig.transDir = normalize(vec3(0.0, -0.92, -0.38));
        rig.transCol = vec3(0.0);
        rig.transBg  = 0.0;
    } else if (preset == 2) {
        // Grazing / Raking (low-angle oblique light carves top surface relief & septa)
        rig.keyDir   = normalize(vec3(0.95, 0.24, 0.18));
        rig.keyCol   = vec3(1.00, 0.92, 0.78) * 3.8 * mKey;
        rig.fillDir  = normalize(vec3(-0.70, 0.30, 0.45));
        rig.fillCol  = vec3(0.40, 0.54, 0.78) * 0.22 * mFill;
        rig.transDir = normalize(vec3(0.0, -0.95, -0.30));
        rig.transCol = vec3(0.0);
        rig.transBg  = 0.0;
    } else if (preset == 3) {
        // Transmitted / Backlit (condenser light from beneath reveals depth gradient & chitin walls)
        rig.keyDir   = normalize(vec3(0.20, 0.70, 0.68));
        rig.keyCol   = vec3(0.85, 0.92, 1.00) * 0.35 * mKey;
        rig.fillDir  = normalize(vec3(-0.40, 0.50, 0.75));
        rig.fillCol  = vec3(0.45, 0.58, 0.76) * 0.18 * mFill;
        rig.transDir = normalize(vec3(0.0, -0.94, -0.34));
        rig.transCol = vec3(1.00, 0.93, 0.76) * (3.6 + 1.8 * transBoost) * mRim;
        rig.transBg  = (0.32 + 0.22 * transBoost) * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.5, 0.6, 0.6));
        rig.keyDir   = ld;
        rig.keyCol   = vec3(1.00, 0.95, 0.88) * 3.2 * mKey;
        rig.fillDir  = normalize(vec3(-ld.x, 0.45, 0.55));
        rig.fillCol  = vec3(0.46, 0.60, 0.80) * 0.34 * mFill;
        rig.transDir = normalize(vec3(0.0, -0.94, -0.34));
        rig.transCol = vec3(1.00, 0.92, 0.76) * (1.8 * transBoost) * mRim;
        rig.transBg  = 0.14 * transBoost * mRim;
    } else {
        // Hero: oblique raking key + subtle transmitted under-glow to show 3D porous depth
        rig.keyDir   = normalize(vec3(0.76, 0.48, 0.44));
        rig.keyCol   = vec3(1.00, 0.96, 0.89) * 2.9 * mKey;
        rig.fillDir  = normalize(vec3(-0.68, 0.45, 0.55));
        rig.fillCol  = vec3(0.44, 0.62, 0.84) * 0.38 * mFill;
        rig.transDir = normalize(vec3(0.0, -0.92, -0.38));
        rig.transCol = vec3(1.00, 0.90, 0.72) * (1.8 + 1.1 * transBoost) * mRim;
        rig.transBg  = 0.09 * transBoost * mRim;
    }
    if(preset==0){
        float a=TAU*fract(uTime/3.)-2.1;
        rig.keyDir=normalize(vec3(cos(a),.54+.25*sin(a),sin(a)));
        rig.transBg*=.09;
    }
    return rig;
}

float hyphalShadow(vec3 p, vec3 L) {
    float t = 0.012;
    float res = 1.0;
    for (int i = 0; i < 18; i++) {
        float d = hyphalSDFOnly(p + L * t);
        if (d < 0.0008) return 0.05;
        res = min(res, 11.0 * d / t);
        t += clamp(d, 0.012, 0.10);
        if (t > 0.85) break;
    }
    return clamp(res, 0.05, 1.0);
}

float hyphalAO(vec3 p, vec3 N) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.012 * float(i) * float(i);
        float d = hyphalSDFOnly(p + N * h);
        occ += (h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.4 * occ, 0.10, 1.0);
}

// Local optical thickness probe along transmitted condenser direction (for Beer-Lambert attenuation)
float hyphalThickness(vec3 p, vec3 Ltrans) {
    float thick = 0.0;
    for (int i = 1; i <= 4; i++) {
        float s = 0.022 * float(i);
        float d = hyphalSDFOnly(p + Ltrans * s);
        thick += (1.-smoothstep(-.012,.025,d));
    }
    return thick * 0.25; // 0 = thin/open below, 1 = dense overlapping stack
}

// Tissue fixed granularity. Project slightly inwards for lumen inclusions.
float grains(vec3 p){
    vec3 a=floor(p), f=p-a;
    f=f*f*(3.-2.*f);
    vec2 ij=a.xy+a.z*vec2(23,47);
    vec2 k=ij+vec2(23,47);
    return mix(mix(mix(hash12(ij),hash12(ij+vec2(1,0)),f.x),
                   mix(hash12(ij+vec2(0,1)),hash12(ij+1.),f.x),f.y),
               mix(mix(hash12(k),hash12(k+vec2(1,0)),f.x),
                   mix(hash12(k+vec2(0,1)),hash12(k+1.),f.x),f.y),f.z);
}

vec3 shadeHypha(vec3 p, vec3 N, vec3 T, vec3 V, int layerId, float septa, LightRig rig, float ao) {
    // Depth gradient from top stratum (+0.18) down to deep mat (-0.28)
    float depthFrac = clamp((p.y + 0.28) / 0.46, 0.0, 1.0); // 1 = top surface, 0 = deep base

    // Translucent chitin cell-wall albedo (pure diffuse colour; septa slightly denser/warmer)
    vec3 topTint  = vec3(.84,.79,.61);
    vec3 deepTint = vec3(.05,.26,.36);
    vec3 albedo = mix(deepTint, topTint, depthFrac);
    albedo = mix(albedo, vec3(0.62, 0.50, 0.36), septa * 0.45);

    float nv = max(dot(N, V), 0.01);
    float F = 0.045 + 0.955 * pow(1.0 - nv, 5.0);

    float dust=grains(p*423.);
    float cloud=grains(p*105.);
    float edge=1.-smoothstep(.26,.88,nv);
    float centre=1.-edge;
    vec3 interior=p-.009*V*nv;
    vec3 grid=interior*93.;
    vec3 bead=fract(grid)-.5+.38*(hash33(floor(grid))-.5);
    float radius=.09+.18*hash12(floor(grid).xy+floor(grid.z)*13.);
    float dist=length(bead)/radius;
    float core=(1.-smoothstep(.48,1.23,dist))*centre;
    float glint=(1.-smoothstep(.16,.64,length(bead/radius-.44*rig.keyDir)))*centre;
    albedo*= (.34+.62*edge+.42*cloud+.22*(dust-.5))*(1.-.55*core);
    albedo=mix(albedo,vec3(.89,.42,.11),core*.56);
    vec3 col = vec3(0.0);

    // 1. Epi / Raking Key Light
    if (dot(rig.keyCol, rig.keyCol) > 1e-6) {
        vec3 L = rig.keyDir;
        float sh = hyphalShadow(p + N * 0.004, L);
        float nl = max(dot(N, L), 0.0);
        float wrap = clamp((dot(N, L) + 0.28) / 1.28, 0.0, 1.0);
        vec3 H = normalize(L + V + vec3(1e-6));
        float nh = max(dot(N, H), 0.0);
        // Smooth moist chitin specular + cylindrical tangent sheen
        float spec = pow(nh, 42.0) * (0.17 + 0.52 * F) * nl;
        float th = dot(T, H);
        float tanSheen = pow(sqrt(max(1.0 - th * th, 0.0)), 18.0) * 0.14 * nl;

        // Strong depth falloff for raking light (illuminates top topography cleanly)
        float depthAtten = mix(0.06, 1.0, depthFrac*depthFrac);
        col += (albedo * (mix(nl, wrap, 0.35) / PI) * ao + vec3(spec*(.42+dust) + tanSheen*.32 + glint*.14)) * rig.keyCol * sh * depthAtten;
    }

    // 2. Soft Fill Light
    if (dot(rig.fillCol, rig.fillCol) > 1e-6) {
        vec3 L = rig.fillDir;
        float wrap = clamp((dot(N, L) + 0.35) / 1.35, 0.0, 1.0);
        float depthAtten = mix(0.28, 1.0, depthFrac);
        col += albedo * (wrap / PI) * ao * rig.fillCol * depthAtten;
    }

    // 3. Transmitted Condenser Light (from below/behind the porous mat)
    if (dot(rig.transCol, rig.transCol) > 1e-6) {
        float thick = hyphalThickness(p, rig.transDir);
        // Beer-Lambert optical absorption: thin walls & open pores transmit bright amber-ivory;
        // dense junctions & septa absorb more, creating classic transmitted microscopy contrast
        vec3 sigma = vec3(0.45, 0.82, 1.45);
        float optDepth = (0.35 + 1.65 * thick + 0.55 * septa) * mix(1.35, 0.75, depthFrac);
        vec3 beer = exp(-sigma * optDepth);

        // Brightfield transmission: the hypha passes the condenser field radiance attenuated by
        // Beer-Lambert absorption. Tube walls seen edge-on refract light outside the objective
        // aperture, so rims read DARK (refractive halo), the thin lumen centre reads near-field.
        vec3 field = vec3(1.00, 0.94, 0.80) * rig.transBg;
        float rim = pow(1.0 - nv, 1.5);
        float apertureLoss=(1.-.67*edge)*(1.-.54*core)*(.68+.52*cloud+.25*dust);
        // Small forward-scattered warm glow from the oblique condenser component
        float fwd = pow(max(dot(-V, rig.transDir), 0.0), 1.4);
        float underLit = clamp((dot(N, rig.transDir) + 0.45) / 1.45, 0.0, 1.0);
        col += field * beer * apertureLoss * .68
             + beer * (0.25 * fwd + 0.20 * underLit) * rig.transCol * 0.035;
    }

    // Subtle porous depth fog blending deep substrate hyphae into the dark/condenser field
    if(rig.transBg<.22)col+=rig.transCol*(vec3(.068,.155,.16)*edge*edge*depthFrac+.026*vec3(1.,.70,.27)*cloud)*ao*depthFrac;
    return col;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(1.,uResolution.y);
    vec3 target=uCamTarget,ro=uCamPos;
    if(length(ro-target)<.001){ro=vec3(0,1.05,2.45);target=vec3(0,-.08,0);}
    vec3 fw=normalize(target-ro);
    vec3 rt=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    vec3 up=cross(rt,fw);
    float focal=.5/tan(radians(uCamFov>1.?uCamFov:36.)*.5);
    if(uCamMode==1)focal*=2.5;
    vec3 rd=normalize(fw*focal+uv.x*rt+uv.y*up);
    // Inclined microscope stage, centred about the sample.
    ro.yz=rotate(-.50)*ro.yz;
    rd.yz=rotate(-.50)*rd.yz;
    LightRig rig=getLightRig();
    vec3 bg=vec3(.004,.012,.019)+rig.transBg*vec3(1,.94,.8)*max(.24,.95-.48*length(uv));
    vec3 col=bg;
    float t=.01;
    if(ro.y>.26 && rd.y<-.00001)t=max(t,(.26-ro.y)/rd.y);
    if(ro.y<-.55 && rd.y>.00001)t=max(t,(-.55-ro.y)/rd.y);
    int id;vec3 T;float sep;
    for(int i=0;i<164;i++){
        vec3 p=ro+t*rd;
        if(p.y<-.551 || p.y>.261 || t>8.)break;
        float d=hyphalSDF(p,id,T,sep);
        if(d<.00045){
            vec3 n=hyphalNormal(p);
            float blur=smoothstep(.07,.43,.15-p.y);
            float ao=hyphalAO(p,n);
            col=shadeHypha(p,n,T,-rd,id,sep,rig,ao);
            col=mix(col,vec3(.015,.046,.056)+.45*col,blur*.75*(1.-step(.22,rig.transBg)));
            float depth=clamp((p.y+.37)/.57,0.,1.);
            col=mix(bg,col,mix(smoothstep(.03,.96,depth),.73+.27*depth,step(.22,rig.transBg)));
            if(uDebugMode==1){fragColor=vec4(.5+.5*n,1);return;}
            if(uDebugMode==2){fragColor=vec4(id==1?vec3(.95,.42,.25):id==2?vec3(.28,.82,.55):vec3(.28,.48,.95),1);return;}
            if(uDebugMode==3){fragColor=vec4(depth,sep,1.-depth,1);return;}
            break;
        }
        t+=d*.56;
    }
    col=pow(acesToneMap(max(vec3(0),col*(uExposure>.05?uExposure:1.))),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}
