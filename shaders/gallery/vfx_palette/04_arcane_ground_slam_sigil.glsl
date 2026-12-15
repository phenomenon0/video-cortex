#version 300 es
// Arcane ground slam sigil | vfx_palette/04. Original palette and rune alphabet retained.
// David Hoskins hash, Inigo Quilez distance primitives, Krzysztof Narkowicz ACES fit.
// See credit.md#shader-vfx_palette-lib-04-arcane-ground-slam-sigil and THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// UNIFIED ARCANE PALETTE (LOCKED)
// ============================================================================
const vec3 COL_OBSIDIAN   = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT     = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN       = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD       = vec3(1.00, 0.68, 0.18);
const vec3 COL_WHITE_GOLD = vec3(1.00, 0.96, 0.86);

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ============================================================================
// MATH & NOISE UTILITIES
// ============================================================================
mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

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

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(13.7, 7.3);
        a *= 0.5;
    }
    return v;
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0, 0, 0));
    float n100 = hash13(i + vec3(1, 0, 0));
    float n010 = hash13(i + vec3(0, 1, 0));
    float n110 = hash13(i + vec3(1, 1, 0));
    float n001 = hash13(i + vec3(0, 0, 1));
    float n101 = hash13(i + vec3(1, 0, 1));
    float n011 = hash13(i + vec3(0, 1, 1));
    float n111 = hash13(i + vec3(1, 1, 1));
    return mix(
        mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
        mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
        u.z
    );
}

// ============================================================================
// 2D DISTANCE PRIMITIVES FOR RUNES & SIGIL
// ============================================================================
float sdSeg2(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

float sdEqTri2(vec2 p, float r) {
    const float k = 1.7320508;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) * 0.5;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}

