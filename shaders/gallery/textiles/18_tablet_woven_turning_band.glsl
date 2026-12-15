#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-18-tablet-woven-turning-band
// Tablet-woven turning band — ten 4-strand S/Z-twisted wool warp cords forming
// diagonal herringbone chevrons and a crisp mirror turning-point reversal, with
// live colored warp threads fanning from the fell line through the four corner
// holes of an upright pack of turning birchwood weaving tablets.
// uOpen (0..1): rotates the tablet pack further and fans the warp shed open.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318531;
const float FAR = 18.0;

const float CORD_PITCH = 0.092;
const float FELL_Z=0., CARD_Z=.86, CARD_HALF=.28, HOLE_OFF=.188;
const float PICK=.080;
float turn;
float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.52;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = rot2(0.54) * p * 2.02 + vec2(11.3, -8.7);
        a *= 0.48;
    }
    return s;
}

float loopPhase(){return fract(uTime/3.);}
float bandTwistPhase(float z){
    float d=abs(mod(-z/PICK+5.,10.)-5.);
    d=sqrt(d*d+.07)-.12;
    d=4.88-sqrt(sq(4.88-d)+.07);
    return (d+.127+.027*sin(z*29.))*PI*.5;
}
// Color ID for hole k (0..3) of tablet idx (0..9)
// 1 = woad indigo, 2 = weld gold, 3 = madder crimson, 4 = natural unbleached cream wool
int strandColorId(int idx, int k) {
    // Outer selvedge tablets (0 and 9): sturdy indigo/gold striped borders
    if (idx == 0 || idx == 9) {
        return (k == 0 || k == 2) ? 1 : 2;
    }
    // Inner 8 tablets: symmetric chevron/diamond pattern shifted by 1 hole per card
    int sym = (idx <= 4) ? (idx - 1) : (8 - idx); // 0, 1, 2, 3, 3, 2, 1, 0
    int slot = (k + sym) & 3;
    if (slot == 0) return 3; // madder crimson
    if (slot == 1) return 3; // madder crimson (bold diagonal crimson chevrons)
    if (slot == 2) return 4; // warm natural cream wool
    return 2;                // weld gold accent rib
}

struct BandHit {
    float d;
    int matId;     // 1..4 = wool colors, 5 = birch tablet wood
    float arc;
    float angle;
    vec3 tangent;
    float idSeed;
    vec3 localP;   // local coordinates for tablet wood grain
};

