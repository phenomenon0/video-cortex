#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI     = 3.14159265359;
const float TAU    = 6.28318530718;
const float INV_PI = 0.31830988618;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities (Hoskins hash-without-sine)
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

float noise2(vec2 p) {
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
    float v = 0.0;
    float a = 0.5;
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(11.3, 6.9);
        a *= 0.5;
    }
    return v;
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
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
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.02 + vec3(8.7, 14.3, 5.1);
        a *= 0.5;
    }
    return v;
}

float getPhase() {
    return fract(uTime / 3.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Operations (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Tin bronze, destructive section through the axis of a valve boss.
// Narkowicz ACES fit; Quilez tetrahedral normal and distances.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-15-bronze-casting-shrinkage
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float blank(vec3 p){
    float r=length(p.xz);
    float base=sdCylinder(p-vec3(0,.12,0),.740-.065*p.y,.100)-.020;
    float neck=sdCylinder(p-vec3(0,.48,0),.443-.045*p.y,.345)-.014;
    float lip=sdCylinder(p-vec3(0,.805,0),.437,.040)-.015;
    float body=smin(base,smin(neck,lip,.022),.071);
    // Flash on the mould split. Keep the ground bearing land flat.
    if(abs(body)<.02){
        float grit=(noise3(p*58.)-.5)*.0026+(noise3(p*132.)-.5)*.0011;
        body+=grit*smoothstep(.005,.03,p.y)-.003*exp(-sq((p.y-.121)/.004))*smoothstep(.71,.73,r);
    }
    float bore=length(vec2(abs(p.x)-.538,p.z+.312))-.064;
    return max(body,-bore+clamp(abs(p.y-.12)-.11,0.,.010));
}
// Negative in unfilled last liquid. Narrow lobes branch out from the centreline
// into the fillet; satellite cavities fade out before the chilled metal.
float shrink(vec3 p){
    float boost=sat(uOpen);
    vec3 q=p-vec3(.0,.374,-.039);
    float zone=min(length(q*vec3(1.,.69,1.))-.286,
                   length(vec3(abs(p.x)-.205,1.74*(p.y-.207),p.z))-.203);
    if(zone>.05)return zone;
    q.x+=.048*sin(12.*p.y+1.);
    float pipe=length(q*vec3(.91,.59,.74))-.116+.126*q.y;
    float neck=length((p-vec3(-.028,.546,-.012))*vec3(1.,.44,1.))-.048;
    float wing=length(vec3(abs(p.x)-.215,1.85*(p.y-.215)+.48*(abs(p.x)-.215),p.z+.016))-.053;
    float d=smin(smin(pipe,neck,.044),wing,.065)-.025*boost;
    vec3 v=mat3(.8,.6,0,-.48,.64,.6,.36,-.48,.8)*p;
    float coarse=noise3(v*14.+2.)-.5;
    float mid=noise3(p*33.+coarse*.66)-.5;
    float fine=noise3(v*76.+mid)-.5;
    float tips=noise3(p*159.+fine)-.5;
    // Narrow channels between branching solids, with successive finer tips.
    float twig=abs(noise3(v*vec3(245.,93.,178.)+2.*mid)-.5);
    float ridge=abs(noise3(v*vec3(53.,112.,98.)+coarse)-.5);
    float wall=d+.029*(ridge-.14)+.016*(twig-.15)+.116*coarse+.062*mid+.032*fine+.011*tips;
    float sponge=.013+.093*max(d,0.)+.035*mid+.036*fine+.018*tips+.023*coarse
                 +.038*(ridge-.17)+.018*(twig-.17)-.004*boost+.024*smoothstep(-.052,0.,zone);
    return max(max(min(wall,sponge),zone),.084-p.y);
}
vec2 field(vec3 p){
    float b=blank(p);
    float h=smax(b,p.z,.004);
    if(h>.004)return vec2(h,1.);
    float pore=-shrink(p);
    return vec2(smax(h,pore,.0012),pore>h-.00065?3.:(p.z>b-.002?2.:1.));
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=.00036;
    return normalize(k.xyy*field(p+k.xyy*e).x+k.yyx*field(p+k.yyx*e).x+
                     k.yxy*field(p+k.yxy*e).x+k.xxx*field(p+k.xxx*e).x);
}
float shadow(vec3 p,vec3 l,bool inner){
    float t=inner?.0015:.004,vis=1.;
    for(int i=0;i<45;i++){
        vec3 q=p+t*l;
        if(t>8.||q.y>1.52||(q.z>.001&&l.z>=0.&&inner))break;
        float d=inner?field(q).x:max(blank(q),q.z);
        vis=min(vis,3.3*d/t+smoothstep(.87,1.52,q.y)+smoothstep(.01,.28,q.z));
        if(vis<.01)break;
        t+=max(inner?.001:.002,d*(inner?.45:.8));
    }
    return smoothstep(0.,1.,vis);
}
vec3 lamp;
float px;
// Finite abrasion tracks on the polished section and work surface.
float score(vec2 p,vec2 axis,float rate){
    vec2 uv=vec2(dot(p,axis)*6.,dot(p,vec2(-axis.y,axis.x))*rate);
    float width=.055+px*rate*.65;
    return (.09/width)*(1.-smoothstep(0.,width,abs(fract(uv.y)-.5)))*
       smoothstep(.72,.96,noise2(vec2(uv.x,floor(uv.y))));
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 aim=macro?vec3(0,.36,0):vec3(0,.375,-.135);
    vec3 eye=macro?vec3(.34,.62,1.48):vec3(1.86,1.80,2.91);
    vec3 f=normalize(aim-eye),x=normalize(cross(f,vec3(0,1,0))),y=cross(x,f);
    vec3 rd=normalize(f*length(aim-eye)+uv.x*x+uv.y*y);
    float ground=-eye.y/rd.y;
    float t=-eye.z/rd.z,prev=t;
    vec2 hit=vec2(1.);
    for(int i=0;i<260;i++){
        vec3 q=eye+t*rd;
        if(t>ground||q.z<-.77)break;
        hit=field(q);
        if(hit.x<.00015){
            if(hit.x<0.){
                for(int j=0;j<6;j++){
                    float mid=.5*(t+prev);
                    if(field(eye+mid*rd).x<0.)t=mid;else prev=mid;
                }
                hit=field(eye+t*rd);
            }
            break;
        }
        prev=t;
        t+=hit.x*(hit.y==3.?.32:.84);
    }
    bool floorHit=t>=ground||hit.x>=.00015;
    vec3 p=eye+rd*(floorHit?ground:t);
    vec3 n=floorHit?vec3(0,1,0):normalAt(p);
    vec3 l=normalize(lamp-p),h=normalize(l-rd);
    bool inner=hit.y==3.&&!floorHit;
    float sh=shadow(p+n*(inner?.0008:.0018),l,inner);
    if(floorHit){
        float d=max(length(p.xz)-.74,p.z);
        float contact=.10+.90*smoothstep(-.007,.11,d);
        float grain=.5+fbm2(p.xz*4.)+.21*(noise2(p.xz*280.)-.5);
        grain+=.28*score(p.xz,vec2(.85,.53),42.)+.19*score(p.xz,vec2(-.4,.91),64.);
        return vec3(.037,.049,.062)*grain*contact*(.38+.62*mix(sh,1.,smoothstep(1.,2.1,length(p.xz))))*(.23+.91*exp(-.85*dot(p.xz+.45,p.xz+.45)));
    }
    float ao=1.;
    for(int i=1;i<=5;i++){
        float s=(inner?.0019:.008)*exp2(float(i));
        ao-=.17*(1.-sat(field(p+n*s).x/s));
    }
    if(hit.y==2.){
        vec2 a=p.xy-vec2(-.53,1.37);
        vec2 radial=normalize(a),tangent=vec2(radial.y,-radial.x);
        float r=length(a);
        float marks=noise2(vec2(282.*r,p.x*11.))-.5;
        marks+=.75*(noise2(vec2(648.*r,p.x*17.))-.5)*(1.-smoothstep(.6,1.4,px*648.));
        float grain=noise2(p.xy*540.)-.5;
        vec3 m=normalize(n+vec3(radial*(marks*.049+grain*.025),0));
        vec3 ref=reflect(rd,m);
        vec3 lookup=normalize(lamp-p);
        float strip=dot(ref-lookup,vec3(.93,-.368,0));
        float line=smoothstep(-.2,.3,lookup.z)*exp(-sq(strip/.175)-sq((ref.y-lookup.y)/.86));
        float fan=smoothstep(-.2,.3,lookup.z)*exp(-sq(dot(h.xy,tangent)/.13)-sq(dot(h.xy,radial)/.5));
        float edge=exp(-sq((ref.x+.18+p.x*.35)/.108));
        float diagonal=ref.x-.52*ref.y+.53*p.x-.27*p.y;
        vec3 radiance=vec3(.062+1.31*line+.21*fan)+vec3(.17,.21,.29)*edge;
        radiance+=vec3(.82,.78,.69)*exp(-sq((diagonal+.74)/.154));
        radiance+=vec3(.37,.41,.50)*exp(-sq((diagonal-.19)/.155));
        radiance+=vec3(.8,.60,.32)*pow(1.-sat(dot(m,-rd)),3.);
        float scuff=score(p.xy,vec2(.93,.37),105.)+.56*score(p.xy,vec2(-.56,.83),148.);
        radiance*=.94+.40*scuff;
        float fleck=fbm2(p.xy*35.)-.5;
        return vec3(.91,.395,.146)*radiance*(1.+.39*marks+.24*grain+.29*fleck)*ao;
    }
    float stain=fbm3(p*12.);
    vec3 grit=vec3(noise3(p*193.),noise3(p*215.+4.),noise3(p*296.+2.))-.5;
    vec3 m=normalize(n+grit*(inner?.68:.34));
    float direct=max(dot(l,m),0.);
    float glint=pow(max(dot(h,m),0.),inner?42.:27.);
    float rim=max(dot(m,normalize(vec3(.68,.63,-.57))),0.);
    float sky=sat(m.y*.5+.5);
    vec3 tint=mix(vec3(.32,.139,.052),vec3(.058,.044,.038),smoothstep(.18,.78,stain+grit.x*.2));
    if(inner){
        float depth=exp(10.*p.z);
        return vec3(.75,.302,.104)*ao*ao*(.035+.061*depth+(.12+.88*sh)*(.31*direct+3.6*glint)+.14*max(0.,m.y))*depth+vec3(.003,.0018,.001);
    }
    return ao*ao*(tint*(.088+.14*sky+.56*direct*sh)+vec3(.53,.37,.19)*glint*sh+
           vec3(.21,.218,.235)*pow(rim,5.)+vec3(.18,.12,.073)*pow(1.-sat(dot(m,-rd)),4.));
}
void main(){
    float a=TAU*getPhase();
    lamp=vec3(-1.32+1.64*sin(a),1.08+.43*cos(a),1.85);
    if(uLightMode==2)lamp=vec3(-2.,1.1+.5*cos(a),.42+.3*sin(a));
    if(uLightMode==3)lamp=vec3(1.4*sin(a),1.83,-1.4);
    px=max(1.77/uResolution.x,1.34/uResolution.y)*(uCamMode==1?.393:1.);
    vec2 q=gl_FragCoord.xy-.5*uResolution;
    vec3 c=.5*(render((q+vec2(.23,.29))*px)+render((q-vec2(.23,.29))*px));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(.978*pow(acesToneMap(max(c,vec3(.002))),vec3(.454545)),1.);
}