// Procedural geometric rune in local box [-0.5, 0.5]^2
float sdArcaneRune(vec2 p, int id) {
    float d = 1e5;
    int m = id % 12;
    if (m == 0) {
        // Hourglass / Dagaz
        d = min(d, sdSeg2(p, vec2(-0.32, -0.35), vec2(0.32, 0.35)));
        d = min(d, sdSeg2(p, vec2(-0.32, 0.35), vec2(0.32, -0.35)));
        d = min(d, sdSeg2(p, vec2(-0.32, -0.35), vec2(0.32, -0.35)));
        d = min(d, sdSeg2(p, vec2(-0.32, 0.35), vec2(0.32, 0.35)));
    } else if (m == 1) {
        // Solar circle with center dot & bars
        d = min(d, abs(length(p) - 0.28));
        d = min(d, length(p) - 0.05);
        d = min(d, sdSeg2(p, vec2(-0.38, 0.0), vec2(-0.28, 0.0)));
        d = min(d, sdSeg2(p, vec2(0.28, 0.0), vec2(0.38, 0.0)));
    } else if (m == 2) {
        // Othala-like diamond with legs
        vec2 q = vec2(abs(p.x), p.y);
        d = min(d, sdSeg2(q, vec2(0.0, 0.36), vec2(0.28, 0.06)));
        d = min(d, sdSeg2(q, vec2(0.28, 0.06), vec2(0.0, -0.18)));
        d = min(d, sdSeg2(q, vec2(0.0, -0.18), vec2(0.30, -0.36)));
    } else if (m == 3) {
        // Arcane A / compass glyph
        vec2 q = vec2(abs(p.x), p.y);
        d = min(d, sdSeg2(q, vec2(0.0, 0.36), vec2(0.30, -0.36)));
        d = min(d, sdSeg2(p, vec2(-0.22, -0.06), vec2(0.22, -0.06)));
        d = min(d, sdSeg2(p, vec2(-0.18, 0.22), vec2(0.18, 0.22)));
    } else if (m == 4) {
        // K-rune / Kenaz twin
        d = min(d, sdSeg2(p, vec2(-0.22, -0.36), vec2(-0.22, 0.36)));
        d = min(d, sdSeg2(p, vec2(-0.22, 0.02), vec2(0.28, 0.34)));
        d = min(d, sdSeg2(p, vec2(-0.22, -0.02), vec2(0.28, -0.34)));
        d = min(d, sdSeg2(p, vec2(0.06, -0.16), vec2(0.32, 0.0)));
    } else if (m == 5) {
        // Berkano / B-sigil
        d = min(d, sdSeg2(p, vec2(-0.24, -0.36), vec2(-0.24, 0.36)));
        d = min(d, sdSeg2(p, vec2(-0.24, 0.36), vec2(0.22, 0.18)));
        d = min(d, sdSeg2(p, vec2(0.22, 0.18), vec2(-0.24, 0.0)));
        d = min(d, sdSeg2(p, vec2(-0.24, 0.0), vec2(0.26, -0.18)));
        d = min(d, sdSeg2(p, vec2(0.26, -0.18), vec2(-0.24, -0.36)));
    } else if (m == 6) {
        // Algiz / trident star
        vec2 q = vec2(abs(p.x), p.y);
        d = min(d, sdSeg2(p, vec2(0.0, -0.36), vec2(0.0, 0.36)));
        d = min(d, sdSeg2(q, vec2(0.0, 0.02), vec2(0.30, 0.34)));
        d = min(d, sdSeg2(q, vec2(0.0, -0.12), vec2(0.24, -0.34)));
    } else if (m == 7) {
        // Ansuz / twin chevron staff
        d = min(d, sdSeg2(p, vec2(-0.22, -0.36), vec2(-0.22, 0.36)));
        d = min(d, sdSeg2(p, vec2(-0.22, 0.36), vec2(0.28, 0.10)));
        d = min(d, sdSeg2(p, vec2(-0.22, 0.06), vec2(0.28, -0.20)));
        d = min(d, sdSeg2(p, vec2(-0.34, -0.36), vec2(0.08, -0.36)));
    } else if (m == 8) {
        // Wheel / 6-spoke rune
        d = min(d, abs(length(p) - 0.30));
        d = min(d, sdSeg2(p, vec2(-0.30, 0.0), vec2(0.30, 0.0)));
        d = min(d, sdSeg2(p, vec2(-0.15, -0.26), vec2(0.15, 0.26)));
        d = min(d, sdSeg2(p, vec2(-0.15, 0.26), vec2(0.15, -0.26)));
    } else if (m == 9) {
        // Gate / Pi pillars
        d = min(d, sdSeg2(p, vec2(-0.34, 0.32), vec2(0.34, 0.32)));
        d = min(d, sdSeg2(p, vec2(-0.18, 0.32), vec2(-0.18, -0.36)));
        d = min(d, sdSeg2(p, vec2(0.18, 0.32), vec2(0.18, -0.36)));
        d = min(d, sdSeg2(p, vec2(-0.34, -0.36), vec2(0.34, -0.36)));
    } else if (m == 10) {
        // Crossed twin spear
        d = min(d, sdSeg2(p, vec2(-0.30, -0.34), vec2(0.30, 0.34)));
        d = min(d, sdSeg2(p, vec2(-0.30, 0.34), vec2(0.30, -0.34)));
        d = min(d, sdSeg2(p, vec2(-0.34, 0.0), vec2(0.34, 0.0)));
    } else {
        // Crescent & staff
        d = min(d, sdSeg2(p, vec2(0.0, -0.36), vec2(0.0, 0.36)));
        d = min(d, abs(length(p - vec2(0.0, 0.14)) - 0.20));
        d = min(d, sdSeg2(p, vec2(-0.28, -0.18), vec2(0.28, -0.18)));
    }
    return d;
}
float t,phase,burst,lift,op,px,base;
vec3 key;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec2 dir(float a){return vec2(cos(a),sin(a));}