// Warp held between off-frame anchors, with a shallow sag
float bandCenterY(float z){return .411+.035*z+.010*z*z;}
float hand(int i){return i<5?-1.:1.;}
float cardX(int i){return (float(i)-4.5)*.139;}
BandHit emptyHit(){return BandHit(FAR,0,0.,0.,vec3(0.,0.,1.),0.,vec3(0.));}
void yarn(inout BandHit h,vec3 r,vec3 t,float arc,float rad,int dye,float seed){
    float d=length(r)-rad;
    if(d>h.d+.003)return;
    vec3 side=safeNorm(cross(vec3(0,1,0),t));
    float a=atan(dot(r,cross(t,side)),dot(r,side)+1.e-8);
    float u=arc+seed*3.1;
    u+=.0017*sin(47.*u+seed*2.)+.002*sin(17.*u);
    d-=.00067*sin(71.*u+seed)-.00034*sin(137.*u+4.*a);
    d-=rad*.10*cos(u*109.+2.*a);
    if(d<h.d)h=BandHit(d,dye,u,a,t,seed,vec3(0));
}
void segment(inout BandHit h,vec3 p,vec3 a,vec3 b,float start,int dye,float seed){
    vec3 t=normalize(b-a);
    float l=clamp(dot(p-a,t),0.,length(b-a));
    yarn(h,p-a-l*t,t,start+l,.014,dye,seed);
}
BandHit mapHero(vec3 p){
    BandHit h=emptyHit();
    float z=p.z,y=bandCenterY(min(z,CARD_Z));
    float bound=max(abs(p.x)-.708,abs(p.y-y)-(.061+.36*smoothstep(-.10,.40,z)));
    if(bound>.09){h.d=bound*.55;return h;}
    if(z<.08){
        float w=min(z,0.),a=PI*.25+bandTwistPhase(w);
        float omega=(bandTwistPhase(w+.001)-bandTwistPhase(w-.001))*500.;
        int i0=int(clamp(floor(p.x/CORD_PITCH+5.),0.,9.));
        for(int m=-1;m<=1;m++){
            int i=i0+m;
            float x=(float(i)-4.5)*CORD_PITCH;
            if(i<0||i>9||abs(p.x-x)>.14)continue;
            float jitter=.044*sin(w*24.+float(i)*18.)*smoothstep(0.,.08,-w);
            vec2 unit=vec2(cos(a+jitter),sin(a+jitter));
            x+=.0016*sin(w*17.+float(i)*1.5)*smoothstep(0.,.08,-w);
            for(int k=0;k<4;k++){
                vec2 xy=vec2(hand(i)*.026,.033)*unit;
                vec3 t=normalize(vec3(vec2(hand(i)*.026,.033)*vec2(-unit.y,unit.x)*omega+vec2(0,.035+.02*w),1));
                vec3 q=p-vec3(x+xy.x,bandCenterY(w)+xy.y,w);
                if(z<=0.)q-=t*min(dot(q,t),-w/t.z);
                yarn(h,q,t,w*1.15,.0202-.0062*smoothstep(-.09,0.,w),strandColorId(i,k),hash12(vec2(i,k)+3.));
                unit=vec2(-unit.y,unit.x);
            }
        }
        float pick=min(0.,floor(z/PICK+.5))*PICK;
        vec3 q=vec3(max(abs(p.x)-.462,0.),p.y-bandCenterY(pick),z-pick);
        yarn(h,q,vec3(1,0,0),p.x,.009,1,.31);
        float endPick=p.x>0.?0.:-1.;
        float c=(min(0.,floor((z/PICK-endPick+1.5)*.5))*2.+endPick-.5)*PICK;
        if(abs(p.x)>.435){
            vec2 r=vec2(abs(p.x)-.456,z-c);
            float a=atan(r.y,max(.00001,r.x)*2.6);
            vec3 t=normalize(vec3(-sign(p.x)*.38*sin(a),.035,cos(a)));
            vec3 v=vec3(sign(p.x)*(max(0.,r.x)-.015*cos(a)),p.y-y,r.y-.04*sin(a));
            yarn(h,v,t,c+.028*a,.009,1,.32);
        }
    }
    if(z>-.08){
        float yc=bandCenterY(CARD_Z);
        int base=int(clamp(floor(p.x/.139+5.),0.,9.));
        vec2 local=rot2(-turn)*vec2(z-CARD_Z,p.y-yc);
        int extra=z<.82?2:1;
        for(int m=-extra;m<=extra;m++){
            int i=base+m;
            if(i<0||i>9)continue;
            float x=cardX(i),s=hand(i);
            float dx=p.x-x;
            vec2 b=abs(local)-vec2(CARD_HALF-.044);
            float edge=length(max(b,0.))+min(0.,max(b.x,b.y))-.044;
            float cut=.040-length(abs(local)-HOLE_OFF);
            vec2 box=vec2(max(edge,cut),abs(dx)-.010)+.004;
            float d=length(max(box,0.))+min(0.,max(box.x,box.y))-.004;
            if(d<h.d)h=BandHit(d,5,0.,0.,vec3(0),hash12(vec2(i,91)),vec3(dx,local.yx));
            vec2 unit=vec2(.70710678);
            for(int k=0;k<4;k++){
                vec2 corner=rot2(turn)*unit*HOLE_OFF*1.41421356;
                vec3 f=vec3((float(i)-4.5)*CORD_PITCH+s*.026*unit.x,bandCenterY(0.)+.033*unit.y,0);
                vec3 hole=vec3(x,yc+corner.y,CARD_Z+corner.x);
                vec3 a=hole+vec3(s*(.041+.0198*unit.x),0,-.017);
                vec3 b2=hole-vec3(s*(.041-.0198*unit.x),0,-.017);
                vec3 end=vec3(b2.x,yc+.075*unit.y,4.);
                int dye=strandColorId(i,k);
                float seed=hash12(vec2(i,k)+3.);
                // Seat the incoming warp along the tablet face before entering
                // the moving bore. Keep front and return lanes separated.
                // Slab entry of the tension line in tablet space. Include
                // the yarn radius when finding the leading point of contact.
                vec2 origin=rot2(-turn)*vec2(-CARD_Z,f.y-yc);
                vec2 axis=rot2(-turn)*vec2(a.z,a.y-f.y);
                vec2 inv=1./(axis+mix(vec2(-1.e-6),vec2(1.e-6),step(vec2(0),axis)));
                vec2 entry=-origin*inv-(CARD_HALF+.016)*abs(inv);
                vec3 guide=mix(f,a,clamp(max(entry.x,entry.y),.33,.97));
                guide.x=a.x;
                float arc0=length(guide-f),arc1=arc0+length(a-guide);
                if(z<guide.z+.08)segment(h,p,f,guide,0.,dye,seed);
                if(z>guide.z-.08){
                    segment(h,p,guide,a,arc0,dye,seed);
                    segment(h,p,a,b2,arc1,dye,seed);
                    segment(h,p,b2,end,arc1+length(a-b2),dye,seed);
                }
                unit=vec2(-unit.y,unit.x);
            }
        }
    }
    h.d=min(min(h.d,abs(z)+.025),abs(z-.456)+.041)*.79;
    return h;
}
float mapDist(vec3 p) {
    return mapHero(p).d;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.0009;
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Gather a near-tangent wool shell ahead of the opaque hit.
vec3 flyaway;
float coverage;
float traceHero(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    coverage=0.;flyaway=vec3(0);
    float closest=.005;
    float tPrev = t;
    const float hitEps = 0.00042;
    for (int i = 0; i < 120; i++) {
        if (t > tMax) break;
        vec3 p = ro + rd * t;
        BandHit sampleHit=mapHero(p);
        float d=sampleHit.d;
        if(d<closest&&d>.0007&&sampleHit.matId>0&&sampleHit.matId<5){
            closest=d;
            float a=sampleHit.angle+sampleHit.arc*22.;
            vec2 st=vec2(cos(a),sin(a))*14.+sampleHit.arc*vec2(82.,-67.);
            float fluff=vnoise(st)+.47*vnoise(st*2.35);
            coverage=smoothstep(.62,1.31,fluff)*.44*(1.-d/.005);
            flyaway=sampleHit.matId==1?vec3(.06,.094,.13):sampleHit.matId==2?vec3(.48,.242,.058):sampleHit.matId==3?vec3(.285,.046,.035):vec3(.61,.49,.35);
        }
        if (d < hitEps) {
            if (d < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                return 0.5 * (a + b);
            }
            return t;
        }
        tPrev = t;
        t += max(d * 0.78, 0.00028);
    }
    return -1.0;
}

float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.006;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 0.95 || t > 3.2) break;
        float h = mapDist(p);
        if (h < 0.00045) return 0.0;
        res = min(res, kSoft * h / t);
        t += clamp(h, 0.003, 0.15);
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.006 + 0.016 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return max(.19,sat(1.0 - 8.2 * occ));
}

