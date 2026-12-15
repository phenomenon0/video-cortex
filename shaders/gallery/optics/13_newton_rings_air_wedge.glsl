#version 300 es
// Newton rings air wedge: plano-convex crown glass lens clamped against a
// dark-backed optical flat in a three-screw brass micrometer compression ring,
// producing spectral white-light thin-film interference fringes (r_m ~ sqrt(m)).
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

// Apparatus dimensions
const float FLAT_TOP_Y = 0.165;
const float LENS_R = 0.86;
const float LENS_TOP_Y = 0.315;
const float IOR_GLASS = 1.517;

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

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

float sdBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// Original study and references: optics/lib/13_newton_rings_air_wedge.glsl
// Inigo Quilez: rounded box/cylinder distance and tetrahedral normal.
// Krzysztof Narkowicz: ACES fit. See credit.md and THIRD_PARTY_NOTICES.md.
// One drawing unit = 25 mm. The flat translates on an axial stage.
// A 62.5 m radius test surface gives 5 micrometres sag at unit radius.
float gap,dropY;
float sag(float r){return .0002*r*r;}
float band(float r,float y,float a,float b,float lo,float hi,float fillet){
    vec2 d=abs(vec2(r,y)-.5*vec2(a+b,lo+hi))-.5*vec2(b-a,hi-lo)+fillet;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-fillet;
}
vec2 postFrame(vec2 p){
    float a=atan(p.y,p.x+1e-8);
    float sector=floor((a+.48)*3./TAU+.5)*TAU/3.-.48;
    return rot2(sector)*p-vec2(1.065,0.);
}
vec2 mapHero(vec3 p){
    float r=length(p.xz),y=p.y;
    float bottom=FLAT_TOP_Y+sag(r);
    float lens=max(max(bottom-y,y-LENS_TOP_Y),r-LENS_R);
    lens=max(lens,(r-.846+y-LENS_TOP_Y)*.707107);
    vec2 hit=vec2(lens,1.);
    float plateDist=sdCylinderY(p-vec3(0,.115-dropY,0),.815,.05,.006);
    hit=opU(hit,vec2(plateDist,5.));
    float base=sdCylinderY(p-vec3(0,.022,0),1.145,.022,.009);
    base=min(base,sdCylinderY(p-vec3(0,.0545-.5*dropY,0),.79,.0105-.5*dropY,.004));
    base=min(base,band(r,y,.821,1.159,.044,.119,.012));
    base=min(base,band(r,y,.826,.925,.119,bottom,.005));
    // Annular contact land above the ground shoulder, radiused outer lip.
    base=min(base,band(r,y,.808,1.003,.315,.387,.008));
    float gold=band(r,y,.925,1.132,.119,.151,.006);
    gold=min(gold,band(r,y,.826,.848,.387,.394,.003));
    gold=min(gold,band(r,y,.97,.978,.387,.390,.001));
    vec2 q=postFrame(p.xz);
    float d=length(q);
    vec3 sp=vec3(q.x,y,q.y);
    float ear=sdBox(sp-vec3(-.060,.351,0),vec3(.099,.036,.102),.009);
    ear=min(ear,sdCylinderY(sp-vec3(0,.351,0),.102,.036,.009));
    base=min(base,ear);
    base=max(base,min(.038-d,y-.020));
    gold=max(gold,.038-d);
    hit=opU(hit,vec2(base,2.));
    hit=opU(hit,vec2(gold,3.));
    float steel=sdCylinderY(sp-vec3(0,.278,0),.038,.258,.003);
    steel=min(steel,band(d,y,.038,.084,.387,.407,.004));
    steel=min(steel,band(d,y,.038,.047,.151,.315,.003));
    steel=max(steel,-sdBox(sp-vec3(0,.536,0),vec3(.05,.012,.007),.002));
    hit=opU(hit,vec2(steel,4.));
    float nut=band(d,y,.038,.099,.407,.521,.010);
    if(d>.079 && d<.12 && y>.39 && y<.54){
        float cut=.0045*(.5+.5*cos(36.*atan(q.y,q.x)));
        nut=(nut+cut*(1.-smoothstep(.042,.056,abs(y-.464))))*.72;
    }
    return opU(hit,vec2(nut,6.));
}
vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    if (p.y < hero.x) return vec2(p.y, 0.0);
    return hero;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0007;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        // Grazing: low raking light catching brass knurling, degree ticks, and glass bevel
        keyDir = normalize(vec3(-0.78, 0.28, 0.55));
        keyCol = vec3(2.9, 2.65, 2.35);
        rimDir = normalize(vec3(0.75, 0.36, -0.55));
        rimCol = vec3(0.75, 0.95, 1.25);
        envGain = 0.68;
    } else if (mode == 3) {
        // Backlit: bright overhead/rear diffuser panel maximizing interference contrast & rim glow
        keyDir = normalize(vec3(0.15, 0.62, -0.77));
        keyCol = vec3(3.0, 2.95, 2.88);
        rimDir = normalize(vec3(-0.55, 0.45, 0.70));
        rimCol = vec3(0.55, 0.70, 0.88);
        envGain = 0.90;
    } else if (mode == 1) {
        keyDir = normalize(vec3(-0.35, 0.82, 0.45));
        keyCol = vec3(2.25);
        rimDir = normalize(vec3(0.62, 0.52, -0.58));
        rimCol = vec3(1.1);
        envGain = 0.95;
    } else {
        // Hero: balanced overhead softbox + warm-cool side studio accents
        keyDir = normalize(vec3(-0.36, 0.84, 0.40));
        keyCol = vec3(2.35, 2.28, 2.18);
        rimDir = normalize(vec3(0.66, 0.48, -0.58));
        rimCol = vec3(0.95, 1.15, 1.38);
        envGain = 0.92;
    }
}

