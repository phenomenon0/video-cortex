#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-08-olive
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode, uLightMode;
uniform float uOpen, uLoop;
float phase; // Always periodic, including the default uniform state.

// =============================================================================
// 08 · olive — Olea europaea narrow slightly rolled blade with pale underside
// =============================================================================
// Botanical structure:
//   - Narrow lanceolate-elliptic blade with acute mucronate tip, cuneate base,
//     and gently revolute (slightly down-rolled) entire margins.
//   - Twisted/tilted presentation showing BOTH the muted grey-green adaxial
//     surface (restrained satin cuticle gloss) and the unmistakable silvery-
//     pale peltate-scale underside (abaxial surface).
//   - Pale central midrib slightly impressed on top and raised on the pale
//     underside; very subtle obscure secondary venation.
//   - Short slender woody petiole smoothly joining the cuneate base.
//
// Documented entry points:
//   void  evalOliveBlade(vec2 p, out float dPlan, out float veinMask, out float vHeight, out float uNorm, out float qx)
//   vec2  leafSDF(vec3 p, out vec4 attr)
//   vec3  leafNormal(vec3 p, float eps)
//   vec3  shadeLeaf(vec3 ro, vec3 rd, float t, float part, vec4 attr, float pxScale)
//   void  main()
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uExposure;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI = 3.14159265359;

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    return vec2(max(max(tsm.x, tsm.y), tsm.z), min(min(tbg.x, tbg.y), tbg.z));
}


float sq(float x){return x*x;}
mat2 spin(float a){ float c=cos(a),s=sin(a);return mat2(c,s,-s,c); }
// The stem, bundle and lamina share one continuous centreline.
vec3 frame(vec3 p){
    float u=(p.z+.76)/1.66;
    float w=clamp(u,0.,1.);
    float bend=.103*sin(3.65*u)+.055*w*w*sin(phase-.9*w);
    float torsion=-.55+2.49*smoothstep(.06,1.07,w)+(.49+.51*w)*.84*sin(phase-1.4*w);
    p.xy-=vec2(.034*sin(5.*u)+.033*w*w*sin(phase-.2),bend);
    p.xy=spin(-torsion)*p.xy;
    return p;
}
void evalOliveBlade(vec2 p,out float dPlan,out float veinMask,out float vHeight,out float u,out float qx){
    u=clamp((p.y+.76)/1.66,0.,1.);
    float width=.195*pow(max(0.,sin(PI*pow(u,.94))),.82);
    width*=1.+.023*sin(20.*u+sign(p.x))+.009*sin(u*47.+2.*sign(p.x));
    dPlan=max(abs(p.x)-width,max(-.76-p.y,p.y-.90));
    qx=min(1.,abs(p.x)/max(width,.004));
    veinMask=exp(-sq(p.x/(.014-.011*u)));
    vHeight=width*(.135*(sqrt(qx*qx+.0025)-.05)-.26*sq(sq(qx))+.04*qx*sin(21.*u+sign(p.x)));
}
float petioleSDF(vec3 p){
    float s=clamp((-.71-p.z)/.24,0.,1.);
    float r=.017-.004*sin(PI*s)+.004*s*s-.014*smoothstep(-.79,-.65,p.z);
    p.y+=.008*smoothstep(-.79,-.68,p.z);
    return max(length(p.xy*vec2(1.,1.1))-r,abs(p.z+.80)-.15);
}
vec2 leafSDF(vec3 p,out vec4 attr){
    vec3 q=frame(p);
    float d,m,h,u,r;
    evalOliveBlade(q.xz,d,m,h,u,r);
    float y=q.y-h;
    float thick=.0054-.002*u-.002*smoothstep(.84,1.,r);
    float rib=(.013-.010*u)*m;
    float slab=max(y-thick+.16*rib,-y-thick-rib);
    vec2 crossSection=vec2(d,slab)+.0015;
    float blade=min(max(crossSection.x,crossSection.y),0.)+length(max(crossSection,0.))-.0021;
    float stem=petioleSDF(q);
    attr=vec4(m,sign(y),2.*thick+.84*rib,u);
    return vec2(.49*smin(blade,stem,.012),float(stem<blade));
}