void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir  = safeNorm(vec3(0.55, 0.78, 0.45));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(-0.70, 0.45, 0.38));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(-0.20, 0.36, -0.90));
        rimCol  = vec3(0.28);
    } else if (mode == 2) {
        keyDir  = safeNorm(vec3(0.92, 0.24, -0.26));
        keyCol  = vec3(1.96, 1.62, 1.22);
        fillDir = safeNorm(vec3(-0.62, 0.55, 0.42));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(-0.28, 0.32, -0.88));
        rimCol  = vec3(0.38, 0.44, 0.52);
    } else if (mode == 3) {
        keyDir  = safeNorm(vec3(-0.62, 0.38, -0.70));
        keyCol  = vec3(1.88, 1.56, 1.20);
        fillDir = safeNorm(vec3(0.60, 0.62, 0.50));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(-0.35, 0.24, -0.90));
        rimCol  = vec3(0.84, 0.66, 0.45);
    } else {
        keyDir  = safeNorm(vec3(-0.52, 0.73, -0.44));
        keyCol  = vec3(1.63, 1.53, 1.36);
        fillDir = safeNorm(vec3(-0.72, 0.46, 0.35));
        fillCol = vec3(0.26, 0.32, 0.40);
        rimDir  = safeNorm(vec3(-0.22, 0.35, -0.90));
        rimCol  = vec3(0.46, 0.40, 0.34);
    }
}

