#version 300 es
// Galvanized zinc spangle | metals/02, original study 4778681
// Hoskins hash, Quilez quadratic blends and tetrahedral normals,
// Narkowicz ACES fit. See credit.md and THIRD_PARTY_NOTICES.md.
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

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities
// -----------------------------------------------------------------------------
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

vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * valueNoise(p);
        p = rot * p * 2.03 + 11.7;
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// L-Bracket Sheet-Metal Geometry Constants & Transforms
// -----------------------------------------------------------------------------
const float SHEET_HT   = 0.021;  // half gauge
const float EDGE_BEVEL = 0.003; // crisp rolled/sheared edge radius
const float BEND_RC    = 0.165;  // centerline bend radius
const float X_BEND     = -0.18;  // horizontal bend tangent x
const float X_MAX      = 0.64;   // base flange tip x
const float Y_MAX      = 1.06;   // upright flange top y
const float HALF_W     = 0.68;   // half-width along local z

const float C_Y = SHEET_HT + BEND_RC; // bend center y
const float X_VERT = X_BEND - BEND_RC; // vertical centerline x
const float LEN_V = Y_MAX - C_Y;
const float LEN_ARC = 0.5 * PI * BEND_RC;
const float LEN_H = X_MAX - X_BEND;

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

// Camera, lights and geometry all in sheet-local space.
vec3 toBracketLocal(vec3 p){return p;}
vec3 dirToBracketLocal(vec3 d){return d;}
vec3 dirFromBracketLocal(vec3 d){return d;}

float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Exact signed distance to the bent L-bracket in world space
float mapHero(vec3 pWorld) {
    vec3 p = toBracketLocal(pWorld);

    vec2 v=p.xy-vec2(X_BEND,C_Y);
    float d=v.x<0. && v.y<0. ? abs(length(v)-BEND_RC) :
            (v.x>v.y ? abs(p.y-SHEET_HT) : abs(p.x-X_VERT));
    // Rounded rectangular blank corners in the developed plane.
    vec2 ends=vec2(max(p.x-X_MAX,p.y-Y_MAX),abs(p.z)-HALF_W)+.039;
    float outline=length(max(ends,0.))+min(max(ends.x,ends.y),0.)-.039;
    vec2 cut=vec2(d-SHEET_HT,outline)+EDGE_BEVEL;
    float dPlate=length(max(cut,0.))+min(max(cut.x,cut.y),0.)-EDGE_BEVEL;

    // 3. Punched industrial mounting holes (2 on horizontal base, 2 on vertical upright)
    // Base flange holes: centered at x = 0.32, z = +/- 0.34
    vec2 hBase = vec2(p.x - 0.32, abs(p.z) - 0.34);
    float dHoleBase = length(hBase) - 0.082;
    // Bounded cylinder inside base flange slab (negative inside hole, positive outside)
    float holeCylBase = max(dHoleBase, abs(p.y - SHEET_HT) - 0.12);

    // Upright flange holes: centered at y = 0.74, z = +/- 0.34
    vec2 hVert = vec2(p.y - 0.74, abs(p.z) - 0.34);
    float dHoleVert = length(hVert) - 0.082;
    // Bounded cylinder inside upright flange slab (negative inside hole, positive outside)
    float holeCylVert = max(dHoleVert, abs(p.x - X_VERT) - 0.12);

    // Subtract bounded hole cylinders with subtle beveled punch edge
    float dBracket = smax(dPlate, -holeCylBase, 0.006);
    dBracket = smax(dBracket, -holeCylVert, 0.006);

    return dBracket;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-weight tetrahedral normal (Rule 1)
vec3 calcNormalHero(vec3 p) {
    const float e = 0.00016;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Hero-only soft shadow (Rule 3: clean res = min(res, k*h/t), no ph!)
float softShadowHero(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        if (res < 0.002 || t > tMax) break;
        t += max(h, 0.015);
    }
    return clamp(res, 0.0, 1.0);
}

// Ambient occlusion against hero + bench
float calcAO(vec3 pos, vec3 nor) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.018 + 0.065 * float(i);
        float d = mapScene(pos + h * nor);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.2 * occ, 0.08, 1.0);
}

