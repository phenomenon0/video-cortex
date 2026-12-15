#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Indigo shadow smoke decoy | original study and Seedream look reference:
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-stylized-lib-10-indigo-shadow-smoke-decoy
// David Hoskins hash, Inigo Quilez distances and smooth minimum,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md.
const float TAU=6.28318530718;
float t,px,o,gain;
const vec3 ice=vec3(.018,.75,1.24);
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float x){return x*x;}
float fill(float d){return 1.-smoothstep(-px,px,d);}
float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(13.1, 7.7);
        a *= 0.5;
    }
    return v;
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-4), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float sdSegment2(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

vec3 arena(vec2 p){
    float z=max(.14,1.42-p.y);
    vec2 q=spin(.32)*vec2(p.x,4.1*p.y)/z;
    float r=length(q);
    vec2 tile=q*.94;
    float grain=fbm2(q*vec2(15.,30.));
    vec2 edge=.5-abs(fract(tile+.5)-.5);
    float e=min(edge.x,edge.y)+.008*(grain-.5);
    float a=clamp(.54*length(fwidth(tile)),px,.36);
    float slab=mix(smoothstep(.007-a,.012+a,e),.96,smoothstep(.024,.1,a));
    float bevel=(1.-smoothstep(.025,.09,a))*slab*(1.-smoothstep(.013,.024+a,e));
    float shade=1.-.94*exp(-sq(r*.92));
    vec3 c=vec3(.041,.05,.092)*shade*(.35+grain*.72+.34*hash21(floor(tile+.5)));
    c+=vec3(.116,.026,.034)*(1.-smoothstep(.02,.02+a,abs(r-2.47)));
    c+=ice*(.07*exp(-2.*r)+.38*exp(-abs(q.x)*6.-abs(q.y)*1.65))*(.4+grain)*(1.+.25*sin(2.*t));
    c*=.29+.71*slab+bevel*.77;
    vec3 fog=vec3(.009,.013,.04)+vec3(.019,.049,.105)*exp(-sq(p.x*.83)-sq(p.y-.85));
    return mix(c,fog,smoothstep(.32,1.12,p.y));
}
// Differential angular velocity winds the boundaries between smoke sheets.
vec2 roll(vec2 p,vec2 center,float radius,float angle){
    vec2 q=p-center;
    return center+spin(angle*exp(-dot(q,q)/sq(radius)))*q;
}
float body(vec2 p,float k){
    float d=length(p*vec2(.85,1.13))-.58;
    for(int i=0;i<11;i++){
        float f=float(i), b=TAU*f/11.+k*.54;
        float a=b+.088*sin(t+b*3.+k);
        vec2 c=vec2(.65*cos(a),.48*sin(a))*(1.-k*.19);
        c.y+=.077*sin(2.*t+f*2.4)+.085*cos(b*2.+2.);
        float radius=.29+.078*sin(f*4.1+k)+.04*cos(2.*t+3.*b);
        d=smin(d,length(p-c)-radius,.115);
    }
    return d;
}
vec3 cloud(vec3 bg,vec2 p,float k){
    vec2 q=p;
    q=roll(q,vec2(-.66,.13+.07*sin(t)),.29,3.7+.8*sin(t+k));
    q=roll(q,vec2(.62,-.04+.08*cos(t)),.283,-4.1+.82*sin(t*2.+k));
    q=roll(q,vec2(.15+.08*cos(t),.55),.24,3.6+.9*sin(t));
    q=roll(q,vec2(-.29,-.45),.19,-3.1+.7*cos(t));
    vec2 drift=vec2(cos(t),sin(t));
    float f=fbm2(q*5.+drift*.65+k*4.)-.47;
    q+=.085*vec2(f,fbm2(q*5.7-drift*.82)-.5);
    // Main shadow stays dense at the eye plane even as loose rolls peel away.
    if(k<.5)q=mix(p,q,.29)*vec2(.993,.975+.46*smoothstep(.05,.72,-p.y));
    float d=body(q,k);
    d=smin(d,length(p*vec2(.87,1.))- .406,.112);
    vec2 L=uLightMode==2?vec2(-1.,.13):vec2(.58,.82);
    float up=clamp((body(q+L*.065,k)-body(q,k))*15.,-1.,1.);
    float aa=clamp(.63*fwidth(d),px,px*6.);
    float depth=max(0.,-d);
    float tr=exp(-8.*depth);
    float shade=(.28+.72*smoothstep(-.28,.42,up))*(.16+.84*tr);
    float wash=shade*(.88+.55*f)+.08*smoothstep(-.04,.02,f);
    vec3 col=mix(vec3(.008,.009,.039),vec3(.091,.125,.49),wash);
    col+=vec3(.093,.051,.23)*smoothstep(.45,.51,wash);
    col*=1.-.74*smoothstep(.62,.95,k)*(1.-smoothstep(.28,.6,length(p)));
    col*=.65+.35*k;
    float under=smoothstep(.24,.65,-p.y);
    col+=ice*gain*under*(.22*tr+.085*exp(-abs(p.x)*5.));
    if(uLightMode==3) col=col*.52+ice*.29*tr;
    float rim=(.07+.93*max(0.,up))*(uLightMode==3?3.8:1.);
    col+=ice*gain*rim*(.33*exp(-depth*37.)+.58*fill(depth-.009));
    bg+=ice*gain*exp(-abs(d)*16.)*(.07+.15*rim);
    bg=mix(bg,vec3(.004,.006,.019),(1.-smoothstep(.009-aa,.009+aa,d)));
    return mix(bg,col,1.-smoothstep(-aa,aa,d));
}
vec3 face(vec3 c,vec2 p){
    p.x=abs(p.x);
    vec2 q=p-vec2(.226,-.059);
    float x=q.x/.18;
    float y=q.y-.063*x-.036*x*x;
    float lid=(.064+.016*o+.008*sin(2.*t))*(1.-x*x);
    float eye=max(-y-lid,y-.42*lid);
    float g=length(vec2(q.x,y));
    c*=1.-.75*fill(eye-.023);
    c+=ice*gain*(.44*exp(-10.*g)+.55*exp(-max(0.,eye)*45.));
    c+=gain*vec3(.76,1.65,1.65)*fill(eye);
    float lash=abs(y-.42*lid-.038)-.006*(1.-sq((x-.61)*1.68));
    c+=ice*gain*.65*fill(max(lash,abs(x-.61)-.59));
    vec2 b=p-vec2(0.,.18);
    float seal=abs(length(b)-.078)-.006;
    seal=min(seal,b.x*.98+abs(b.y)*.32-.037);
    seal=min(seal,abs(b.x+abs(b.y)*.64-.103)-.005);
    seal=min(seal,length(b-vec2(.133,0))-.01);
    return c+gain*ice*(fill(seal)+.29*exp(-33.*abs(seal)));
}
vec3 charm(vec3 c,vec2 p,float i){
    float s=mod(i,2.)*2.-1., h=i<2.?1.:-1.;
    float a=t+1.73*i;
    vec2 pos=vec2(s*(1.379+.057*cos(a)),1.24+h*.596+.118*sin(a));
    vec2 q=spin(s*h*.46+.23*sin(a*2.))* (p-pos);
    q/=1.+.09*sin(a+.81);
    q.x-=.017*sin(q.y*12.+a*2.);
    q.x*=1.12+.19*cos(a+q.y*4.);
    float d=max(abs(q.x)-.103,abs(q.y)-.226);
    c+=ice*.125*gain*exp(-length(max(abs(q)-vec2(.103,.226),0.))*21.);
    float frame=abs(d+.016)-.004;
    float ink=min(frame,abs(length(q-vec2(0,.124))-.037)-.006);
    vec2 b=vec2(abs(q.x),q.y);
    ink=min(ink,b.x+abs(q.y-.124)-.021);
    ink=min(ink,sdSegment2(q,vec2(.006,.072),vec2(-.009,-.107))-.009);
    ink=min(ink,sdSegment2(q,vec2(-.059,.031),vec2(.055,.061))-.009);
    ink=min(ink,sdSegment2(q,vec2(-.047,-.008),vec2(.043,.009))-.006);
    ink=min(ink,sdSegment2(b,vec2(.057,-.084),vec2(0,-.019))-.008);
    ink=min(ink,abs(b.x+abs(q.y+.149)-.031)-.006);
    ink=min(ink,sdSegment2(b,vec2(.051,-.18),vec2(.051,-.124))-.004);
    vec3 paper=vec3(.095,.61,.86)*(.76+.24*cos(a*2.+q.y*12.)+.2*vnoise2(q*200.));
    paper+=vec3(.36,.45,.51)*fill(-d-.006);
    return mix(c,mix(paper,vec3(.006,.025,.086),fill(ink)),fill(d));
}
void main(){
    t=TAU*fract(uTime/3.);
    o=clamp(uOpen,0.,1.);
    gain=uLightMode==1?.19:1.+.45*o;
    px=max(3.65/uResolution.x,2.74/uResolution.y);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+vec2(0,1.16);
    vec2 center=vec2(.038*sin(t+.43),1.22+.09*sin(t));
    if(uCamMode==1){px*=.49;p=(gl_FragCoord.xy-.5*uResolution)*px+center;}
    vec3 c=arena(p);
    float y=p.y;
    float spine=p.x-.113*sin(y*10.-2.*t)*smoothstep(0.,.4,y);
    float tail=abs(spine)-.012-y*(.15+.058*sin(y*18.-2.*t));
    float jet=abs(spine-.067*y*cos(y*15.-2.*t))-.012;
    float fade=smoothstep(-.01,.115,y)*(1.-smoothstep(.74,1.,y));
    c+=ice*gain*(.31*exp(-13.*abs(tail))+.12*fill(tail)+.54*fill(abs(tail)-.006)+.46*fill(jet))*fade;
    vec2 q=(p-center)/(1.+.074*o);
    // Two entrained filaments climb around the base, widening as they rise.
    for(int i=0;i<2;i++){
        float signX=i==0?1.:-1.;
        float h=y/(center.y-.32);
        float phase=10.*h-2.*t+float(i)*2.5;
        float offset=h*(.36+.20*sin(phase)+.072*sin(phase*2.));
        float line=abs(p.x-signX*offset);
        float w=.014*max(0.,sin(3.14159*clamp(h,0.,1.)));
        float opacity=smoothstep(.02,.29,h)*(1.-smoothstep(.59,.98,h));
        c+=ice*gain*opacity*(.21*exp(-line*28.)+.35*fill(line-w));
    }
    c=cloud(c,q,0.);
    c=cloud(c,q,1.);
    c=face(c,q);
    for(int i=0;i<4;i++)c=charm(c,p,float(i));
    for(int i=0;i<35;i++){
        float fi=float(i), age=fract(uTime/3.+hash21(vec2(fi,5.)));
        float s=mod(fi,2.)*2.-1.;
        vec2 b=p-vec2(s*(.52+hash21(vec2(fi,2.))*1.03+.13*sin(t+fi)),.085+age*2.32);
        float v=sin(age*3.141593);
        float d=abs(b.x)*2.+abs(b.y);
        c+=ice*gain*v*v* smoothstep(.48,.68,abs(p.x))*(fill(d-.028*v)+.19*exp(-38.*length(b)));
    }
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