vec2 traceScene(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    float tPrev = 0.0;
    for (int i = 0; i < 140; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.00055) {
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
        t += clamp(h.x * 0.78, 0.00022, 0.32);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 34; i++) {
        vec2 h = mapHero(p + ldir * t);
        if (h.y == 1.0) {
            res = min(res, 0.76 + 0.24 * clamp(h.x * 4.5 / t, 0.0, 1.0));
            t += clamp(abs(h.x) * 0.75, 0.022, 0.20);
        } else {
            res = min(res, clamp(6.0 * h.x / t, 0.0, 1.0));
            if (res < 0.02) break;
            t += max(h.x * 0.85, 0.015);
        }
        if (t > 3.2) break;
    }
    return clamp(res, 0.05, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.022 * float(i * i);
        float d = mapScene(p + n * h).x;
        ao -= clamp((h - d) / h, 0.0, 1.0) * (0.20 / float(i));
    }
    return clamp(ao, 0.24, 1.0);
}

float noise2D(vec2 p){
    vec2 a=floor(p),b=fract(p);
    b=b*b*(3.-2.*b);
    return mix(mix(hash21(a),hash21(a+vec2(1,0)),b.x),
               mix(hash21(a+vec2(0,1)),hash21(a+1.),b.x),b.y);
}
vec3 room(vec3 p,vec3 ray,float blur){
    vec3 d=normalize(ray+.38*p);
    float x=dot(d,vec3(.916,0.,.401));
    float b=.012+blur;
    float left=1.-smoothstep(.17-b,.17+b,abs(x+.78));
    float right=1.-smoothstep(.056-b,.056+b,abs(x-.47));
    float edge=1.-smoothstep(.035-b,.035+b,abs(d.y-.12));
    return vec3(.032,.047,.067)+vec3(.15,.16,.19)*max(d.y,0.)
         + (vec3(3.,2.65,2.29)*left+vec3(1.5,2.,2.65)*right)*smoothstep(-.26,.3,d.y)
         +vec3(.92,.93,.98)*edge;
}
float tick(float a,float count,float r,float end){
    float arc=abs(fract(a*count/TAU+.5)-.5)*TAU*r/count;
    return (1.-smoothstep(.001,.0035,arc))*(1.-smoothstep(end-.002,end+.002,r));
}
vec3 shadeOpaque(vec3 p,vec3 n,vec3 rd,float id,int mode){
    vec3 key,kc,rim,rc;
    float gain;
    getLighting(mode,key,kc,rim,rc,gain);
    float shadow=calcShadow(p+n*.009,key);
    float r=length(p.xz);
    vec2 uv=p.xz+p.y*vec2(.31,.71);
    float grit=noise2D(uv*320.)-.5;
    if(id==0.){
        float pool=exp(-.42*sq(p.x+1.15)-.21*sq(p.z+.68));
        float stone=.82+.21*noise2D(uv*5.)+.16*noise2D(uv*66.)+.20*grit;
        return vec3(.046,.065,.09)*stone*(.24+pool)*(.26+.74*shadow)
                    *(.32+.68*smoothstep(1.14,1.34,r));
    }
    float ao=calcAO(p,n);
    vec2 local=id==6.||id==4.?postFrame(p.xz):p.xz;
    vec2 axis=local/max(.00001,length(local));
    vec3 radial=vec3(axis.x,0,axis.y);
    vec3 tangent=vec3(-axis.y,0,axis.x);
    float face=smoothstep(.5,.98,abs(n.y));
    float tool=mix(p.y,length(local),face);
    float cut=noise2D(vec2(tool*177.,uv.x*3.))-.5;
    float brush=.45*cut+.55*grit;
    vec3 normal=normalize(n+.047*brush*mix(vec3(0,1,0),radial,face));
    vec3 reflection=reflect(rd,normal);
    vec3 env=room(p,reflection,.1);
    vec3 h=normalize(key-rd);
    float sheen=exp(-sq(dot(h,tangent)/.21)-sq(dot(h,radial)/.65));
    float fill=exp(-sq(dot(normalize(rim-rd),tangent)/.13));
    env+=face*(kc*sheen*shadow*.76+rc*fill*.69);
    vec3 tint=id==2.?vec3(.045,.064,.087):id==4.?vec3(.56,.64,.72):vec3(.83,.446,.136);
    if(id==5.)tint=vec3(.031,.087,.091);
    float fres=pow(clamp(1.+dot(rd,n),0.,1.),5.);
    // The shallow recess below each lug picks up the warm lower flange.
    env+=vec3(.17,.138,.10)*smoothstep(.29,.35,-reflection.y);
    if(id==4. && p.y<.316)env+=.36*room(p,vec3(reflection.x,-reflection.y,reflection.z),.05);
    vec3 c=mix(tint,vec3(.94),fres)*(.054+gain*env*(.15+.85*shadow));
    c*=ao*ao*(1.+.42*brush);
    if(id==3. && p.y<.16){
        float recess=exp(-sq((r-1.098)/.004))+.6*exp(-sq((r-1.083)/.003));
        c*=1.-.69*recess;
    }
    if(id==2. && p.y>.386 && r>.856 && r<.96){
        float a=atan(p.z,p.x)+.48+14.*PI/180.;
        float mark=max(tick(a,180.,r,.886),max(tick(a,36.,r,.91),tick(a,12.,r,.946)));
        c=mix(c,vec3(.72,.68,.56)*(.18+.82*shadow),mark*face);
    }
    return c;
}
// Symmetric glass-air-glass etalon. Each polarisation has a separate
// multiple-reflection denominator. Opposite phase shifts cancel at zero gap.
vec3 airy(vec3 wave,float path,vec2 F){
    vec3 s=sin(PI*path/wave);
    vec3 a=F.x*s*s,b=F.y*s*s;
    return .5*(a/(1.+a)+b/(1.+b));
}
vec3 shadeNewtonLens(vec3 p,vec3 n,vec3 rd,int mode){
    vec3 top=room(p,reflect(rd,n),.012);
    if(n.y<.98){
        // Side port sees the reflected brass shoulder through the crown.
        vec3 side=reflect(rd,n);
        vec3 bounce=room(p,vec3(side.x,-side.y,side.z),.025);
        float h=(p.y-.165)/.15;
        float lip=exp(-sq((h-.11)/.057))+.32*exp(-sq((h-.75)/.10));
        return .085*top+vec3(.06,.18,.17)*bounce*(.15+lip)+vec3(.13,.076,.03)*lip;
    }
    vec3 inside=refract(rd,n,1./IOR_GLASS);
    vec2 q=p.xz+inside.xz*((FLAT_TOP_Y-p.y)/inside.y);
    q+=inside.xz*(sag(length(q))/inside.y);
    vec2 exitPt=2.*q-p.xz;
    float ca=-rd.y,cg=-inside.y;
    float rs=sq((IOR_GLASS*cg-ca)/(IOR_GLASS*cg+ca));
    float rp=sq((IOR_GLASS*ca-cg)/(IOR_GLASS*ca+cg));
    vec2 R=vec2(rs,rp),F=4.*R/((1.-R)*(1.-R));
    float path=2.*ca*(gap+5.*dot(q,q));
    vec3 signal=vec3(0.),norm=vec3(0.);
    for(int i=0;i<36;i++){
        float w=.39+.0085*float(i);
        vec3 d=(vec3(w)-vec3(.613,.537,.457))/vec3(.032,.029,.025);
        vec3 weight=exp(-d*d);
        signal+=weight*airy(vec3(w),path,F);
        norm+=weight;
    }
    signal=mix(signal/norm,vec3(1.,.54,.033)*airy(vec3(.5893),path,F),clamp(uOpen,0.,1.));
    if(mode==1)signal=airy(vec3(.55),path,F);
    float radius=length(q);
    float stop=1.-smoothstep(.748,.808,length(exitPt));
    // Finite illuminated field and return from the bevel on the far path.
    float falloff=exp(-6.6*sq(radius)*sq(radius)-1.38*sq(q.x+.28));
    float rim=length(exitPt);
    vec3 wall=room(p,reflect(rd,vec3(normalize(exitPt+vec2(1.e-6)).x,0.,normalize(exitPt+vec2(1.e-6)).y)),.08);
    vec3 edge=vec3(.029,.07,.085)*wall*(.12+.8*exp(-sq((rim-.832)/.019)));
    // A long strip reflected in the coated front face, with displaced echo.
    vec2 slope=rd.xz/rd.y;
    vec2 axis=vec2(.89,-.456);
    float uv=dot(p.xz-1.4*slope,axis);
    float ghost=dot(exitPt-1.4*slope,axis);
    float bar=1.-smoothstep(.058,.070,abs(uv+.39));
    bar+=.45*exp(-sq((uv+.49)/.009))+.16*(1.-smoothstep(.058,.079,abs(ghost+.39)));
    vec3 reflection=vec3(.048,.066,.087)*bar*(.45+.55*smoothstep(-.5,.6,p.z));
    float power=mode==2?1.75:mode==3?3.6:2.8;
    vec3 plate=signal*power*falloff*(.035+.965*stop)*(1.-smoothstep(.796,.809,radius));
    return plate*vec3(.95,1.,.99)+vec3(.002,.004,.006)+top*.009+reflection+edge*(1.-stop);
}
// ACES Filmic Tonemapping (Narkowicz 2015)
// -----------------------------------------------------------------------------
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

    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // Macro close-up: low oblique view across the open crown-glass air-wedge edge, brass screw,
        // glossy top glass softbox reflection, and dark central Newton contact spot + compressing rings!
        ro = vec3(1.15, 1.75, 2.46);
        ta = vec3(0.01, 0.225, 0.35);
        focal = 5.1;
    } else {
        // Hero 3/4 view: clearly displays the open side inspection gap showing stacked crown-glass lens
        // on black optical flat, aligned three-screw brass micrometer jig, and jewel-like Newton's rings!
        ro = vec3(0.68, 4.03, 3.64);
        ta = vec3(0.0, 0.075, 0.02);
        focal = 4.61;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.040, 0.048, 0.060), vec3(0.085, 0.102, 0.125), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));

    vec3 col;
    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        vec3 n = calcNormal(p);
        if (hit.y == 1.0) {
            col = shadeNewtonLens(p, n, rd, uLightMode);
        } else {
            col = shadeOpaque(p, n, rd, hit.y, uLightMode);
        }
        if (hit.y < 0.5) {
            float fog = smoothstep(8.,16.,hit.x);
            col = mix(col, bg, clamp(fog, 0.0, 0.96));
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

void main() {
    gap=.235*(1.-cos(TAU*(fract(uTime/3.)-.4)))+.22*clamp(uOpen,0.,1.);
    dropY=gap/25000.;
    vec3 c0 = renderSample(gl_FragCoord.xy + vec2(-0.24, 0.18));
    vec3 c1 = renderSample(gl_FragCoord.xy + vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));

    vec3 mapped = acesFilm(linear * 1.12);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
