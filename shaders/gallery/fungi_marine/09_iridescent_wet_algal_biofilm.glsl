#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Hash / Noise Utilities
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const float TAU = 6.28318530718;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float noise3(vec3 p) {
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

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    mat3 rot = mat3(
         0.80,  0.60,  0.00,
        -0.60,  0.80,  0.00,
         0.00,  0.00,  1.00
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = rot * p * 2.03 + vec3(13.7, 7.3, 19.1);
        a *= 0.5;
    }
    return v;
}

// Iridescent wet algal biofilm | stream margin
// Original study https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi_marine-lib-09-iridescent-wet-algal-biofilm
// Hoskins hashes, Quilez quadratic blend and tetrahedral normals,
// Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md.
float phase, growth;
vec3 sun;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float join(float a,float b,float k){
    return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));
}
float distribution(vec3 p){
    vec3 q=p*vec3(3.4,2.2,3.7);
    float a=noise3(q+3.5);
    return a*.55+noise3(q*2.15+a)*.28+noise3(q*4.7+a)*.17
        +.24*(p.y-.33)+growth*.135;
}
float rock(vec3 p){
    vec3 v=p-vec3(0,.225,0);
    v.y+=.105*v.x+.075*v.z-.075*sin(4.*v.x+1.);
    v.x*=1.+.22*v.z;
    vec3 q=abs(v/vec3(.96,.432,.68));
    float d=(sqrt(sqrt(dot(q*q,q*q)+.95*sq(dot(q,q)))*.716)-1.)*.44;
    d=-join(-d,.80-dot(p,vec3(-.7,.55,.43)),.13);
    if(d>.4)return d;
    float relief=(noise3(p*3.1+8.)-.5)*.108+(noise3(p*7.6)-.5)*.039+(noise3(p*18.)-.5)*.013;
    return d+(relief-(.022+.018*growth)*smoothstep(.42,.73,distribution(p)))*(1.-smoothstep(.19,.4,d));
}
vec3 normal(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.001;
    return normalize(k.xyy*rock(p+k.xyy*e)+k.yyx*rock(p+k.yyx*e)
         +k.yxy*rock(p+k.yxy*e)+k.xxx*rock(p+k.xxx*e));
}
vec3 sky(vec3 r,float blur){
    float b=noise3(r*5.+3.)*.35+noise3(r*12.)*.14;
    float gap=smoothstep(.44-blur,.6+blur,r.y*.55+b-.14*r.x);
    vec3 c=mix(vec3(.045,.063,.046),vec3(.71,1.05,1.26),gap);
    float d=1.-clamp(dot(r,sun),-1.,1.);
    return c+vec3(1.,.91,.7)*(31.*exp(-d/(.007+blur*.09))+2.7*exp(-d*9.));
}
vec3 oxygen(vec3 p,vec3 v,vec3 c,float mask,float size){
    vec3 u=p*size;
    vec3 rnd=hash33(floor(u));
    float rad=.068+.193*sq(rnd.y);
    vec3 rel=fract(u)-(.31+.38*rnd);
    float r=length(rel)/rad;
    if(r>1. || rnd.z<.35)return c;
    vec3 b=normalize(rel+v*rad*sqrt(max(0.,1.-r*r)));
    float glint=pow(sat(dot(b,normalize(sun+v))),36.);
    float crescent=sat(.45-dot(b,sun));
    vec3 air=c*(.25+.74*crescent)+vec3(.03,.06,.02)*r+vec3(.82,.95,1.)*(glint*2.+(.07+.63*crescent)*pow(r,5.));
    return mix(c,air,mask*smoothstep(0.,.22,1.-r));
}
vec3 cobble(vec3 p,vec3 n,vec3 v){
    float colony=distribution(p);
    float clump=fbm3(p*28.);
    float grit=noise3(p*210.);
    float skin=colony-.023+.24*(clump-.46)+.055*(grit-.5);
    float mat=smoothstep(.425,.52,skin);
    float wet=smoothstep(.33,.55,skin);
    vec3 q=p+.052*vec3(fbm3(p*9.),fbm3(p*8.+4.),fbm3(p*7.+9.));
    vec3 strand=q*vec3(100,11,93);
    float threads=fbm3(strand)*.75+.25*noise3(strand*vec3(3.3,1.4,3.3));
    float tips=smoothstep(.41,.79,threads+.15*(grit-.5));
    vec3 alga=mix(vec3(.003,.026,.016),vec3(.096,.165,.04),smoothstep(.26,.77,clump+.32*tips+.37*(colony-.59)));
    alga*=.4+.88*tips+.22*grit;
    vec3 stone=mix(vec3(.017,.021,.024),vec3(.125,.104,.081),clump)*(.4+1.2*grit);
    stone+=vec3(.106,.089,.069)*smoothstep(.77,.95,grit);
    // Mineral inclusions and narrow water-worn seams crossing the exposed face.
    float seam=abs(p.y+.21*p.x-.135+.094*noise3(p*5.)+.025*clump+.006*grit);
    stone+=vec3(.074,.071,.055)*(1.-smoothstep(.001,.008,seam))*(.3+grit);
    vec3 micro=vec3(noise3(p*65.),noise3(p*67.+5.),noise3(p*75.+11.))-.5;
    vec3 m=normalize(n+micro*mix(.76,.068,wet)+.072*(vec3(clump,threads,grit)-.5));
    float nv=sat(dot(m,v));
    float key=sat(dot(m,sun)*.86+.14);
    float ao=smoothstep(-.07,.19,p.y)*.65+.35;
    for(int i=1;i<=4;i++){
        float t=.023*float(i*i);
        ao*=.71+.29*sat(rock(p+n*t)*1.75/t);
        key*=smoothstep(.0,.25,rock(p+n*.009+sun*t)/t);
    }
    vec3 c=mix(stone,alga,mat)*(.21+.29*n.y+1.32*key)*ao;
    c*=exp(-vec3(.63,.23,.92)*mat*sat(colony)*(.7+growth));
    c=oxygen(p,v,c,mat*smoothstep(.50,.63,colony),16.);
    c=oxygen(p+8.,v,c,mat,43.);
    float nm=245.+445.*fbm3(q*3.+7.)+94.*smoothstep(.31,.68,colony);
    float path=2.*1.38*nm*sqrt(1.-(1.-nv*nv)/sq(1.38));
    vec3 irid=1.-.82*cos(TAU*path/vec3(650,532,455));
    float F=.037+.81*pow(1.-nv,5.);
    vec3 env=sky(reflect(-v,m),.16-.14*wet);
    c+=env*F*mix(vec3(1.),irid,wet*(1.-.25*mat))*(.38+.62*wet)*ao;
    return c;
}
// Embedded and overlapping grains below the shallows
vec3 shingle(vec2 p){
    vec2 id=floor(p);
    vec3 result=vec3(.018,.016,.011);
    float top=.0;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=id+vec2(i,j);
        vec3 h=hash33(vec3(k,12.));
        vec2 q=p-k-.13-.74*h.xy;
        float a=h.z*6.;
        q=mat2(cos(a),sin(a),-sin(a),cos(a))*q;
        q/=vec2(1.,.53+.42*h.y)*(.3+.43*h.z);
        float r=dot(q,q);
        float z=1.-r;
        if(z>0.){
            top+=z;
            float l=sat(.42-.41*q.x-.29*q.y);
            vec3 base=mix(vec3(.022,.047,.055),vec3(.16,.103,.049),h.x);
            result+=base*(.25+l)*z;
        }
    }
    return result/(1.+top);
}
vec3 water(vec3 p,vec3 v){
    float d=max(0.,rock(p));
    vec2 uv=p.xz;
    vec3 w=vec3(uv*vec2(2.5,4.),.54*cos(phase));
    float bend=noise3(w+vec3(.55*sin(phase),0.,3.));
    float wave=dot(uv,vec2(4.,13.))-phase*2.+bend*4.5;
    vec2 slope=vec2(.022,.055)*cos(wave)+vec2(.043,-.029)*cos(uv.x*13.-uv.y*11.-phase+4.*noise3(w*1.6));
    slope+=.09*(vec2(noise3(w*2.),noise3(w*2.3+7.))-.5);
    slope+=.22*normalize(uv+vec2(.0001))*exp(-d*80.);
    slope+=vec2(.035,.082)*sin(34.*uv.y-3.*phase+7.*bend+4.*noise3(p*5.));
    vec3 n=normalize(vec3(slope.x,1.,slope.y));
    vec3 r=reflect(-v,n);
    vec3 transmitted=refract(-v,n,.75);
    vec3 bed=p+transmitted*(.109/max(.2,-transmitted.y));
    float s=fbm3(bed*8.);
    vec3 gravel=mix(shingle(bed.xz*13.),shingle(bed.xz*3.8),smoothstep(.26,.66,s))*(.37+s)*(.67+.52*noise3(bed*102.));
    float sh=smoothstep(.0,.24,min(d,rock(p+sun*.36)));
    vec3 c=gravel*(.15+.42*sh);
    float t=.002;
    float occ=1.;
    vec3 reflected=vec3(.028,.065,.026);
    for(int i=0;i<32;i++){
        float h=rock(p+r*t);
        occ=min(occ,3.*h/t);
        if(h<.001){
            vec3 x=p+r*t;
            float green=smoothstep(.45,.63,distribution(x));
            reflected=mix(vec3(.032,.033,.03),vec3(.083,.172,.033),green);
            reflected*=.46+1.6*smoothstep(.04,.37,x.y);
            break;
        }
        if(t>2.3)break;
        t+=h*.8;
    }
    c+=mix(reflected,(sky(r,.09)*.53+vec3(.37,.59,.78)*smoothstep(.12,.62,r.y+.3*noise3(r*4.))),smoothstep(.0,1.,occ))*(.024+.67*pow(1.-sat(dot(v,n)),5.));
    // The contact slope reflects the far sky in a narrow broken line.
    c+=vec3(.083,.139,.154)*exp(-sq((d-.006)/.005))*(.023+.97*sat(-.43+3.6*slope.y+noise3(p*14.)*.48));
    return c*(.61+.39*smoothstep(.0,.12,d))+vec3(.003,.008,.009);
}
vec3 sampleScene(vec2 pixel){
    phase=TAU*fract(uTime/3.);
    growth=sat(uOpen);
    sun=normalize(vec3(-.56+.86*sin(phase),.96+.29*cos(phase),-.20));
    if(uLightMode==2)sun=normalize(vec3(-1.,.22,.14+.42*sin(phase)));
    if(uLightMode==3)sun=normalize(vec3(.48*sin(phase),.48,-1.));
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    vec3 look=vec3(0,.26,0);
    vec3 eye=vec3(1.32,1.84,3.53);
    if(uCamMode==1){eye=vec3(.63,1.23,1.65);look=vec3(.13,.46,.43);}
    vec3 f=normalize(look-eye),side=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(f*(uCamMode==1?2.13:2.24)+side*uv.x+cross(side,f)*uv.y);
    float stop=-eye.y/ray.y;
    float t=max(0.,length(eye-look)-1.23);
    bool hit=false;
    for(int i=0;i<142;i++){
        if(t>=stop)break;
        float h=rock(eye+t*ray);
        if(h<.00024){hit=true;break;}
        t+=.62*h;
    }
    vec3 p=eye+ray*(hit?t:stop);
    vec3 c=hit?cobble(p,normal(p),-ray):water(p,-ray);
    c=max(c,vec3(0))*(1.11-.48*dot(uv,uv));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    return pow(.0015+.964*c,vec3(.45455));
}
void main(){
    vec2 off=vec2(.24,-.19);
    fragColor=vec4(.5*(sampleScene(gl_FragCoord.xy+off)+sampleScene(gl_FragCoord.xy-off)),1.);
}
