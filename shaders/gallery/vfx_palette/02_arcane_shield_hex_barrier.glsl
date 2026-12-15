#version 300 es
// Arcane shield hex barrier | original geodesic construction and glyphs retained.
// David Hoskins hash, Krzysztof Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_palette-lib-02-arcane-shield-hex-barrier
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// Unified Arcane Palette (Locked)
const vec3 COL_OBSIDIAN = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT   = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN     = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD     = vec3(1.00, 0.68, 0.18);
const vec3 COL_CORE     = vec3(1.00, 0.96, 0.86);

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const vec3 SPHERE_CENTER = vec3(0.0, 1.06, 0.0);
const float SPHERE_RADIUS = 0.95;

// -----------------------------------------------------------------------------
// Hash & Noise Utilities (NaN-safe, deterministic)
// -----------------------------------------------------------------------------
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

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2D(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    return mix(nxy0, nxy1, u.z);
}

mat2 rot2D(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// -----------------------------------------------------------------------------
// Exact Icosahedral Geodesic Goldberg GP(2,0) Hex/Pentagon Lattice on Sphere
// Zero polar pinching, exact 3-way vertex nodes, exact world cell centers.
// -----------------------------------------------------------------------------
struct GeodesicInfo {
    float edgeDist;
    float nodeDist;
    float cellHash;
    vec3 cellCenter;
    float isPentagon;
};

GeodesicInfo evalGeodesicHex(vec3 dir) {
    // Icosahedral [5, 3] Coxeter reflection plane normal:
    // n1 = (1,0,0), n2 = (0,1,0), n3 = (-0.5, -phi/2, (phi-1)/2)
    const vec3 n3 = vec3(-0.5, -0.80901699437, 0.30901699437);

    // Fundamental domain Voronoi sites for GP(2,0) (30 hexagons at v2 + 12 pentagons at v5)
    const vec3 v2 = vec3(0.0, 0.0, 1.0);
    const vec3 v5 = vec3(0.52573111212, 0.0, 0.85065080835);
    const vec3 v3 = vec3(0.0, 0.35682208977, 0.93417235896);
    // Adjacent hexagon site reflected across n3, and its mirror across n1 (x=0)
    const vec3 s2 = vec3(0.30901699437, 0.50000000000, 0.80901699437);
    const vec3 s3 = vec3(-0.30901699437, 0.50000000000, 0.80901699437);
    // Exact 3-way vertex inside fundamental domain (pentagon + 2 hexagons)
    const vec3 V0 = vec3(0.26800150160, 0.19471449603, 0.94354834406);

    vec3 p = normalize(dir);
    mat3 M = mat3(1.0);

    for (int i = 0; i < 6; i++) {
        if (p.x < 0.0) {
            p.x = -p.x;
            M[0].x = -M[0].x;
            M[1].x = -M[1].x;
            M[2].x = -M[2].x;
        }
        if (p.y < 0.0) {
            p.y = -p.y;
            M[0].y = -M[0].y;
            M[1].y = -M[1].y;
            M[2].y = -M[2].y;
        }
        float t = dot(p, n3);
        if (t < 0.0) {
            p -= 2.0 * t * n3;
            M[0] -= 2.0 * dot(M[0], n3) * n3;
            M[1] -= 2.0 * dot(M[1], n3) * n3;
            M[2] -= 2.0 * dot(M[2], n3) * n3;
        }
    }

    // Evaluate dot similarities to the 4 candidate sites around the fundamental triangle
    float d0 = dot(p, v2);
    float d1 = dot(p, v5);
    float d2 = dot(p, s2);
    float d3 = dot(p, s3);

    vec3 site1 = v2;
    float m1 = d0;
    float isPent = 0.0;

    vec3 site2 = v5;
    float m2 = d1;

    if (d1 > m1) {
        site2 = site1; m2 = m1;
        site1 = v5;    m1 = d1;
        isPent = 1.0;
    }

    if (d2 > m1) {
        site2 = site1; m2 = m1;
        site1 = s2;    m1 = d2;
        isPent = 0.0;
    } else if (d2 > m2) {
        site2 = s2;    m2 = d2;
    }

    if (d3 > m1) {
        site2 = site1; m2 = m1;
        site1 = s3;    m1 = d3;
        isPent = 0.0;
    } else if (d3 > m2) {
        site2 = s3;    m2 = d3;
    }

    float denom = max(length(site1 - site2), 1e-4);
    float edgeDist = max(0.0, (m1 - m2) / denom);
    float nodeDist = min(length(p - V0), length(p - v3));

    vec3 worldCenter = normalize(transpose(M) * site1);
    float cHash = hash13(floor(worldCenter * 100.0 + 0.5));

    GeodesicInfo info;
    info.edgeDist = edgeDist;
    info.nodeDist = nodeDist;
    info.cellHash = cHash;
    info.cellCenter = worldCenter;
    info.isPentagon = isPent;
    return info;
}

// -----------------------------------------------------------------------------
// Analytical Ray-Sphere Intersection
// -----------------------------------------------------------------------------
vec2 intersectSphere(vec3 ro, vec3 rd, vec3 center, float radius) {
    vec3 oc = ro - center;
    float b = dot(oc, rd);
    float c = dot(oc, oc) - radius * radius;
    float h = b * b - c;
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(max(h, 0.0));
    return vec2(-b - h, -b + h);
}

float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a;
    vec2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
    return length(pa - ba * h);
}

