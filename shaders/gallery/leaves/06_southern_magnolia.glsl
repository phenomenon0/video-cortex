#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-06-southern-magnolia
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen;

// =============================================================================
// 06 · southern_magnolia — Magnolia grandiflora stiff curved blade
// =============================================================================
// Botanical structure:
//   - Large, stiff, coriaceous (leathery) elliptic-obovate blade with entire
//     slightly revolute (down-rolled) margins and an obtuse-acuminate apex.
//   - Strong longitudinal S-curve / arched stiff profile tilted to reveal BOTH
//     the smooth mirror-glossy dark-emerald adaxial face and the velvety,
//     rusty-cinnamon tomentose (pubescent) matte underside in a single view.
//   - Thick central midrib grooved slightly on the glossy top and boldly
//     protruding on the rusty-brown underside; pinnate looping camptodromous
//     secondary veins arching smoothly near the margin.
//   - Stout woody-pubescent petiole smoothly joined to the cuneate base.
//
// Documented entry points:
//   void  evalMagnoliaBlade(vec2 p, out float dPlan, out float veinMask, out float vHeight, out float uNorm, out float marginMask)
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

float sq(float a){return a*a;}
float rib(float u){return .034*sin(4.*u)*sin(3.14*u);}
float bow(float u){return .163*sin(3.35*u)-.064*u*u;}
float breadth(float u){
    return .371*pow(max(0.,sin(PI*u)),.74+.22*smoothstep(.63,1.,u))*(.79+.38*u)*(1.-.22*smoothstep(.75,1.,u));
}
vec3 plan(vec2 p){
    float u=clamp((p.y+.78)/1.68,0.,1.);
    float x=p.x-rib(u);
    float w=breadth(u)*(1.+sign(x)*(.03*sin(12.*u)+.011*sin(29.*u+1.))+.008*sin(38.*u));
    return vec3(x,w,u);
}
float mid(float x,float u){return exp(-sq(x/(.016-.014*u)));}
void evalMagnoliaBlade(vec2 p,out float dPlan,out float veinMask,out float vHeight,out float uNorm,out float marginMask){
    vec3 a=plan(p); uNorm=a.z;
    dPlan=max(abs(a.x)-a.y,max(-.78-p.y,p.y-.9));
    marginMask=1.-smoothstep(0.,.046,a.y-abs(a.x));
    veinMask=mid(a.x,a.z);
    vHeight=veinMask*(.018-.016*a.z);
}
float petioleSDF(vec3 p){
    float z=clamp(p.z,-1.012,-.69);
    float s=(-.78-z)/.232;
    vec3 axis=vec3(-.024*s*s,-.075*s-.012*s*s-.011*smoothstep(-.09,.26,-s),z);
    return length(p-axis)-(.017+.004*s-.010*smoothstep(-.06,.39,-s)+.006*smoothstep(.73,1.,s));
}
vec2 leafSDF(vec3 p,out vec4 attr){
    vec3 a=plan(p.xz);
    float x=a.x,u=a.z;
    float edge=a.y-abs(x), r=abs(x)/max(.055,a.y);
    float plane=max(-edge,max(-.78-p.z,p.z-.9));
    float curled=1.-smoothstep(0.,.058,edge);
    float h=bow(u)+x*(.34*u-.15)+.18*(sqrt(x*x+.0005)-.022)
          -.015*curled*smoothstep(.025,.24,a.y)
          +x*(.027*sin(17.*u+2.)+.012*sin(32.*u+sign(x)*1.2))
          +.024*x*x*sin(54.*u+7.*x);
    float dy=p.y-h;
    float m=mid(x,u), keel=m*(.017-.015*u);
    float halfT=.0038-.0016*u;
    float slab=max(dy-halfT+.26*keel,-dy-halfT-keel);
    vec2 d=vec2(plane,slab);
    float blade=(min(max(d.x,d.y),0.)+length(max(d,0.))-.0014)*.54;
    float stem=petioleSDF(p)*.83;
    attr=vec4(m,dy+.44*keel,2.*halfT+keel,u);
    return vec2(smin(stem,blade,.009),step(stem,blade));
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
    for (int i = 0; i < 20; i++) {
        float h = leafSDF(ro + rd * t, a).x;
        if (h < 0.0006) return 0.0;
        res = min(res, 10.0 * h / t);
        t += clamp(h, 0.008, 0.08);
        if (t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void getLighting(out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 backDir, out vec3 backCol, out vec3 bgTop, out vec3 bgBot) {
    bgTop = vec3(0.105, 0.115, 0.110);
    bgBot = vec3(0.038, 0.042, 0.040);
    if ((uLightPreset == 1 || uLightMode==3)) {
        keyDir  = normalize(vec3(-0.15, -0.60, -0.78));
        keyCol  = vec3(3.6, 3.3, 2.7);
        fillDir = normalize(vec3(0.4, 0.8, 0.45));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = keyDir;
        backCol = keyCol * 1.25;
    } else if ((uLightPreset == 2 || uLightMode==2)) {
        keyDir  = normalize(vec3(0.92, 0.24, 0.30));
        keyCol  = vec3(2.9, 2.75, 2.4);
        fillDir = normalize(vec3(-0.6, 0.55, -0.55));
        fillCol = vec3(0.35, 0.40, 0.45);
        backDir = normalize(vec3(-0.7, -0.25, -0.65));
        backCol = vec3(0.7, 0.65, 0.5);
    } else if (uLightPreset == 3) {
        keyDir  = normalize(vec3(0.45, -0.78, 0.42));
        keyCol  = vec3(2.5, 2.35, 2.1);
        fillDir = normalize(vec3(-0.5, 0.6, -0.4));
        fillCol = vec3(0.55, 0.60, 0.65);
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
        keyDir  = normalize(vec3(0.46, 0.82, 0.34));
        keyCol  = vec3(2.65, 2.52, 2.28);
        fillDir = normalize(vec3(-0.75, 0.42, 0.50));
        fillCol = vec3(0.52, 0.58, 0.64);
        backDir = normalize(vec3(-0.25, -0.55, -0.79));
        backCol = vec3(1.40, 1.32, 1.05);
    }
}

vec3 canopy(vec2 uv){
    float n=vnoise(uv*3.+7.)+.38*vnoise(uv*6.)+.09*vnoise(uv*14.);
    return mix(vec3(.004,.008,.009),vec3(.095,.128,.075),smoothstep(.22,1.65,n+.56*uv.y))*(1.-.7*dot(uv,uv));
}
// Local network of fine areoles. Difference of two nearest radii
// vanishes along the shared boundaries.
float mesh(vec2 p){
    vec2 id=floor(p), f=fract(p);
    float lo=5.,hi=5.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 g=vec2(i,j);
        vec2 v=g+.1+.8*vec2(hash21(id+g),hash21(id+g+49.))-f;
        float d=dot(v,v);
        hi=min(hi,max(lo,d)); lo=min(lo,d);
    }
    return sqrt(hi)-sqrt(lo);
}
vec3 dermis(vec2 p,float side,float px){
    vec3 a=plan(p);
    float u=a.z,x=abs(a.x),r=x/max(.04,a.y);
    float t=12.1*u-.41*u*u+.126*sin(13.*u+sign(a.x))-.19*sign(a.x);
    float phase=t-2.7*x-2.9*x*x-.49*smoothstep(.56,1.05,r)*smoothstep(.04,.28,a.y)+.066*sin(18.*u+23.*x)+.052*vnoise(p*22.);
    float d=abs(fract(phase)-.5);
    float fade=smoothstep(.002,.013,x)*(1.-smoothstep(.82,.98,r));
    float vein=exp(-sq(d/(.030-.015*min(1.,r)+.006+px*3.)))*fade;
    // Smaller arcs rejoin adjacent laterals inside the rolled margin.
    float arch=.80+.084*sin(PI*d)+.032*sin(27.*u+sign(a.x));
    float bridge=exp(-sq((r-arch)/.011))*smoothstep(.08,.23,a.y);
    float branch=abs(fract(phase+.28*sin(8.*x)+.18*sin(31.*u)+.47*x)-.5);
    float fork=exp(-sq(branch/.022))*smoothstep(.12,.48,r)*(1.-smoothstep(.63,.89,r));
    vein=max(vein,.42*bridge+.31*fork);
    float net=mesh(p*76.+.74*vec2(vnoise(p*32.),vnoise(9.+p*45.)));
    float fine=exp(-sq(net/.115));
    float grain=vnoise(p*237.);
    float h=side*(.0028*smoothstep(.0,.45,d)*fade-.00098*vein+.000054*(1.-fine))
        +.0017*vnoise(p*14.)+.00064*vnoise(p*51.)+.000115*grain;
    return vec3(h,vein,fine);
}
vec3 shadeLeaf(vec3 ro,vec3 rd,float t,float part,vec4 attr,float pxScale){
    vec3 p=ro+t*rd,V=-rd;
    float px=clamp(t*pxScale,.00045,.004);
    vec3 N=leafNormal(p,.00057);
    float s=sign(attr.y),u=attr.w;
    vec2 q=p.xz;
    vec3 a=plan(q);
    float edge=a.y-abs(a.x);
    vec3 skin=dermis(q,s,px);
    float e=max(px*.7,.001);
    vec2 slope=(vec2(dermis(q+vec2(e,0),s,px).x,dermis(q+vec2(0,e),s,px).x)-skin.x)/e;
    float m=smoothstep(.28,.75,attr.x), v=skin.y;
    float grain=vnoise(q*339.)+.6*vnoise(q*172.)-.8;
    float cloud=vnoise(q*8.)+.56*vnoise(q*23.)+.33*vnoise(q*65.)-.94;
    float edgeWear=1.-smoothstep(.001,.006+.007*vnoise(q*110.),edge);
    float wear=smoothstep(.82,1.,vnoise(q*74.)+.16*grain+.15*cloud);
    vec3 pigment=vec3(.009,.046,.012)*exp(1.06*cloud+.17*grain+.065*skin.z);
    pigment=mix(pigment,vec3(.128,.197,.047),.47*v);
    pigment=mix(pigment,vec3(.198,.24,.046)*(.79+.23*attr.x+.24*cloud+.14*grain),m*.89);
    pigment=mix(pigment,vec3(.145,.102,.019),edgeWear*.69+wear*.19);
    float wax=(s>0. && part<.5)?1.:0.;
    if(s<0.)pigment=mix(vec3(.225,.075,.022),vec3(.375,.181,.055),max(m,.65*v))*exp(.69*cloud+.54*grain+.1*skin.z);
    if(part>.5) pigment=mix(pigment,mix(vec3(.24,.112,.027),vec3(.081,.032,.009),smoothstep(.1,.98,(-.77-p.z)*4.))*exp(.46*grain+.47*cloud),smoothstep(.733,.805,-p.z));
    N=normalize(N-vec3(slope.x,0,slope.y)*(1.-m)*(1.-part)*smoothstep(0.,.006,edge));
    N=faceforward(N,rd,N);
    if(uDebugMode==1)return N*.5+.5;
    if(uDebugMode==2)return part>.5?vec3(.75,.45,.20):s>0.?vec3(.06,.55,.25):vec3(.76,.4,.16);
    if(uDebugMode==3)return vec3(max(m,v),attr.z*22.,u);
    vec3 L,C,F,B,D,E,A,G;
    getLighting(L,C,F,B,D,E,A,G);
    float angle=2.*PI*fract((uTime-1.2)/3.)-.225;
    mat2 rot=mat2(cos(angle),-sin(angle),sin(angle),cos(angle));
    L.xy=rot*L.xy; F.xy=rot*F.xy; D.xy=rot*D.xy;
    float vis=softShadow(p+N*.009,L,.016,1.2);
    vec3 R=reflect(rd,N);
    float nv=max(dot(N,V),0.);
    float sheen=pow(1.-min(nv,1.),3.);
    float nl=max(dot(N,L),0.);
    vec3 diffuse=pigment*(.19+.37*C*nl*vis+.48*B*max(dot(N,F),0.));
    vec3 spec=vec3(.25,.14,.055)*sheen*(.34+nl);
    if(wax>.5){
        vec3 sky=normalize(vec3(-.65,1.,.58));
        sky.xy=rot*sky.xy;
        float windowLight=exp(-16.*max(0.,1.-dot(R,sky)));
        float card=exp(-6.*sq(dot(R,L)-1.)-23.*(1.-dot(R,L)));
        spec=(.037+.34*sheen)*(.046+vec3(.91,.98,1.1)*windowLight*.77+card*2.0*C*vis+vec3(.59,.81,1.)*smoothstep(.76,.98,dot(R,F)))*(1.-.69*m);
    }
    vec3 tr=vec3(.034,.048,.004)*exp(-attr.z*83.)*(1.-.68*v)*(1.-part);
    return diffuse+spec+tr*(max(0.,-dot(N,D))*E+.54*C*max(0.,-dot(N,L)));
}
vec4 sampleLeaf(vec2 frag) {
    vec2 res = (uResolution.x > 1.0 && uResolution.y > 1.0) ? uResolution : vec2(960.0, 720.0);
    vec2 uv = (frag - 0.5 * res) / res.y;

    // 3/4 elevated side view that highlights the stiff curve, glossy top, AND peeks at the matte underside
    vec3 camPos = (length(uCamPos) > 0.001) ? uCamPos : vec3(1.28, 2.08, -1.04);
    vec3 camTar = (length(uCamPos) > 0.001) ? uCamTarget : vec3(0.0, 0.065, -0.125);
    float fov   = (uCamFov > 1.0) ? uCamFov : (uCamMode==1 ? 12.0 : 33.0);

    vec3 ww = normalize(camTar - camPos);
    vec3 up = abs(ww.y) > 0.98 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
    vec3 uu = normalize(cross(ww, up));
    vec3 vv = cross(uu, ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fl);
    float pxScale = 1.0 / (res.y * fl);

    vec3 keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot;
    getLighting(keyDir, keyCol, fillDir, fillCol, backDir, backCol, bgTop, bgBot);
    vec3 col = mix(bgBot, bgTop, smoothstep(-0.45, 0.55, uv.y)) * (1.0 - 0.25 * dot(uv, uv));

    float angle = 2.*PI*fract((uTime-1.2)/3.)-.225;
    mat2 turn=mat2(cos(angle),-sin(angle),sin(angle),cos(angle));
    camPos.xy=turn*camPos.xy;
    rd.xy=turn*rd.xy;
    col=canopy(uv);
    vec2 box = boxIntersect(camPos, rd, vec3(-0.62, -0.55, -1.12), vec3(0.62, 0.55, 0.98));
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tMax = box.y;
        float prevT = t;
        vec4 attr = vec4(0.0);
        vec2 hit = vec2(1e5, 0.0);
        bool found = false;

        for (int i = 0; i < 190; i++) {
            hit = leafSDF(camPos + rd * t, attr);
            if (hit.x < 0.00013) { found = true; break; }
            prevT = t;
            t += max(hit.x, 0.00005);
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
    if(uLightMode==1) col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return vec4(clamp(col, 0.0, 1.0), 1.0);
}
void main(){
    vec2 p=gl_FragCoord.xy;
    vec2 d=vec2(.375,.125);
    fragColor=.25*(sampleLeaf(p+d)+sampleLeaf(p-d)+sampleLeaf(p+vec2(-d.y,d.x))+sampleLeaf(p+vec2(d.y,-d.x)));
}
