#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-14-fiber-optic-bundle-image-relay
// Box, capped cylinder and tetrahedral gradient after Inigo Quilez.
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Fiber optic bundle image relay: curved coherent fused glass-fiber image conduit
// tapering from a backlit resolution target stage on the bench to an elevated
// polished output face, relaying a live moving pattern across hexagonal TIR cores.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 18.0;

// Optical lightbox stage & curved coherent bundle geometry
const float STAGE_TOP_Y = 0.115;
const float ARC_CX = 0.88;
const float ARC_CY = STAGE_TOP_Y;
const float ARC_R = 1.24;
const float ARC_THETA_MAX = 0.96; // ~55 deg bend
const float R_IN = 0.35;          // Input bundle radius resting flush on target
const float R_OUT = 0.45;         // Output bundle radius (1.28x coherent magnifying taper)
const float IOR_FACE = 1.62;      // High-index lead/lanthanum flint core glass

// -----------------------------------------------------------------------------
// Math & SDF Utilities
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float sdBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// Bundle arc coordinates:
// returns vec4(theta, uRad, vZ, localBundleRadius)
vec4 bundleCoords(vec3 p) {
    float dx = ARC_CX - p.x;
    float dy = p.y - ARC_CY;
    float rArc = length(vec2(dx, dy));
    float theta = atan(dy, dx+1.e-9);
    float uRad = rArc - ARC_R;
    float vZ = p.z;
    float tFrac = clamp(theta / ARC_THETA_MAX, 0.0, 1.0);
    float rad = mix(R_IN, R_OUT, smoothstep(0.,1.,tFrac));
    return vec4(theta, uRad, vZ, rad);
}

// Signed distance to the curved tapered coherent fiber-optic conduit
float sdBundle(vec3 p) {
    vec4 bc = bundleCoords(p);
    float theta = bc.x;
    float uRad = bc.y;
    float vZ = bc.z;
    float rad = bc.w;

    // Cross-sectional radial distance inside the tapered tube
    float dRad = length(vec2(uRad, vZ)) - rad;

    // Exact axial end-cap planes at theta = 0 (input foot) and theta = ARC_THETA_MAX (output face)
    float s0 = -(p.y - STAGE_TOP_Y); // theta < 0 below stage
    vec2 pOutC = vec2(ARC_CX - ARC_R * cos(ARC_THETA_MAX), ARC_CY + ARC_R * sin(ARC_THETA_MAX));
    vec2 tOut = vec2(sin(ARC_THETA_MAX), cos(ARC_THETA_MAX));
    float s1 = dot(p.xy - pOutC, tOut); // positive past output plane

    // Crisp 45-deg micro-bevel around the polished output face rim
    float dBevel = ((dRad + 0.014) + (s1 + 0.014)) * 0.7071 - 0.010;
    float dArc = max(max(dRad, max(s0, s1)), dBevel);
    // Conservative Lipschitz factor because of taper and curvature
    return dArc * 0.85;
}