// -----------------------------------------------------------------------------
// Continuous Sheet-Metal Surface Parameterization (wraps seamlessly over bend)
// -----------------------------------------------------------------------------
struct SheetFrame {
    vec2 uv;        // continuous sheet-surface coordinates (arcLength, z)
    vec3 T;         // world-space tangent along arcLength
    vec3 B;         // world-space bitangent along sheet width z
    float edgeMask; // 1.0 on cut/sheared rims & hole walls, 0.0 on flat/bent faces
    float sideId;   // +1 outer face, -1 inner face (distinct zinc crystal layers)
};

SheetFrame getSheetFrame(vec3 pWorld, vec3 nWorld) {
    vec3 p = toBracketLocal(pWorld);
    vec3 n = normalize(dirToBracketLocal(nWorld));
    vec2 q = p.xy;

    float dHoriz = sdSegment2D(q, vec2(X_BEND, SHEET_HT), vec2(X_MAX, SHEET_HT));
    float dVert  = sdSegment2D(q, vec2(X_VERT, C_Y), vec2(X_VERT, Y_MAX));
    vec2 vc = q - vec2(X_BEND, C_Y);
    float dArc = 1e5;
    if (vc.x < 0.0 && vc.y < 0.0) {
        dArc = abs(length(vc) - BEND_RC);
    }

    float s = 0.0;
    vec3 T_loc = vec3(1.0, 0.0, 0.0);
    vec3 N_ideal = vec3(0.0, 1.0, 0.0);
    float side = 1.0;

    if (dArc <= dHoriz && dArc <= dVert) {
        // On the 90-degree cylindrical bend
        float ang = atan(vc.y, vc.x); // in [-PI, -PI/2]
        float frac = clamp((ang + PI) / (0.5 * PI), 0.0, 1.0);
        s = LEN_V + frac * LEN_ARC;
        vec2 rad = normalize(vc);
        // Tangent follows increasing angle (from vertical down to horizontal right)
        T_loc = vec3(-rad.y, rad.x, 0.0);
        side = (length(vc) > BEND_RC) ? 1.0 : -1.0;
        N_ideal = vec3(rad * side, 0.0);
    } else if (dVert <= dHoriz) {
        // On the vertical upright flange
        s = Y_MAX - clamp(q.y, C_Y, Y_MAX);
        T_loc = vec3(0.0, -1.0, 0.0);
        side = (q.x < X_VERT) ? 1.0 : -1.0;
        N_ideal = vec3(-side, 0.0, 0.0);
    } else {
        // On the horizontal base flange
        s = LEN_V + LEN_ARC + clamp(q.x - X_BEND, 0.0, LEN_H);
        T_loc = vec3(1.0, 0.0, 0.0);
        side = (q.y < SHEET_HT) ? 1.0 : -1.0;
        N_ideal = vec3(0.0, -side, 0.0);
    }

    vec3 B_loc = vec3(0.0, 0.0, 1.0);
    // Ensure right-handed frame relative to actual surface normal
    if (dot(cross(T_loc, B_loc), n) < 0.0) {
        B_loc = -B_loc;
    }

    // Detect sheared outer edges and punched hole walls by comparing normal to ideal face normal
    float faceAlign = abs(dot(n, N_ideal));
    float edgeMask = 1.0 - smoothstep(0.55, 0.88, faceAlign);

    SheetFrame sf;
    sf.uv = vec2(s, p.z);
    sf.T = normalize(dirFromBracketLocal(T_loc));
    sf.B = normalize(dirFromBracketLocal(B_loc));
    sf.edgeMask = edgeMask;
    sf.sideId = side;
    return sf;
}