float evalRuneSDF(vec2 uv, int type) {
    if (type == 0) {
        // 4-pointed concave arcane star diamond
        vec2 a = abs(uv);
        float d1 = sdSegment(a, vec2(0.0, 0.62), vec2(0.20, 0.20));
        float d2 = sdSegment(a, vec2(0.20, 0.20), vec2(0.62, 0.0));
        float inner = abs(length(a) - 0.14);
        return min(min(d1, d2), inner + 0.03);
    } else if (type == 1) {
        // Twin-pillar arcane 'H' / Gemini sigil
        vec2 p = uv;
        float curveX = 0.22 - 0.07 * cos(p.y * 3.0);
        float pillars = abs(abs(p.x) - curveX);
        pillars = max(pillars, abs(p.y) - 0.52);
        float topBar = sdSegment(vec2(abs(p.x), p.y), vec2(0.0, 0.48), vec2(0.38, 0.54));
        float botBar = sdSegment(vec2(abs(p.x), p.y), vec2(0.0, -0.48), vec2(0.38, -0.54));
        float midBar = sdSegment(p, vec2(-0.22, 0.04), vec2(0.22, 0.04));
        return min(min(pillars, midBar), min(topBar, botBar));
    } else if (type == 2) {
        // Arcane lozenge with inner cross
        vec2 a = abs(uv);
        float d = sdSegment(a, vec2(0.0, 0.58), vec2(0.46, 0.0));
        float c1 = sdSegment(a, vec2(0.0, 0.0), vec2(0.24, 0.24));
        return min(d, c1 + 0.015);
    } else {
        // Arcane chalice / crescent glyph
        float arc = abs(length(uv - vec2(0.0, 0.18)) - 0.34);
        arc = max(arc, uv.y - 0.22);
        float stem = sdSegment(uv, vec2(0.0, -0.16), vec2(0.0, -0.54));
        float base = sdSegment(uv, vec2(-0.28, -0.54), vec2(0.28, -0.54));
        return min(arc, min(stem, base));
    }
}
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