// Radiused ferrules follow both the bend and the local glass radius.
// Intersect an annulus with two radial planes through the bend axis.
float sleeve(vec3 p,vec4 bc,float a,float b,float inner,float outer,float edge){
    vec2 q=p.xy-vec2(ARC_CX,ARC_CY);
    float end=max(-dot(q,vec2(sin(a),cos(a))),dot(q,vec2(sin(b),cos(b))));
    float wall=length(bc.yz)-bc.w;
    vec2 d=vec2(max(inner-wall,wall-outer),end)+edge;
    return (length(max(d,0.))+min(0.,max(d.x,d.y))-edge)*.83;
}
vec2 mapHero(vec3 p){
    vec4 bc=bundleCoords(p);
    vec2 h=vec2(sdBundle(p),1.);
    if(h.x<.33){
        float cut=bc.y+.35*p.z-mix(.72,-.035,clamp(uOpen,0.,1.));
        float clampBody=sleeve(p,bc,.345,.535,0.,.079,.009);
        float trim=min(sleeve(p,bc,.327,.345,0.,.071,.003),
                       sleeve(p,bc,.535,.553,0.,.071,.003));
        h=opU(h,vec2(max(cut,clampBody),2.));
        h=opU(h,vec2(max(cut,trim),3.));
        h=opU(h,vec2(sleeve(p,bc,0.,.066,0.,.044,.005),3.));
        h=opU(h,vec2(sleeve(p,bc,.906,.955,0.,.016,.004),4.));
        h=opU(h,vec2(sleeve(p,bc,.885,.906,0.,.011,.002),3.));
    }
    else h.x-=.11;
    vec3 q=p-vec3(-.36,0.,.51);
    float stage=sdBox(q-vec3(0,.055,0),vec3(.64,.055,1.15),.027);
    vec3 win=vec3(q.x,q.y-.115,abs(q.z)-.51);
    stage=max(stage,.497-length(win.xz));
    h=opU(h,vec2(stage,2.));
    h=opU(h,vec2(sdCylinderY(win+vec3(0,.027,0),.476,.027,.004),5.));
    h=opU(h,vec2(sdCylinderY(win+vec3(0,.0845,0),.497,.0305,.002),2.));
    h=opU(h,vec2(max(.476-length(win.xz),sdCylinderY(win+vec3(0,.032,0),.497,.036,.005)),4.));
    vec3 bolt=abs(q)-vec3(.55,.112,1.06);
    float screw=sdCylinderY(bolt,.032,.006,.003);
    screw=max(screw,.013-max(abs(bolt.x),dot(abs(bolt.xz),vec2(.5,.866))));
    h=opU(h,vec2(screw,4.));

    vec3 post=p-vec3(.635,0,0);
    float base=sdCylinderY(post-vec3(0,.037,0),.188,.037,.012);
    float foot=sdCylinderY(post-vec3(0,.098,0),.104,.024,.005);
    h=opU(h,vec2(min(base,foot),2.));
    h=opU(h,vec2(sdCylinderY(post-vec3(0,.298,0),.064,.176,.005),4.));
    h=opU(h,vec2(sdCylinderY(post-vec3(0,.133,0),.081,.011,.003),3.));
    vec3 head=post-vec3(0,.474,0);
    float arm=sdBox(p-vec3(.406,.474,0),vec3(.229,.028,.061),.008);
    float boss=sdCylinderY(head,.102,.076,.009);
    h=opU(h,vec2(min(arm,boss),2.));
    h=opU(h,vec2(sdCylinderY(head-vec3(0,.086,0),.065,.01,.004),4.));
    h=opU(h,vec2(sdCylinderY(head.xzy-vec3(0,.109,0),.024,.024,.002),4.));
    h=opU(h,vec2(sdCylinderY(head.xzy-vec3(0,.155,0),.052,.022,.005),3.));
    return h;
}
vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    if (p.y < hero.x) return vec2(p.y, 0.0);
    return hero;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00075;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

// -----------------------------------------------------------------------------
float band(float x,float width,float blur){
    return 1.-smoothstep(width-blur,width+blur,abs(x));
}
vec3 chart(vec2 x,float blur){
    float a=TAU*fract(uTime/3.)+.72;
    vec2 q=rot2(a)*x;
    float r=length(x);
    vec3 ice=vec3(.64,.86,1.),cyan=vec3(.009,.82,.87),amber=vec3(1.35,.45,.015);
    vec3 c=vec3(.004,.010,.018);
    float g=min(abs(mod(x.x+.04,.08)-.04),abs(mod(x.y+.04,.08)-.04));
    c+=vec3(.015,.032,.044)*band(g,.001,blur);
    c=mix(c,ice,band(r-.294,.010,blur));
    float arrow=max(abs(q.y)-.024,abs(q.x+.045)-.193);
    arrow=min(arrow,max(.092-q.x,abs(q.y)-(.256-q.x)*.69));
    c=mix(c,vec3(1.8,.136,.022),1.-smoothstep(-blur,blur,arrow));
    vec2 b=q-vec2(-.064,.14);
    float bars=max(abs(b.x)-.099,min(abs(b.y),abs(abs(b.y)-.054))-.013);
    c=mix(c,cyan,1.-smoothstep(-blur,blur,bars));
    c=mix(c,amber,band(length(q+vec2(.079,.146)),.065,blur));
    c=mix(c,ice,band(r,.037,blur));
    float angle=atan(x.y,x.x+1.e-9);
    float tick=band(fract(angle*60./TAU+.5)-.5,.075,.06);
    float major=band(fract(angle*12./TAU+.5)-.5,.029,.012);
    c+=ice*(.35*band(r-.464,.0016,blur)+.34*tick*band(r-.453,.005+.005*major,blur));
    c=mix(c,cyan,band(r-.421,.009,blur)*smoothstep(.20,.21,q.y));
    c=mix(c,amber,band(r-.421,.009,blur)*smoothstep(.20,.21,-q.y));
    return mix(c,vec3(1.8,.136,.022),band(q.y,.016,blur)*band(q.x-.422,.022,blur));
}
vec4 hexFiberLattice(vec2 f, float pitch) {
    vec2 p = f / pitch;
    const vec2 s = vec2(1.0, 1.7320508);
    vec2 h = 0.5 * s;

    vec2 a = mod(p, s) - h;
    vec2 b = mod(p - h, s) - h;
    vec2 gv = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 id = p - gv; // exact hex center in lattice units
    vec2 centerF = id * pitch;
    float d = length(gv); // distance from core center in units of pitch (max ~0.577)
    float cid = hash21(floor(id * 2.0 + 0.5));
    return vec4(centerF, d, cid);
}