vec3 leafNormal(vec3 p, float eps) {
    vec4 a;
    vec2 e = vec2(eps, -eps);
    return normalize(
        e.xyy * leafSDF(p + e.xyy, a).x +
        e.yyx * leafSDF(p + e.yyx, a).x +
        e.yxy * leafSDF(p + e.yxy, a).x +
        e.xxx * leafSDF(p + e.xxx, a).x
    );
}

float softShadow(vec3 ro, vec3 rd, float mint, float maxt) {
    float res = 1.0;
    float t = mint;
    vec4 a;
    for (int i = 0; i < 18; i++) {
        float h = leafSDF(ro + rd * t, a).x;
        if (h < 0.0005) return 0.0;
        res = min(res, 10.0 * h / t);
        t += clamp(h, 0.007, 0.07);
        if (t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void getLighting(out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 backDir, out vec3 backCol, out vec3 bgTop, out vec3 bgBot) {
    bgTop = vec3(0.11, 0.12, 0.115);
    bgBot = vec3(0.042, 0.046, 0.044);
    if (uLightMode==3 || uLightPreset == 1) {
        keyDir  = normalize(vec3(-0.15, -0.60, -0.78));
        keyCol  = vec3(3.5, 3.3, 2.75);
        fillDir = normalize(vec3(0.4, 0.8, 0.45));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = keyDir;
        backCol = keyCol * 1.25;
    } else if (uLightMode==2 || uLightPreset == 2) {
        keyDir  = normalize(vec3(0.92, 0.24, 0.30));
        keyCol  = vec3(2.9, 2.75, 2.4);
        fillDir = normalize(vec3(-0.6, 0.55, -0.55));
        fillCol = vec3(0.35, 0.40, 0.45);
        backDir = normalize(vec3(-0.7, -0.25, -0.65));
        backCol = vec3(0.7, 0.65, 0.5);
    } else if (uLightPreset == 3) {
        keyDir  = normalize(vec3(0.45, -0.78, 0.42));
        keyCol  = vec3(2.4, 2.3, 2.05);
        fillDir = normalize(vec3(-0.5, 0.6, -0.4));
        fillCol = vec3(0.55, 0.60, 0.66);
        backDir = normalize(vec3(-0.2, 0.85, -0.45));
        backCol = vec3(1.1, 1.05, 0.85);
    } else if (uLightPreset == 4 && length(uLightDir) > 0.01) {
        keyDir  = normalize(uLightDir);
        keyCol  = vec3(2.5, 2.4, 2.15);
        fillDir = normalize(vec3(-0.5, 0.65, 0.55));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = -keyDir;
        backCol = vec3(0.9, 0.85, 0.7);
    } else {
        keyDir  = normalize(vec3(-0.62, 0.78, 0.34));
        keyCol  = vec3(2.55, 2.45, 2.22);
        fillDir = normalize(vec3(-0.72, 0.45, 0.52));
        fillCol = vec3(0.52, 0.58, 0.62);
        backDir = normalize(vec3(-0.25, -0.55, -0.79));
        backCol = vec3(1.35, 1.30, 1.08);
    }
}


// Areoles between secondary veins, deformed along the growth direction.
float net(vec2 st,float blur){
    vec2 id=floor(st),f=fract(st);
    float a=10.,b=10.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 o=vec2(i,j);
        vec2 v=o+.12+.76*vec2(hash21(id+o),hash21(id+o+57.))-f;
        float d=dot(v,v);
        b=min(b,max(a,d));a=min(a,d);
    }
    return .07/blur*(1.-smoothstep(0.,blur,sqrt(b)-sqrt(a)));
}
vec3 shadeLeaf(vec3 ro, vec3 rd, float t, float part, vec4 attr, float pxScale) {
    vec3 p = ro + rd * t;
    float eps = clamp(t * pxScale * 0.72, 0.00045, 0.0025);
    vec3 N = leafNormal(p, eps);
    vec3 V = -rd;
    vec3 q=frame(p);
    vec2 st=q.xz;
    float d,m,h,u,r;
    evalOliveBlade(st,d,m,h,u,r);
    float side=attr.y,thick=attr.z,uNorm=u;
    float x=abs(q.x);
    float cloud=vnoise(st*13.)*.50+vnoise(st*29.)*.30+vnoise(st*67.)*.20;
    float grain=vnoise(263.*st)-.5;
    float pore=vnoise(519.*st)-.5;
    float field=u*12.-x*5.7-1.2*r*r+.28*sin(19.*u+sign(q.x))+.36*sign(q.x)+.18*(cloud-.5);
    float vein=exp(-sq((fract(field)-.5)/.044))*(1.-smoothstep(.45,.96,r))*smoothstep(.035,.14,u);
    float footprint=t*pxScale/max(.22,abs(dot(N,V)));
    vec2 cells=vec2(st.x*48.,st.y*37.-x*21.)+vec2(cloud,vnoise(st*51.))*.88;
    float network=net(cells,.075+footprint*52.)+.68*net(cells*2.35,.08+footprint*105.);
    float veinMask=max(m,vein*.235+network*.184);
    vec3 Nf=faceforward(N,rd,N);
    Nf=normalize(Nf+vec3(grain,vnoise(314.*st)-.5,pore)*.10);

    if (uDebugMode == 1) return Nf * 0.5 + 0.5;
    if (uDebugMode == 2) {
        if (part > 0.5) return vec3(0.82, 0.55, 0.22);
        return side > 0.0 ? vec3(0.18, 0.58, 0.28) : vec3(0.72, 0.78, 0.74);
    }
    if (uDebugMode == 3) return vec3(veinMask, clamp(thick * 35.0, 0.0, 1.0), uNorm);

    vec3 keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot;
    getLighting(keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot);

    float edge=1.-smoothstep(.001,.006,-d);
    vec3 upper=mix(vec3(.012,.036,.022),vec3(.096,.136,.036),cloud);
    vec3 lower=vec3(.26,.31,.254)*(.74+.48*cloud+.31*grain+.32*pore);
    vec3 albedo=side>0.?upper*(1.+.28*grain+.17*pore):lower;
    albedo=mix(albedo,vec3(.32,.343,.108),.83*veinMask);
    albedo=mix(albedo,vec3(.30,.26,.074),edge*.64);
    albedo=mix(albedo,mix(vec3(.32,.29,.092),vec3(.12,.051,.014),smoothstep(.81,.96,-q.z))*(.6+.8*vnoise(st*vec2(310,34))),1.-smoothstep(-.79,-.685,q.z));
    float rough=part>.5?.61:side>0.?.37+.12*cloud+.055*grain:.81;
    float F0 = (side > 0.0) ? 0.036 : 0.020;

    float sh = softShadow(p + Nf * 0.004, keyDir, 0.008, 1.2);

    float NoL = max(dot(Nf, keyDir), 0.0);
    float NoV = max(dot(Nf, V), 1e-4);
    vec3 H = normalize(keyDir + V);
    float NoH = max(dot(Nf, H), 0.0);
    float VoH = max(dot(V, H), 0.0);
    float a2 = rough * rough * rough * rough;
    float denom = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / (PI * denom * denom + 1e-5);
    float F = F0 + (1.0 - F0) * pow(max(0.,1.0 - VoH), 5.0);
    float kG = (rough + 1.0); kG = kG * kG * 0.125;
    float G = (NoV / (NoV * (1.0 - kG) + kG)) * (NoL / (NoL * (1.0 - kG) + kG));
    vec3 spec = vec3(D * F * G / (4.0 * NoV * NoL + 1e-4)) * NoL * keyCol * sh;
    vec3 diff = (albedo / PI) * (1.0 - F) * NoL * keyCol * sh;
    vec3 fill = (albedo / PI) * max(dot(Nf, fillDir), 0.0) * fillCol;

    // Silvery grazing sheen on pale peltate-scale underside
    vec3 sheen = vec3(0.0);
    if (side < 0.0 && part < 0.5) {
        sheen = vec3(0.55, 0.60, 0.52) * pow(max(0.,1.0 - NoV), 2.6) * (0.18 + 0.35 * NoL * sh);
    }

    // Restrained olive transmission (firm dry-climate leaf)
    vec3 sigma = vec3(28.0, 16.0, 58.0) * (part > 0.5 ? 6.0 : 1.0);
    float pathLen = thick / max(abs(dot(Nf, backDir)), 0.35);
    vec3 trans = exp(-sigma * pathLen);
    float backWrap = max(dot(-Nf, backDir), 0.0) * 0.70 + 0.18 * pow(max(dot(V, -backDir), 0.0), 3.0);
    vec3 sss = vec3(0.24, 0.30, 0.12) * trans * backCol * backWrap * 0.26 * mix(1.0, 0.40, veinMask);

    vec3 amb = albedo * mix(vec3(0.055, 0.062, 0.055), vec3(0.14, 0.155, 0.145), Nf.y * 0.5 + 0.5);
    vec3 refl=reflect(rd,Nf);
    float skylight=exp(-sq((refl.x+.29)/.41)-sq((refl.z-.16)/.68));
    spec+=vec3(.042,.056,.071)*skylight*(1.+grain*.55)*(side>0.?1.:.17);
    return amb + diff + .73*spec + (side<0. && part<.5 ? albedo*.26 : vec3(0.)) + sheen + fill + sss;
}

vec3 sampleLeaf(vec2 offset) {
    vec2 res = (uResolution.x > 1.0 && uResolution.y > 1.0) ? uResolution : vec2(960.0, 720.0);
    vec2 uv = (gl_FragCoord.xy + offset - 0.5 * res) / res.y;

    phase=2.*PI*fract(uTime/3.);
    bool custom=length(uCamPos)>.001;
    vec3 camPos=custom?uCamPos:vec3(.24,3.5,-.42);
    vec3 camTar=custom?uCamTarget:vec3(0.,.055,-.055);
    float fov=uCamFov>1.?uCamFov:(uCamMode==1?8.4:21.6);
    vec3 ww=normalize(camTar-camPos);
    vec3 up=custom?(abs(ww.y)>.98?vec3(0,0,1):vec3(0,1,0)):vec3(.84,0,.54);
    vec3 uu=normalize(cross(ww,up));
    vec3 vv=cross(uu,ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fl);
    float pxScale = 1.0 / (res.y * fl);

    vec3 keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot;
    getLighting(keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot);
    float haze=.6*vnoise(uv*3.4+5.)+.3*vnoise(uv*7.+1.)+.1*vnoise(uv*16.);
    vec3 col=mix(vec3(.002,.005,.006),vec3(.072,.095,.066),haze*haze)*(.9+.65*uv.y);
    vec2 box = boxIntersect(camPos, rd, vec3(-.30,-.26,-.99),vec3(.30,.378,.93));
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tMax = box.y;
        float prevT = t;
        vec4 attr = vec4(0.0);
        vec2 hit = vec2(1e5, 0.0);
        bool found = false;

        for (int i = 0; i < 224; i++) {
            hit = leafSDF(camPos + rd * t, attr);
            if (hit.x < 0.00019) { found = true; break; }
            prevT = t;
            t += max(hit.x, 0.00007);
            if (t > tMax) break;
        }
        if (found) {
            if (hit.x < 0.0) {
                float lo = prevT, hi = t;
                for (int j = 0; j < 5; j++) {
                    float mid = 0.5 * (lo + hi);
                    vec4 ma;
                    if (leafSDF(camPos + rd * mid, ma).x < 0.0) hi = mid; else lo = mid;
                }
                t = 0.5 * (lo + hi);
                hit = leafSDF(camPos + rd * t, attr);
            }
            col = shadeLeaf(camPos, rd, t, hit.y, attr, pxScale);
        }
    }

    if (uDebugMode == 0) {
        float expMul = (uExposure > 0.001) ? uExposure : 1.0;
        col = pow(aces(col * expMul), vec3(1.0 / 2.2));
    }
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return clamp(col,0.,1.);
}
void main(){
    fragColor=vec4(.5*(sampleLeaf(vec2(.24,.19))+sampleLeaf(vec2(-.24,-.19))),1.);
}