float t, phase, flash, stress, px;
const vec3 blue=vec3(.008,.124,.68), ice=vec3(.035,.68,1.), amber=vec3(1.,.35,.046);
float bell(float x){return exp(-x*x);}
float wire(float d,float w){float b=max(w,px);return bell(d/b)*w/b;}
vec3 grid(vec3 n){
    n.xz=rot2D(.285)*n.xz;
    n.yz=rot2D(-.47)*n.yz;
    n.xy=rot2D(.21)*n.xy;
    return n;
}
// Travel time is proportional to great-circle distance. The tail dies before wrapping.
float pulse(float angle,float width){
    float offset=fract((t-.88-.542*angle)/3.+.5)-.5;
    return bell(offset*3./width);
}
vec3 shell(vec3 n,vec3 rd,bool rear){
    vec3 p=grid(n);
    GeodesicInfo g=evalGeodesicHex(p);
    float d=g.edgeDist, v=g.nodeDist;
    float theta=acos(clamp(p.z,-1.,1.));
    float wave=pulse(theta,.126), charge=pulse(acos(clamp(g.cellCenter.z,-1.,1.)),.24);
    float mu=clamp(abs(dot(n,rd)),0.,1.);
    float f=pow(1.-mu,3.);
    float edge=wire(d,.0045), halo=exp(-d*43.);
    if(rear) return blue*(.008+(.106+wave*1.65)*(edge+halo*.26)+.19*charge+.16*wave)*mu;
    vec3 light=normalize(uLightMode==2?vec3(-1,.18,.05):uLightMode==3?vec3(.42,.62,-1):vec3(.56,.85,.36));
    float diffuse=max(0.,dot(n,light));
    float facet=max(0.,dot(g.cellCenter,grid(light)));
    if(uLightMode==1) return vec3(.03+.17*diffuse+.06*facet+.16*halo+.38*edge+.24*wire(v,.022)+f*.15);

    // Flux filaments follow a warped scalar field on the glass.
    vec3 clock=vec3(cos(phase),sin(phase),cos(2.*phase));
    vec3 q=p*3.8+.29*clock;
    float a=noise3D(q);
    float b=noise3D(2.1*q+2.4*a);
    float c=noise3D(4.25*q+3.*b+clock*.4);
    float cloud=.49*a+.32*b+.19*c;
    float silk=bell((cloud-.51)*48.)+.48*bell((cloud-.545)*98.);
    float power=.42+.64*g.cellHash+1.19*charge;
    vec3 col=blue*(.011+.045*facet+.10*cloud*cloud+.062*charge)*power;
    col+=ice*(.005+.042*wave+.026*halo)*silk;
    col+=blue*(.38*halo+.06*exp(-d*9.))*power;
    col+=ice*(edge*1.44+.125*halo+.14*wire(d-.021,.002))*power;
    // Split conductor with a gilded collar around each three-way junction.
    float collar=wire(v-.028,.0032)+wire(v-.037,.0013);
    col*=1.-.95*bell(v/.046);
    col+=amber*(collar*.74+wire(v,.011)*3.2+exp(-v*44.)*.56)*(1.+wave);
    col+=COL_CORE*wire(v,.005);
    col+=ice*(wire(d-.037,.0016)*(1.-smoothstep(.08,.15,v))*.18);
    vec3 r=reflect(rd,n);
    float spec=length(r-light);
    col+=COL_CYAN*(.17*bell(spec/.28)+.84*bell(spec/.078))*(.44+cloud);
    col+=ice*(f*f*(1.9+diffuse*3.)+.024*diffuse*diffuse);
    col+=blue*(.094*wave+.048*pulse(theta-.24,.04));
    col+=ice*wave*(.014+.22*silk+.51*halo);
    // Branching discharge confined to the struck cap. Angular noise is periodic.
    vec2 radial=p.xy/max(.00001,length(p.xy));
    float root=noise2D(radial*12.);
    float split=fbm2D(radial*5.+theta*4.);
    float arc=abs(fract(atan(p.y,p.x+1e-7)*13./TAU+.72*split+.1*c)-.5)*theta;
    float branch=abs(fract(atan(p.y,p.x+1e-7)*13./TAU+.72*split+.1*c+2.*(a-.5))-.5)*theta;
    float sparks=(wire(arc,.0045)+.45*wire(branch,.0027)*bell((a-.5)/.135))*smoothstep(0.,.07,theta)*exp(-theta*4.5);
    float front=theta+.23*(cloud-.5);
    col+=ice*pulse(front,.018)*(.03+.18*silk+.16*cloud);
    col+=amber*flash*exp(-theta*6.)*bell(arc/.026)*1.7;
    float core=exp(-theta*13.);
    float rays=pow(root,9.)*exp(-theta*8.);
    col+=amber*(.015+flash+stress*.65)*(core*2.4+rays*9.+sparks*4.);
    col+=COL_CORE*(.052+flash)*(bell(theta/.034)*6.+core*.34);
    return col;
}