// -----------------------------------------------------------------------------
// Studio Lighting & Environment
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        keyDir = normalize(vec3(0.25, 0.30, 0.92));
        keyCol = vec3(2.8, 2.55, 2.25);
        rimDir = normalize(vec3(-0.78, 0.42, -0.46));
        rimCol = vec3(0.75, 0.96, 1.25);
        envGain = 0.65;
    } else if (mode == 3) {
        keyDir = normalize(vec3(-0.62, 0.48, -0.62));
        keyCol = vec3(3.0, 2.95, 2.85);
        rimDir = normalize(vec3(0.65, 0.52, 0.55));
        rimCol = vec3(0.55, 0.72, 0.90);
        envGain = 0.88;
    } else if (mode == 1) {
        keyDir = normalize(vec3(0.35, 0.78, 0.52));
        keyCol = vec3(2.2);
        rimDir = normalize(vec3(-0.65, 0.48, -0.58));
        rimCol = vec3(1.1);
        envGain = 0.94;
    } else {
        keyDir = normalize(vec3(-0.44, 0.89, 0.41));
        keyCol = vec3(2.30, 2.25, 2.18);
        rimDir = normalize(vec3(-0.68, 0.48, -0.55));
        rimCol = vec3(0.95, 1.15, 1.40);
        envGain = 0.90;
    }
}

float grain(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),
               mix(hash21(i+vec2(0,1)),hash21(i+1.),f.x),f.y);
}
vec3 reflection(vec3 p,vec3 r,float w){
    r=normalize(r+.27*(p-vec3(0,.63,0)));
    float a=atan(r.z,r.x+1.e-8);
    vec3 c=mix(vec3(.025,.032,.047),vec3(.18,.20,.24),smoothstep(.1,.95,r.y));
    c+=vec3(2.8,2.55,2.23)*band(a-1.65,.24,w)*band(r.y-.42,.51,w);
    c+=vec3(1.8,2.49,3.3)*band(a+1.45,.18,w)*band(r.y-.16,.69,w);
    c+=vec3(1.2,1.57,1.76)*band(a-2.45,.06,w);
    c+=vec3(2.1,2.,1.88)*band(r.y-.86,.055,w)*band(r.x+.16,.46,w);
    c+=vec3(.79,.61,.43)*band(r.y+.24,.04,w);
    return c;
}
vec2 traceScene(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    float tPrev = 0.0;
    for (int i = 0; i < 150; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.00027) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int k = 0; k < 4; k++) {
                    float m = 0.5 * (a + b);
                    if (mapScene(ro + rd * m).x < 0.0) b = m; else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.92, 0.0001, 1.30);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 36; i++) {
        vec2 h = mapHero(p + ldir * t);
        res = min(res, clamp(5.5 * h.x / t, 0.0, 1.0));
        if (res < 0.02) break;
        t += max(h.x * 0.85, 0.015);
        if (t > 3.5) break;
    }
    return clamp(res, 0.05, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.024 * float(i * i);
        float d = mapScene(p + n * h).x;
        ao -= clamp((h - d) / h, 0.0, 1.0) * (0.20 / float(i));
    }
    return clamp(ao, 0.24, 1.0);
}