// -----------------------------------------------------------------------------
// Competitive growth in unrolled sheet coordinates. Each nucleus has
// its own induction time, preferred axis and axial growth rate.
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float phase;
vec3 zinc(vec3 p,vec3 n,vec3 eye){
    SheetFrame f=getSheetFrame(p,n);
    vec2 uv=f.uv;
    float scale=15.*pow(.24,clamp(uOpen,0.,1.));
    vec2 q=uv*scale+vec2(13.1,2.8)*f.sideId;
    vec2 raw=q;q+=.20*(vec2(fbm2(q*2.),fbm2(q*2.+71.))-.47);
    vec2 cell=floor(q),r=fract(q),local=vec2(0),id=cell;
    float first=10.,second=10.;
    for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
        vec2 g=vec2(i,j);
        vec3 seed=hash32(cell+g);
        vec2 v=r-g-.04-.92*seed.xy;
        vec2 axis=hash22(cell+g+17.)-.5;
        float cost=dot(v,v)+1.55*sq(dot(axis,v))+.27*seed.z;
        if(cost<first){
            second=first; first=cost; id=cell+g; local=v;
        }else second=min(second,cost);
    }
    vec3 a=hash32(id+3.71),b=hash32(id+9.78);
    vec2 x=rot2(a.x*TAU)*(local+.89*(raw-q));
    x.y*=1.+.88*a.y;
    float angle=atan(x.y,x.x+1.e-7);
    float arm=floor(angle*3./PI+.5);
    vec2 twig=rot2(arm*PI/3.)*x;
    float armSeed=hash12(id+vec2(mod(arm,6.),5.));
    float rib=twig.x-.57735*abs(twig.y)+.012*valueNoise(x*16.)+armSeed;
    float frost=valueNoise(vec2(rib*32.,twig.y*6.));
    float flake=valueNoise(vec2(rib*13.,twig.y*3.));
    float sector=armSeed;
    float textureZ=.36*(frost-.5)+.25*(flake-.5)+.37*(sector-.5)+.21*bell(twig.y*75.);
    textureZ*=.24+.93*smoothstep(.08,.83,b.y+armSeed*.35);
    float grit=valueNoise(uv*380.)-.5;
    float roll=valueNoise(uv*vec2(25.,510.))-.5;
    float edge=f.edgeMask;
    float punch=min(length(vec2(p.x-.32,abs(p.z)-.34)),length(vec2(p.y-.74,abs(p.z)-.34)));
    float lip=bell((punch-.084)*160.);
    float shear=valueNoise(f.uv*350.)-.5;
    float crossDepth=abs(p.x-X_VERT)<.04?p.x-X_VERT:p.y-SHEET_HT;
    float burnish=smoothstep(.001,.009,crossDepth);
    vec2 slope=(a.yz-.5)*.14+textureZ*.076+.017*vec2(grit,roll);
    slope+=.03*(vec2(fbm2(uv*5.),fbm2(uv*6.+4.))-.47);
    slope=mix(slope,vec2(shear*.09,grit*.08),edge);
    vec3 ns=normalize(n+f.T*slope.x+f.B*slope.y);
    vec3 ray=reflect(-eye,ns);
    float rough=mix(.06+.21*b.y,.095,edge);
    // Finite strip lights. Reflections in the inside corner pick up
    // a second bounce from the other flange, fading at its free end.
    vec3 d=ray;
    vec3 h=p+ray*min(3.,max(0.,(p.x-X_VERT-SHEET_HT)/max(.001,-ray.x)));
    float wall=smoothstep(.0,.12,-ray.x)*smoothstep(.0,.1,n.y)*
       (1.-smoothstep(.53,.86,abs(h.z)))*(1.-smoothstep(.88,1.22,h.y));
    vec3 k=p+ray*min(3.,max(0.,(p.y-2.*SHEET_HT)/max(.001,-ray.y)));
    float base=smoothstep(.0,.12,-ray.y)*smoothstep(.0,.1,n.x)*
       (1.-smoothstep(.53,.85,abs(k.z)))*(1.-smoothstep(.47,.79,k.x));
    d.xy=mix(d.xy,abs(d.xy),vec2(wall,base));
    float bounce=max(wall,base);
    float az=d.z+.55*p.z+.16*(p.x+p.y);
    float light=-.325+.54*sin(phase);
    float band=bell((az-light)/(.096+rough*.81));
    float fill=bell((az+.96)/(.11+rough));
    vec3 env=vec3(.09,.105,.12)*(.65+.45*d.y)
       +vec3(1.16,1.13,1.04)*band*(1.25-rough*2.)
       +vec3(.23,.275,.34)*fill
       +vec3(1.4,1.55,1.7)*bell((d.y-.88)/(.055+rough*.4))
       +vec3(1.3,1.14,.91)*bell((d.x-.97)/.11);
    env*=1.-.56*bounce;
    env+=edge*vec3(.07,.08,.10)*(1.+shear);
    env+=vec3(.095,.104,.12)*bounce*bell((d.x-.71)/.28);
    float ao=calcAO(p,n);
    float brightness=max(.24,.52+.55*b.x+textureZ+.19*grit+.085*roll);
    brightness*=1.-.11*bell((second-first)*58.);
    brightness=mix(brightness,.54+.26*shear+.23*burnish,edge)+.08*lip;
    vec3 metal=mix(vec3(.77,.83,.90),vec3(.99,.95,.89),b.z*.76);
    float fres=pow(1.-clamp(dot(ns,eye),0.,1.),5.);
    if(uLightMode==2)env=env*.46+vec3(1.7,1.35,.98)*bell((d.y-.32)/(.06+rough));
    if(uLightMode==3)env=env*.29+vec3(.75,1.,1.32)*bell((d.z+.91)/(.06+rough));
    return mix(metal,vec3(1.),fres)*brightness*(env+.038)*ao*ao*.59;
}