// Dark smoked oak historic weaver's workbench
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec2 st=rot2(.47)*p.xz;
    float broad=fbm2(st*vec2(3.,.94));
    st.x+=.074*broad+.013*sin(4.*st.y+2.*broad);
    float grain=fbm2(st*vec2(67.,3.5));
    float fine=vnoise(st*vec2(330.,23.));
    float pores=smoothstep(.68,.95,vnoise(st*vec2(225.,39.)));
    vec3 wood=mix(vec3(.024,.021,.020),vec3(.079,.065,.052),broad*grain*1.6);
    wood*=.85+.30*fine-.26*pores;
    float sh = calcShadow(p + vec3(0.0, 0.006, 0.0), keyDir, 3.5);
    float underBand = exp(-sq(max(abs(p.x) - 0.48, 0.0) * 6.0) - sq(max(abs(p.z + 0.20) - 1.35, 0.0) * 3.5));
    float benchAO = 1.0 - 0.44 * underBand;

    vec3 n = safeNorm(vec3((grain - 0.5) * 0.03, 1.0, (fine - 0.5) * 0.03));
    vec3 v = -rd;
    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir), 0.0);

    vec3 amb = (mode == 1) ? vec3(0.13) : vec3(0.10, 0.105, 0.115);
    vec3 col = wood * (amb * benchAO + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.52);

    vec3 hKey = safeNorm(keyDir + v);
    col += keyCol * pow(max(dot(n, hKey), 0.0), 28.0) * 0.014 * sh;

    float distFade = smoothstep(2.0, 6.2, length(p.xz));
    vec3 horizon = (mode == 1) ? vec3(0.085) : vec3(0.048, 0.046, 0.052);
    return mix(col, horizon, distFade);
}