// Convex hexagonal bipyramids with a prismatic waist. Clip the viewing ray
// against all eighteen faces, retaining entry and exit planes for transmission.
struct Gem {vec3 c; mat3 axes; float w; float h; float tip;};
Gem gem(int i){
    float f=float(i);
    vec3 c,axis;
    float w,h,tip,yaw=.37*f;
    if(i==0){
        w=.217; h=.292; tip=.327;
        axis=vec3(0,1,0); c=vec3(0,base+h+tip,0);
        yaw=.34+.35*sin(phase-.9);
    }else if(i<=6){
        vec2 d=dir(f*PI/3.+.14);
        float a=.42+.39*hash12(vec2(f,4));
        axis=vec3(d.x*sin(a),cos(a),d.y*sin(a));
        w=.084+.055*hash12(vec2(f,6)); tip=w*1.88; h=.48;
        float reach=(.44+.53*hash12(vec2(f,9))+.09*op)*lift;
        c=vec3(.365*d.x,0,.365*d.y)+axis*(reach-h-tip);
    }else{
        float k=f-7.;
        float side=mod(k,2.)*2.-1.;
        float e=smoothstep(.55,1.08,t)*(1.-smoothstep(1.65,2.94,t));
        // Deliberately separate the three flight lanes in both depth and radius.
        vec3 lane=k<2.?vec3(.49,1.21,-.86):k<4.?vec3(1.10,1.12,-.23):vec3(1.43,.82,.29);
        w=k<2.?.044:k<4.?.077:.035;
        h=1.85*w; tip=w*1.68;
        float y=.36+.048*sin(phase+f)+e*(lane.y-.36+.093*side*cos(f)+.09*op);
        c=vec3(side*(lane.x+.07*e+.055*op),y,lane.z);
        axis=normalize(vec3(side*(.42+.42*sin(phase+f)),1,.18*cos(f+phase)));
        yaw+=phase;
    }
    vec3 x=normalize(cross(axis,vec3(0,0,1)));
    vec3 z=cross(x,axis);
    return Gem(c,mat3(x*cos(yaw)+z*sin(yaw),axis,z*cos(yaw)-x*sin(yaw)),w,h,tip);
}
void clipFace(vec3 o,vec3 d,vec3 n,float b,inout vec2 span,inout vec3 en,inout vec3 ex){
    float v=dot(d,n);
    float s=(b-dot(o,n))/((v<0.?-1.:1.)*max(abs(v),1e-7));
    if(v<0.){if(s>span.x){span.x=s;en=n;}}
    else if(s<span.y){span.y=s;ex=n;}
}
vec2 cut(Gem g,vec3 o,vec3 d,out vec3 en,out vec3 ex){
    vec2 span=vec2(-100,100);
    en=ex=vec3(0);
    float b=g.w/g.tip;
    for(int j=0;j<6;j++){
        vec2 a=dir(float(j)*PI/3.);
        vec3 n=vec3(a.x,0,a.y);
        clipFace(o,d,n,g.w,span,en,ex);
        n.y=b; clipFace(o,d,n,g.w+b*g.h,span,en,ex);
        n.y=-b;clipFace(o,d,n,g.w+b*g.h,span,en,ex);
    }
    return span;
}
vec3 crystal(Gem g,vec3 p,vec3 d,vec3 n){
    n=normalize(n);
    vec3 N=g.axes*n;
    vec3 rd=g.axes*d;
    vec3 tr=refract(d,n,1./1.54),dummy,exitN;
    float path=max(0.,cut(g,p,tr,dummy,exitN).y);
    vec3 q=p+tr*path;
    exitN=normalize(exitN);
    vec3 bounce=reflect(tr,exitN);
    vec3 back;
    float path2=max(0.,cut(g,q,bounce,dummy,back).y);
    vec3 inner=q+bounce*path2;
    float edge=1e3;
    for(int j=0;j<6;j++){
        vec2 a=dir(float(j)*PI/3.);
        vec3 m=vec3(a.x,0,a.y);
        if(dot(n,m)<.999) edge=min(edge,g.w-dot(m,p));
        m.y=sign(p.y)*g.w/g.tip;
        if(dot(n,normalize(m))<.999) edge=min(edge,g.w+m.y*sign(p.y)*g.h-dot(m,p));
    }
    float bevel=bell(edge/(.0025+.36*px));
    float fres=.045+.955*pow(sat(1.+dot(n,d)),5.);
    float lit=max(0.,dot(N,key));
    if(uLightMode==1)return vec3(.05+.41*lit+.09*N.z+.22*bevel+.14*fres+.06);
    vec3 R=reflect(rd,N);
    vec3 B=g.axes*normalize(back);
    float facet=sq(.5+.5*dot(B,key));
    float bands=fbm2(vec2(inner.x*16.+inner.z*8.,inner.y*29.));
    float fire=bell((inner.y+.14+.10*sin(phase)+.09*bands)*11.);
    float vein=bell((bands-.56)*27.);
    vec3 trans=exp(-vec3(15.,7.8,1.9)*(path+.48*path2));
    vec3 col=trans*(.032+facet*1.48)*vec3(.55,1.4,1.85);
    col+=vec3(.003,.025,.16)*(.15+lit);
    col+=vec3(.012,.6,1.25)*(.07+.93*facet)*(.11+fire+.27*vein)*(.55+burst);
    col+=vec3(.23,.85,1.)*(.37*bevel+fres*.55+1.2*bell((R.x+.62)*12.)*sat(R.y+.3));
    float stripe=dot(g.axes*bounce,normalize(vec3(.58,.73,-.36)));
    col+=vec3(.44,.84,1.)*bell((stripe-.42+.065*(bands-.5))*24.)*.8;
    col+=vec3(.07,.39,1.)*bell((q.y+g.h-.017)*62.)*.47;
    col+=COL_WHITE_GOLD*pow(sat(dot(R,key)),48.)*2.;
    vec3 world=g.c+g.axes*p;
    float ring=length(world.xz-R.xz*world.y/min(-.04,R.y));
    col+=vec3(1.,.45,.075)*smoothstep(.02,.3,-R.y)*(.55*bell((ring-1.44)*18.)+.19*bell((ring-1.1)*20.));
    return col;
}
float seal(vec2 p){
    float r=length(p),a=atan(p.y,p.x+1e-8);
    float stepA=PI/6.;
    float id=floor(a/stepA+.5);
    float x=mod(a+stepA*.5,stepA)-stepA*.5;
    float y=stepA*.5-abs(x);
    float rune=sdArcaneRune(vec2(x*3.72,(r-1.292)*3.17),int(mod(id,12.)))*.315-.012;
    float border=min(abs(r-1.514)-.009,abs(r-1.46)-.004);
    border=min(border,min(abs(r-1.12)-.008,abs(r-1.073)-.004));
    float diamond=abs(abs(r-1.292)*.40+y*1.29-.061)-.006;
    diamond=min(diamond,length(vec2(y*1.29,r-1.292))-.018);
    float ticks=max(abs(mod(a+PI/144.,TAU/144.)-PI/144.)*r-.004,abs(r-1.486)-.013);
    float star=min(abs(sdEqTri2(p,.855)),abs(sdEqTri2(-p,.855)))-.009;
    float inner=min(abs(sdEqTri2(p,.762)),abs(sdEqTri2(-p,.762)))-.004;
    float knot=abs(length(vec2(r*cos(x)-.986,r*sin(x)))-.051)-.006;
    knot=max(knot,.25-abs(sin(a*3.)));
    return min(min(rune,diamond),min(min(ticks,border),min(min(star,inner),min(knot,abs(r-.452)-.009))));
}
vec3 floorColor(vec2 p,vec3 rd,float shadow,vec3 mirror){
    float r=length(p),a=atan(p.y,p.x+1e-8);
    vec2 u=rot2(.38)*p;
    float grain=fbm2(u*56.);
    float cloud=fbm2(u*3.+grain*.26);
    vec2 cell=abs(fract(u*.81+.5)-.5);
    float seam=.5-max(cell.x,cell.y)+.008*(grain-.5);
    float joint=smoothstep(.002,.012,seam);
    float wet=smoothstep(.24,.66,cloud+.28*(grain-.5));
    float spec=bell((dot(normalize(key-rd),vec3(1,0,0))+.37*(grain-.5))*5.);
    float fade=exp(-.17*r*r);
    vec3 stone=COL_OBSIDIAN*(.028+.42*cloud*cloud+.09*grain+.30*wet*spec)*(.25+.75*joint);
    stone+=COL_COBALT*.048*bell((seam-.011)*240.)*grain;
    stone*=shadow*fade;
    stone+=mirror*joint*(.005+.095*wet*wet)*fade;
    float fissure=5.;
    float warp=(fbm2(p*9.)-.47)*.094+(grain-.48)*.015;
    for(int i=0;i<6;i++){
        float f=float(i);
        vec2 b=rot2(f*PI/3.+.14)*p;
        float h=hash12(vec2(f,26));
        float reach=1.54+.39*h+.13*op;
        float v=b.y+warp+.13*(vnoise2(vec2(b.x*4.,f))-.5);
        float mainD=max(abs(v)-.018*sat(1.-b.x/reach),max(.1-b.x,b.x-reach));
        float branch=abs(v-(b.x-.79)*(.55-h*1.05))-.004;
        fissure=min(fissure,min(mainD,max(branch,max(.79-b.x,b.x-reach*.89))));
    }
    float width=px*1.1;
    float cutout=1.-smoothstep(-width,width,fissure);
    float d=seal(rot2(.21)*p);
    float line=1.-smoothstep(-width,width,d);
    float energy=.54+.37*sq(.5+.5*cos(3.*a-2.*phase))+.72*burst+.22*op;
    float wave=(t-.53)*2.54;
    float shock=bell((r-wave+warp)*10.)*smoothstep(.53,.68,t)*(1.-smoothstep(1.12,1.57,t));
    float charge=.06+.93*smoothstep(r-.29,r+.12,wave)*(1.-smoothstep(1.35,2.58,t));
    if(uLightMode==1)return vec3(.046+.18*joint*shadow*cloud+.19*line)*(1.-.78*cutout);
    vec3 gold=vec3(1.,.395,.053);
    stone+=energy*(1.-cutout)*((gold+COL_WHITE_GOLD*.23)*line*1.62+gold*(.34*exp(-max(d,0.)*61.)+.077*exp(-max(d,0.)*12.)))*(.6+.85*grain);
    stone+=charge*(vec3(.16,1.,1.6)*cutout+COL_COBALT*.46*exp(-max(fissure,0.)*31.));
    stone+=shock*COL_CYAN*(.03+.39*smoothstep(.46,.76,cloud+warp));
    stone+=COL_CYAN*(.26+burst)*exp(-r*5.);
    return stone;
}
vec3 render(vec2 uv){
    vec3 rd=normalize(vec3(0,-.62,-.785));
    vec3 up=vec3(0,-rd.z,rd.y);
    vec3 ro=vec3(0,.54,0)+vec3(uv.x,0,0)+up*uv.y-rd*5.;
    float farT=-ro.y/rd.y;
    vec3 ground=ro+farT*rd;
    float hit=farT,shadow=1.,refT=20.;
    vec3 reflected=reflect(rd,vec3(0,1,0));
    vec3 mirror=vec3(0),col=vec3(0);
    vec2 ripple=vec2(fbm2(ground.xz*42.),fbm2(ground.xz*33.+4.))-.47;
    reflected=normalize(reflected+vec3(ripple.x,0,ripple.y)*.146);
    for(int i=0;i<13;i++){
        Gem g=gem(i);
        vec3 o=(ro-g.c)*g.axes, d=rd*g.axes;
        float bound=g.h+g.tip;
        vec3 v=o-d*dot(o,d);
        vec3 n,m;
        if(dot(v,v)<bound*bound){
            vec2 span=cut(g,o,d,n,m);
            if(span.x<span.y && span.x<hit){
                hit=span.x;
                col=crystal(g,o+hit*d,d,n);
            }
        }
        vec3 l=ground-g.c;
        vec3 axis=g.axes[1];
        vec2 proj=axis.xz-key.xz*axis.y/key.y;
        vec2 c=l.xz-key.xz*l.y/key.y;
        float low=clamp(-g.c.y/axis.y,-g.h,g.h+g.tip);
        float visible=smoothstep(0.,g.tip,g.c.y/axis.y+g.h+g.tip);
        float s=sdSeg2(c,proj*low,proj*(g.h+.55*g.tip));
        shadow*=1.-.63*visible*(1.-smoothstep(.4*g.w,1.8*g.w+.25*max(0.,g.c.y),s));
        vec3 refl=reflected*g.axes;
        vec3 org=l*g.axes;
        v=org-refl*dot(org,refl);
        if(dot(v,v)<bound*bound){
            vec2 span=cut(g,org,refl,n,m);
            if(span.x>0. && span.x<span.y && span.x<refT){
                refT=span.x;
                mirror=COL_CYAN*(.28+.64*abs(dot(normalize(n),refl)));
            }
        }
    }
    if(hit==farT)col=floorColor(ground.xz,rd,shadow,mirror);
    if(uLightMode==1)return col;
    // Converging filaments from the fracture to the lower terminal.
    vec3 last=vec3(0);
    float arc=3.;
    for(int j=1;j<=22;j++){
        float f=float(j)/22.;
        vec2 b=dir(phase*3.+f*12.+.51*sin(f*42.+phase*4.))*.082*sin(PI*f);
        vec3 point=vec3(b.x,base*f,b.y);
        vec3 a=last-ro, e=point-last;
        vec3 k=e-rd*dot(rd,e);
        vec3 w=a+e*sat(-dot(a,k)/max(dot(k,k),1e-9));
        arc=min(arc,length(w-rd*clamp(dot(w,rd),0.,hit)));
        last=point;
    }
    col+=(COL_CYAN*.53*exp(-arc*14.)+COL_WHITE_GOLD*1.64*bell(arc/.008))*(.32+.68*lift);
    for(int j=0;j<88;j++){
        float f=float(j),h=hash12(vec2(f,1)),k=hash12(vec2(f,2));
        float age=(t-.55-.26*k)/(1.61*sqrt(.19+.98*h));
        if(age<0.||age>1.)continue;
        vec2 a=dir(f*2.4+.27*k);
        vec2 b=a*(.27+age*(.78+.87*k));
        vec3 w=vec3(b.x,4.*age*(1.-age)*(.19+.98*h),b.y)-ro;
        float z=dot(w,rd);
        vec2 q=vec2(w.x,dot(w,up));
        vec2 speed=vec2(a.x*(.78+.87*k),up.y*4.*(1.-2.*age)*(.19+.98*h)+up.z*a.y*(.78+.87*k));
        float dist=sdSeg2(q,vec2(0),speed*.016);
        col+=vec3(1.,.52,.085)*smoothstep(0.,.04,hit-z)*sin(PI*age)*(2.2*bell(dist/(.003+.005*k+.28*px))+.17*exp(-dist*37.));
    }
    vec3 w=vec3(0,.11,0)-ro;
    col+=COL_CYAN*(.085+burst)*exp(-length(w-rd*min(hit,dot(w,rd)))*4.8);
    return col;
}
void main(){
    t=fract(uTime/3.)*3.; phase=t*TAU/3.; op=sat(uOpen);
    burst=bell((t-.56)*6.2);
    lift=smoothstep(.54,.96,t)*(1.-smoothstep(1.85,2.84,t));
    base=(.64+.115*cos(phase)+.10*op)*(1.-smoothstep(.14,.55,t))+
         (.78+.10*op+.08*sin(phase))*smoothstep(.55,1.05,t)*(1.-smoothstep(2.1,3.,t))+
         (.64+.115*cos(phase)+.10*op)*smoothstep(2.1,3.,t);
    key=normalize(uLightMode==2?vec3(.86,.21,-.44):uLightMode==3?vec3(.04,.42,-1):vec3(-.45,.8,-.66));
    px=uCamMode==1?1.32/uResolution.y:max(3.02/uResolution.y,3.77/uResolution.x);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution.xy)*px;
    if(uCamMode==1)uv+=vec2(.07,.1);
    vec3 c=.5*(render(uv+px*vec2(.23,.28))+render(uv-px*vec2(.23,.28)))+vec3(.003,.005,.014);
    if(uLightMode==1)c=vec3(c.r);
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    fragColor=vec4(pow(c,vec3(1./2.2)),1);
}