vec3 bench(vec3 p){
    vec3 l=normalize(vec3(.62,1.,-.72));
    if(uLightMode==2)l=normalize(vec3(.9,.32,.3));
    if(uLightMode==3)l=normalize(vec3(-.62,.65,-.8));
    float sh=softShadowHero(p+.001*vec3(0,1,0),l,3.,5.);
    float dist=mapHero(p);
    float pool=bell(length(p.xz+vec2(.65,.5))*.60);
    float grain=.78+.35*fbm2(p.xz*6.)+.16*(valueNoise(p.xz*245.)-.5);
    return vec3(.039,.052,.068)*grain*(.42+pool)*(.29+.71*sh)
       *(.12+.88*(1.-exp(-dist*14.)));
}
vec3 render(vec2 pixel){
    vec3 target=vec3(.04,.391,0.);
    vec3 view=vec3(3.,2.29,2.29);
    float size=.464;
    if(uCamMode==1){target=vec3(-.293,.516,.365);view=vec3(2.,.87,.76);size=.313;}
    vec3 ro=target+view;
    vec3 w=normalize(view),u=normalize(cross(vec3(0,1,0),w)),v=cross(w,u);
    vec2 uv=(pixel-.5*uResolution)/min(uResolution.y,uResolution.x*.75);
    vec3 rd=normalize((u*uv.x+v*uv.y)*size-w);
    float floorT=-ro.y/min(-.00001,rd.y);
    vec3 ra=(vec3(-.38,-.001,-.69)-ro)/rd,rb=(vec3(.65,1.07,.69)-ro)/rd;
    vec3 lo=min(ra,rb),hi=max(ra,rb);
    float t=max(max(lo.x,lo.y),lo.z),stop=min(min(hi.x,hi.y),min(floorT,hi.z));
    vec3 color;
    bool hit=false;
    for(int i=0;i<105;i++){
        if(t>stop)break;
        float h=mapHero(ro+rd*t);
        if(h<.00012){hit=true;break;}
        t+=h*.94;
    }
    if(hit){
        vec3 p=ro+rd*t;
        color=zinc(p,calcNormalHero(p),-rd);
    }else color=bench(ro+rd*floorT);
    color+=vec3(.00085);
    color*=max(.3,1.-.22*dot(uv,uv));
    return pow(clamp(color*(2.51*color+.03)/(color*(2.43*color+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    phase=TAU*fract(uTime/3.)-2.51;
    vec3 c=.5*(render(gl_FragCoord.xy+vec2(.23,.19))+render(gl_FragCoord.xy-vec2(.23,.19)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