vec3 shadeHero(vec3 p, vec3 n, vec3 rd, BandHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.003, keyDir, 5.0);
    float ao = calcAO(p, n);

    // Birch tablets with an incised border and orientation marks
    if (hit.matId == 5) {
        vec2 lyz = hit.localP.yz;
        vec2 lp = lyz * vec2(47.0, 4.2) + vec2(hit.idSeed * 11.0, 0.0);
        float wNoise = fbm2(lp * 0.55);
        float rings = 0.5 + 0.5 * sin(lp.x * 1.75 + wNoise * 5.4);
        float fineStreak = vnoise(lyz * vec2(285.0, 17.0) + hit.idSeed * 7.0);
        float pores = smoothstep(0.66, 0.94, vnoise(lyz * vec2(375.0, 38.0) + hit.idSeed * 13.0));
        // Quarter-sawn subtle medullary ray flecks across grain
        float rays = smoothstep(0.68, 0.90, vnoise(lyz * vec2(18.0, 120.0) + hit.idSeed * 5.0));

        // Thread-rub burnished bevel around the 4 drilled corner holes + darkened chamfered rim
        vec2 qHole = abs(lyz) - vec2(HOLE_OFF);
        float rHole = length(qHole);
        float nearHole = 1.0 - smoothstep(0.040, 0.063, rHole);
        float holeRimRing = exp(-sq((rHole - 0.046) / 0.0045));
        float maxEdge = max(abs(lyz.x), abs(lyz.y));
        float nearEdge = smoothstep(CARD_HALF - 0.034, CARD_HALF, maxEdge);

        // Historical incised square framing groove & tiny corner weaver's orientation dot (corner A)
        float faceMask = smoothstep(0.006, 0.010, abs(hit.localP.x));
        float frameGroove = exp(-sq((maxEdge - 0.251) / 0.0032)) * smoothstep(0.044, 0.058, rHole) * faceMask;
        // Subtle corner A orientation ring-dot & opposite corner C double-dot for card tracking
        float dotA = (1.0 - smoothstep(0.008, 0.013, length(lyz - vec2(0.126, 0.126)))) * faceMask;
        float dotC = (1.0 - smoothstep(0.007, 0.011, length(lyz - vec2(-0.126, -0.126)))) * faceMask;
        float inlay = sat(frameGroove * 0.65 + (dotA + dotC) * 0.85);

        vec3 birch = mix(vec3(0.30, 0.175, 0.080), vec3(0.64, 0.44, 0.215), 0.48 * rings + 0.30 * wNoise + 0.22 * fineStreak);
        birch += vec3(0.07, 0.05, 0.025) * rays;
        birch *= (1.0 - 0.26 * pores - 0.34 * nearHole - 0.20 * nearEdge);
        // Burnished dark walnut inlay in incised framing groove & corner dots
        birch = mix(birch, vec3(0.047, 0.022, 0.008), inlay);
        if (mode == 1) {
            float bw = mix(0.24, 0.50, 0.48 * rings + 0.30 * wNoise + 0.22 * fineStreak)
                     * (1.0 - 0.24 * pores - 0.34 * nearHole - 0.20 * nearEdge);
            birch = vec3(mix(bw, 0.10, inlay));
        }

        vec3 nWood = safeNorm(n + vec3(0.0, (rings - 0.5) * 0.08 - frameGroove * 0.14 * sign(lyz.x),
                                            (wNoise - 0.5) * 0.07 - frameGroove * 0.14 * sign(lyz.y)));
        float ndl = max(dot(nWood, keyDir), 0.0);
        float ndf = max(dot(nWood, fillDir), 0.0);
        float ndr = max(dot(nWood, rimDir), 0.0);

        vec3 amb = (mode == 1) ? vec3(0.13) : vec3(0.085, 0.080, 0.080);
        vec3 col = birch * (amb + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.58 + rimCol * ndr * 0.36) * ao;

        vec3 hKey = safeNorm(keyDir + v);
        // Subtle extra satin polish right along the thread-worn hole rim!
        float specPow = mix(36.0, 56.0, holeRimRing);
        float spec = pow(max(dot(nWood, hKey), 0.0), specPow) * (0.28 + 0.24 * holeRimRing) * (1.0 - 0.6 * inlay) * sh;
        float fres = 0.03 + 0.16 * pow(max(1.0 - max(dot(nWood, v), 0.0), 1e-5), 4.0);
        col += keyCol * spec + mix(birch, vec3(0.95, 0.90, 0.82), 0.38) * fres * 0.24 * ao;
        float bounce=sat(dot(nWood,normalize(vec3(.86,.4,-.42))));
        float marks=0.;
        for(int j=0;j<4;j++){
            vec2 r=lyz;
            r=rot2(float(j)*PI*.5)*r;
            marks=max(marks,1.-smoothstep(.001,.003,abs(length(r-vec2(.126))-.019)));
        }
        birch*=1.-.5*marks*faceMask;
        col+=birch*ao*ao*bounce*vec3(.63,.56,.51)*(.74+.49*fineStreak);
        return col;
    }

    // Wool warp strands (1=indigo, 2=weld gold, 3=madder crimson, 4=cream, 6=weft selvedge)
    float plyLobe = abs(cos(hit.arc*54.5+hit.angle));
    float plyCleft = smoothstep(0.03, 0.55, plyLobe);

    // Fibres migrate between plies. Cylindrical coordinates repeat at the seam.
    float u=hit.arc, a=hit.angle;
    float phase=a+u*54.5;
    float drift=.37*sin(2.*phase)+.13*sin(77.*u+3.*a);
    float strand=a+u*27.+.23*drift;
    vec2 q=vec2(cos(strand),sin(strand));
    float detail=smoothstep(290.,1490.,uResolution.y*(uCamMode==1?2.5:1.));
    float staple=vnoise(13.*q+vec2(29.,-18.)*u);
    float grain=vnoise(31.*q+vec2(54.,-57.)*u);
    float lint=vnoise(57.*q+vec2(135.,53.)*u);
    float mottling=vnoise(4.*q+vec2(13.,-18.)*u);
    float dyeVar=(.83+.28*hit.idSeed)*(.72+.55*mottling);
    vec3 albedo, sssTint;
    if (hit.matId == 1) {
        // Deep woad indigo border
        albedo  = vec3(0.012, 0.036, 0.075) * dyeVar;
        sssTint = vec3(0.16, 0.30, 0.54);
    } else if (hit.matId == 2) {
        // Rich weld golden ochre
        albedo  = vec3(0.385, 0.167, 0.029) * dyeVar;
        sssTint = vec3(0.95, 0.66, 0.18);
    } else if (hit.matId == 3) {
        // Deep historical madder crimson
        albedo  = vec3(0.216, 0.018, 0.022) * dyeVar;
        sssTint = vec3(0.88, 0.20, 0.14);
    } else {
        // Unbleached cream wool (4) & weft selvedge (6)
        albedo  = vec3(0.53, 0.417, 0.28) * dyeVar;
        sssTint = vec3(0.92, 0.80, 0.58);
    }

    float grooveAO = mix(0.45, 1.07, plyCleft);
    float fibMod = 1.+(.42+.45*detail)*(staple-.5)+detail*(.52*(grain-.5)+.51*(lint-.5));
    albedo *= grooveAO * fibMod;

    if (mode == 1) {
        float lv = (hit.matId == 1) ? 0.15 : ((hit.matId == 3) ? 0.28 : ((hit.matId == 2) ? 0.48 : 0.72));
        albedo = vec3(lv * dyeVar * grooveAO * fibMod);
        sssTint = vec3(0.55);
    }

    vec3 tDir = safeNorm(hit.tangent);
    vec3 bDir = safeNorm(cross(n, tDir));
    float fibSlope = (staple-grain)*.93+.18*sin(7.*strand+drift)+detail*.65*(lint-.5);
    vec3 nMicro = safeNorm(n + bDir * fibSlope);
    tDir=safeNorm(tDir+bDir*(.36+.18*sin(phase*2.)+.26*(grain-.5)));
    float wrapDiff = sat((dot(nMicro, keyDir) + 0.24) / 1.24);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    vec3 hKey = safeNorm(keyDir + v);
    float th = dot(tDir, hKey);
    float sinTH = sqrt(max(1.0 - th * th, 1e-5));
    float kkSpec = pow(sinTH, 18.0) * max(dot(nMicro, keyDir), 0.0) * sh * (0.35 + 0.65 * staple) * plyCleft;

    float cosV = sat(dot(n, v));
    float fuzzRim = pow(max(1.0 - cosV, 1e-5), 2.5);
    float fuzzBreakup = 0.72 + 0.50 * vnoise(vec2(hit.arc * 125.0, hit.angle * 18.0));

    vec3 amb = (mode == 1)
        ? vec3(0.11 + 0.07 * n.y)
        : mix(vec3(0.052, 0.046, 0.044), vec3(0.125, 0.132, 0.148), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.10 + 0.90 * sh)
                + fillCol * ndf * 0.58
                + rimCol * ndr * 0.40;

    vec3 col = albedo * (amb + direct) * ao;
    col += mix(albedo, vec3(1.0, 0.96, 0.90), 0.36) * keyCol * kkSpec * 0.105 * ao;

    float fuzzStrength = (mode == 3) ? 0.94 : 0.34;
    vec3 fuzzCol = (mode == 1) ? vec3(0.55) : mix(albedo * 1.45, sssTint, 0.50);
    col += fuzzCol * fuzzRim * fuzzBreakup * (0.24 + 0.76 * sh) * fuzzStrength * keyCol * 0.50;

    if (mode == 3) {
        float sss = pow(sat(dot(v, -keyDir) + 0.35), 2.3) * (0.35 + 0.65 * fuzzRim);
        col += sssTint * sss * keyCol * 0.44;
    }

    col+=albedo*ao*vec3(.11,.13,.15)*sat(.5+.5*n.x);
    float nap=smoothstep(.54,.94,lint)*detail;
    col+=sqrt(albedo)*ao*(.025+.25*nap)*(.26+.74*sh)*(.38+fuzzRim);
    return col;
}

// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

vec3 renderSample(vec2 subOff) {
    float ph = loopPhase();
    turn=.61*sin(ph*TAU)+.16*sat(uOpen);

    vec3 eye, at;
    float focal;
    if (uCamMode == 1) {
        // ~2.5x Macro close-up on the turning-point diamond reversal and fell line where
        // 4-strand S/Z twisted cords fan into the 4-hole birchwood weaving tablets
        eye=vec3(.62,1.52,-.92);
        at=vec3(.085,.41,-.426);
        focal=4.06;
    }else{
        eye=vec3(2.54,3.30,-1.48);
        at=vec3(0,.41,.119);
        focal=3.64;
    }
    vec3 fwd   = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up    = cross(right, fwd);

    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + subOff) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    float t = traceHero(eye, rd, groundT);

    if (t < 0.0) {
        if (groundT < FAR) {
            return mix(shadeBench(eye + rd * groundT, rd, uLightMode),flyaway,coverage);
        }
        vec3 bg = (uLightMode == 1) ? vec3(0.085) : vec3(0.048, 0.046, 0.052);
        return bg * (0.94 + 0.12 * sat(rd.y + 0.1));
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    BandHit hit = mapHero(p);
    return mix(shadeHero(p,n,rd,hit,uLightMode),flyaway,coverage*.33);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-0.24,  0.18));
    vec3 c1 = renderSample(vec2( 0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);

    vec3 mapped = acesToneMap(lin * .72);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }

    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