vec3 floorLight(vec2 x,vec3 rd){
    float r=length(x), ang=atan(x.y,x.x+1e-7);
    vec2 st=rot2D(.49)*x*1.4;
    vec2 joint=abs(fract(st)-.5);
    float grout=.5-max(joint.x,joint.y);
    float wet=fbm2D(x*5.);
    float grain=noise2D(x*180.);
    vec3 col=COL_OBSIDIAN*(.11+.24*wet+.09*grain);
    float spoke=abs(fract(ang*36./TAU+.5)-.5);
    float marks=wire(r-.91,.006)+wire(r-1.104,.004)+wire(r-1.13,.0025);
    float tick=bell(spoke/.058)*bell((r-.864)/.023);
    float j=ang*24./TAU;
    vec2 uv=vec2((fract(j+.5)-.5)*TAU/24.,r-1.005)/.118;
    float glyph=evalRuneSDF(uv,int(mod(floor(j+.5),4.)));
    float returnWave=bell((t-1.83-.49*r)/.155)*(1.-smoothstep(2.7,3.,t));
    col+=ice*returnWave*(.055+.3*wet)*exp(-r*.84);
    float power=.43+.84*returnWave+.32*cos(phase*2.-ang*4.)+.25*flash;
    col+=ice*(marks*.32+tick*.48+bell((r-.91)/.035)*.09)*power;
    col+=amber*(bell(glyph/.055)+.12*exp(-glyph*6.))*power;
    col+=blue*(.33*exp(-r*1.8)+.25*bell((r-.76)/.18))*(.7+wet);
    // Rough planar reflection sampled at a perturbed mirror ray.
    vec3 rr=normalize(vec3(rd.x,-rd.y,rd.z)+.013*(vec3(grain,wet,noise2D(x*68.))-.5));
    vec3 origin=vec3(x.x,0,x.y);
    vec2 hit=intersectSphere(origin,rr,SPHERE_CENTER,SPHERE_RADIUS);
    if(hit.x>0.){
        vec3 n=normalize(origin+rr*hit.x-SPHERE_CENTER);
        GeodesicInfo g=evalGeodesicHex(grid(n));
        float slope=abs(dot(n,rr));
        col+=ice*(.026+.37*exp(-g.edgeDist*29.)+.11*bell(slope*3.))*wet*smoothstep(.0,.28,slope);
    }
    col*=.34+.66*smoothstep(.002,.013,grout);
    return mix(col,COL_OBSIDIAN*.088,smoothstep(1.3,5.,r));
}
void main(){
    vec2 res=max(uResolution,vec2(1));
    vec2 uv=(gl_FragCoord.xy-.5*res)/min(res.x,res.y);
    t=3.*fract(uTime/3.);phase=t*TAU/3.;
    stress=clamp(uOpen,0.,1.);
    flash=bell((t-.95)/.36)*smoothstep(0.,.38,t);
    vec3 ro=vec3(0,2.14,3.18), target=vec3(0,.781,0);
    float lens=1.13;
    if(uCamMode==1){ro=vec3(.38,1.7,2.47);target=vec3(-.11,1.38,.77);lens=1.72;}
    vec3 fw=normalize(target-ro),right=normalize(cross(fw,vec3(0,1,0))),up=cross(right,fw);
    vec3 rd=normalize(fw*lens+right*uv.x+up*uv.y);
    px=2.5/(lens*min(res.x,res.y));
    vec2 hit=intersectSphere(ro,rd,SPHERE_CENTER,SPHERE_RADIUS);
    vec3 col=COL_OBSIDIAN*.088;
    if(rd.y<-.05)col=floorLight(ro.xz-rd.xz*ro.y/rd.y,rd);
    vec3 axis=SPHERE_CENTER-ro;
    float rim=length(cross(axis,rd))-SPHERE_RADIUS;
    if(uLightMode!=1)col+=blue*(.16*exp(-abs(rim)*8.)+.26*exp(-abs(rim)*56.));
    if(hit.x>0.){
        vec3 n=normalize(rd*hit.x-axis),back=normalize(rd*hit.y-axis);
        vec3 body=col*.16*exp(-vec3(2.9,2.,1.7)*(hit.y-hit.x))+shell(back,rd,true);
        if(uLightMode==1)body=vec3(0);
        col=mix(col,body+shell(n,rd,false),smoothstep(0.,px,-rim));
    }
    // Sparse suspended embers in a rising annulus.
    if(uLightMode!=1)for(int i=0;i<84;i++){
        vec2 h=hash22(vec2(i,14));
        float age=fract(t/3.+h.y);
        float ang=h.x*TAU+age*.63;
        vec3 pos=vec3(cos(ang)*1.27,.035+age*1.99,sin(ang)*1.27);
        vec3 delta=pos-ro;
        float z=dot(delta,fw);
        vec2 s=vec2(dot(delta,right),dot(delta,up))*lens/z-uv;
        float ds=length(s*vec2(1.,.73));
        float vis=hit.x>0.?smoothstep(-.04,.04,hit.x-dot(delta,rd)):1.;
        float fade=sin(age*PI)*smoothstep(.0,.08,.5-abs(uv.y));
        col+=amber*vis*fade*fade*(1.9*bell(ds/(.0008+.0017*h.x))+.11*exp(-ds*127.));
    }
    if(uLightMode==1)col=vec3(dot(col,vec3(.21,.72,.07)));
    col=acesToneMap(.74*col+.0025);
    fragColor=vec4(pow(col,vec3(1./2.2)),1.);
}