vec3 shadeFiberBundle(vec3 p,vec3 n,vec3 rd,int mode){
    vec4 bc=bundleCoords(p);
    vec2 f=bc.yz/bc.w;
    vec3 axis=vec3(sin(ARC_THETA_MAX),cos(ARC_THETA_MAX),0.);
    float facing=clamp(dot(-rd,n),0.,1.);
    float F=.055+.945*pow(1.-facing,5.);
    if(dot(n,axis)>.98 && bc.x>.95){
        const float pitch=.043;
        vec4 h=hexFiberLattice(f,pitch);
        float edge=step(length(h.xy),.935);
        float core=band(h.z,.397,uCamMode==1?.036:.084);
        float clad=band(h.z-.442,.038,uCamMode==1?.025:.067);
        vec2 src=h.xy*vec2(-R_IN,R_IN);
        vec3 signal=chart(src,.0065);
        float throughput=(.87+.21*h.w)*step(.003,h.w+.01*step(length(src),.001));
        throughput*=smoothstep(.69,.91,facing)*(1.-.23*dot(f,f));
        vec3 c=vec3(.003,.005,.008)+edge*(vec3(.024,.041,.048)*clad+
            signal*core*throughput*(mode==1?.44:1.58)*(1.08-.33*sq(h.z/.4)));
        vec3 refl=reflection(p,reflect(rd,n),.04);
        // Broad off-axis window reflected in the planar polished end.
        float pane=dot(reflect(rd,n),vec3(.46,-.7,.36));
        float glint=smoothstep(.23,.44,f.x-.53*f.y)*(.28+.72*smoothstep(.41,1.,f.x-.53*f.y));
        float modeRing=exp(-sq((h.z-.342)/.048));
        c+=edge*(.11*modeRing*signal*throughput+.009*modeRing);
        return c*(1.-F)+F*(refl*.28+vec3(.48,.65,.87)*glint*(.76+pane));
    }
    if(bc.x>.94 && dot(n,axis)>.25){
        return vec3(.052,.12,.145)+.25*reflection(p,reflect(rd,n),.10);
    }
    float phi=atan(f.y,f.x+1.e-8);
    float strand=phi*146./TAU;
    float id=hash21(vec2(mod(floor(strand),146.),4.));
    float u=fract(strand)-.5;
    vec3 tangent=vec3(sin(bc.x),cos(bc.x),0.);
    vec3 across=normalize(cross(n,tangent)+vec3(.00001));
    vec3 m=normalize(n+across*(.086*u+.045*(id-.5)));
    vec3 refl=reflection(p,reflect(rd,m),.08);
    float ao=calcAO(p,n);
    vec2 rim=vec2(-1,1)*.33*normalize(f+vec2(1.e-7));
    vec3 glow=chart(rim,.008);
    float lobe=exp(-sq((dot(tangent,normalize(vec3(-.8,.25,.62)-rd)))/.19));
    vec3 wall=vec3(.006,.021,.031)*(.74+.52*id)+glow*.17+
              vec3(.11,.23,.31)*lobe*(.25+id)*band(u,.32,.15);
    float distanceToRim=min(abs(bc.x-.553),abs(bc.x-.327));
    float contact=.33+.67*smoothstep(0.,.085,distanceToRim);
    vec3 caustic=vec3(.9,.48,.15)*exp(-distanceToRim*34.)*(.19+.25*id);
    return ao*ao*contact*(wall+caustic+refl*(F+.066)*(.81+.24*id));
}
vec3 shadeOpaque(vec3 p,vec3 n,vec3 rd,float mat,int mode){
    vec3 key,k,rim,l;float gain;
    getLighting(mode,key,k,rim,l,gain);
    float sh=calcShadow(p+.006*n,key);
    float ao=calcAO(p,n);
    vec2 uv=p.xz+p.y*vec2(.57,1.);
    float grit=grain(uv*351.)-.5;
    if(mat==0.){
        float light=exp(-.32*dot(p.xz+vec2(.6,-.4),p.xz+vec2(.6,-.4)));
        float hole=length(mod(p.xz+.18,.36)-.18);
        float stain=grain(uv*12.)+.52*grain(uv*51.)+.45*grit;
        vec3 c=vec3(.027,.036,.048)*(.42+.55*stain)*(.36+1.35*light)*(.14+.86*sh);
        c*=.3+.7*smoothstep(.015,.022,hole);
        c+=vec3(.034)*band(hole-.021,.001,.002)*light*sh;
        vec2 bounds=abs(p.xz-vec2(-.36,.51))-vec2(.64,1.15);
        float clearance=min(length(max(bounds,0.)),length(p.xz-vec2(.635,0))-.188);
        return c*ao*ao*(.27+.73*smoothstep(.0,.16,clearance));
    }
    if(mat==5.){
        vec2 q=vec2(p.x+.36,p.z-(p.z>.51?1.02:0.));
        return chart(q,.0028)*(mode==1?.22:.78)+.012*reflection(p,reflect(rd,n),.07)*ao;
    }
    vec3 tint=mat==2.?vec3(.060,.081,.105):mat==3.?vec3(.62,.297,.082):vec3(.56,.61,.66);
    float cut=p.y;
    if(n.y>.85)cut=p.x>.30?length(p.xz-vec2(.635,0)):p.z;
    float tool=grain(vec2(cut*286.,uv.x*4.))-.5;
    vec3 m=normalize(n+vec3(grit,tool,-grit)*.048);
    vec3 knob=p-vec3(.635,.474,.155);
    float knurl=0.;
    if(mat==3. && length(knob)<.06){
        float th=atan(knob.y,knob.x+1.e-9);
        knurl=sin(28.*th)*(1.-smoothstep(.12,.9,n.z));
        m=normalize(m+vec3(-sin(th),cos(th),0)*.25*knurl);
    }
    vec3 R=reflect(rd,m);
    float fres=pow(1.-clamp(dot(-rd,m),0.,1.),5.);
    vec3 spec=reflection(p,R,mat==2.?.24:.135)*mix(tint,vec3(.94),fres);
    float a=max(0.,dot(key,m)),b=max(0.,dot(rim,m));
    vec3 c=tint*(.052+.115*k*a*sh+.072*l*b)+spec*(.38+.62*sh)*gain;
    if(mat==2. && abs(p.x+.36)<.65 && p.y<.112){
        float seam=band(p.y-.042,.003,.002);
        c*=1.-.78*seam;
        c+=.032*band(p.y-.037,.001,.0015);
    }
    // Dielectric reflection from the stage on the lower steel spindle.
    if(mat==4. && p.y<.41 && p.x>.51)
        c+=vec3(.018,.084,.108)*band(R.x+.81,.14,.13);
    return c*(1.+.18*tool+.18*grit+.15*knurl)*ao*ao;
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Camera & Main
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution) / max(1.0, min(uResolution.y, uResolution.x * 0.75));

    bool macro=uCamMode==1;
    vec3 ta=macro?vec3(.13,1.09,0.):vec3(-.21,.55,.52);
    vec3 ro=ta+(macro?3.5:7.)*normalize(macro?vec3(.82,.62,.28):vec3(.70,.59,.59));
    float focal=macro?6.55:5.38;
    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.010, 0.014, 0.022), vec3(0.086, 0.106, 0.130), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));

    vec3 col;
    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        vec3 n = calcNormal(p);
        if (hit.y == 1.0) {
            col = shadeFiberBundle(p, n, rd, uLightMode);
        } else {
            col = shadeOpaque(p, n, rd, hit.y, uLightMode);
        }
        if (hit.y < 0.5) {
            float fog = 1.0 - exp(-0.042 * max(hit.x - 2.6, 0.0) * max(hit.x - 2.6, 0.0));
            col = mix(col, bg, clamp(fog, 0.0, 0.96));
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

void main() {
    vec3 c0 = renderSample(gl_FragCoord.xy + vec2(-0.24, 0.18));
    vec3 c1 = renderSample(gl_FragCoord.xy + vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));

    vec3 mapped = acesFilm(linear * 1.10);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
