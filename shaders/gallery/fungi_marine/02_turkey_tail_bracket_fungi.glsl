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
// Constants & Math Helpers
// -----------------------------------------------------------------------------
const float PI  = 3.14159265359;
const float TAU = 6.28318530718;


mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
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
    return mix(
        mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
        mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y),
        u.z
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = m * p * 2.03 + 13.7;
        a *= 0.5;
    }
    return v;
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = p * 2.04 + vec3(7.1, 13.3, 5.7);
        a *= 0.5;
    }
    return v;
}

// Fine cellular Voronoi for polypore hymenium pores
vec2 voronoiPores(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);
    float d1 = 8.0;
    float d2 = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            o = 0.18 + 0.64 * o;
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < d1) {
                d2 = d1;
                d1 = d;
            } else if (d < d2) {
                d2 = d;
            }
        }
    }
    return vec2(sqrt(d1), sqrt(d2) - sqrt(d1));
}

// Trametes versicolor | https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi-marine-lib-02-turkey-tail-bracket-fungi
// Original study's Hoskins hashes, cellular pores and Narkowicz filmic fit.
float opening;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
vec2 grain(vec3 p){
    return vec2(p.x,atan(p.y,p.z)*.68)+.016*vec2(sin(9.*p.y),sin(7.*p.x+4.*p.y));
}
float logD(vec3 p){
    float d=length(p.yz)-.68;
    if(d>.1)return d-.06;
    vec2 g=grain(p);
    float fiss=abs(noise2(g*vec2(6.,37.)+noise2(g*13.))-.5);
    return d+.025*exp(-13.*fiss)-.042*(noise2(g*vec2(4.,15.))-.5)-.017*noise2(g*vec2(21.,87.));
}
// x, elevation, fan length and direction. Roots bite into the cambium.
const vec4 caps[12]=vec4[](
 vec4(-.105,.323,.425,-.18),vec4(-.398,.201,.276,-.61),
 vec4(.339,.187,.29,.23),vec4(-.213,.082,.355,-.34),
 vec4(.157,-.024,.424,.18),vec4(-.434,-.063,.22,-.58),
 vec4(-.157,-.16,.289,-.12),vec4(.307,-.203,.237,.52),
 vec4(.046,-.282,.267,.16),vec4(-.332,-.313,.17,-.49),
 vec4(.468,.043,.141,.39),vec4(.454,.345,.149,.28));
float fan(vec3 p,int i,out vec3 uv){
    vec4 c=caps[i];
    float s=float(i)*7.31+1.6;
    vec3 q=p-vec3(c.xy,sqrt(.4624-c.y*c.y)-.045+(i==0?.038*opening:0.));
    q.yz=rot2(.07-(i==0?1.39*opening:0.))*q.yz;
    q.xz=rot2(-c.w)*q.xz;
    q/=c.z;
    float a=atan(q.x,max(.001,q.z+.105));
    float r=length(vec2(q.x,q.z+.105));
    float lobe=.048*sin(5.*a+s)+.032*sin(11.*a-s)+.022*sin(19.*a+s)+.009*sin(33.*a+2.*s);
    // Ray from just inside the wood to the ellipse, then scallop that growth front.
    float co=cos(a),si=sin(a);
    float A=sq(.685*si)+sq(co);
    float reach=(.48*co+sqrt(.2304*co*co+A*(sq(.625)-.2304)))/A;
    float ripple=noise2(vec2(a*15.,s))-.5;
    float extent=reach*(1.+lobe+.048*ripple+.014*(noise2(vec2(a*54.,s))-.5));
    float k=r/extent;
    float f=min(r,1.15);
    float fold=.057*sin(4.*a+s)+.026*cos(8.*a+s)+.012*sin(15.*a-s)+.006*cos(26.*a+s)+.019*ripple;
    float h=f*(.105-.095*f)+f*f*fold+.071*q.x*sin(s);
    float age=mix(r/1.105,k,smoothstep(.2,1.,k));
    h+=.009*(noise2(vec2(age*16.,s+a))-.5)*smoothstep(.12,.7,r);
    float mid=q.y-h;
    float thick=.0135+.044*(1.-smoothstep(.25,1.05,k));
    uv=vec3(age,a,mid);
    vec2 b=vec2(max((r-extent)*.72,-q.z-.10),abs(mid)-thick)+.011;
    return (length(max(b,0.))+min(0.,max(b.x,b.y))-.011)*c.z;
}
vec2 scene(vec3 p){
    vec2 res=vec2(logD(p),-1.);
    for(int i=0;i<12;i++){
        vec4 c=caps[i];
        float b=max(abs(p.x-c.x)-1.21*c.z,abs(p.y-c.y)-c.z*(i==0?.36+opening*1.1:.36));
        if(b>res.x)continue;
        vec3 uv;
        float d=fan(p,i,uv);
        if(d<res.x)res=vec2(d,float(i));
    }
    return res;
}
float surface(vec3 p,int i){
    if(i<0)return logD(p);
    vec3 uv;return fan(p,i,uv);
}
vec3 normalAt(vec3 p,int i){
    vec2 k=vec2(1,-1);
    float e=.00065;
    return normalize(k.xyy*surface(p+k.xyy*e,i)+k.yyx*surface(p+k.yyx*e,i)+k.yxy*surface(p+k.yxy*e,i)+k.xxx*surface(p+k.xxx*e,i));
}
vec3 capColor(vec3 p,int i,inout vec3 n){
    vec3 uv;fan(p,i,uv);
    float id=float(i);
    float a=uv.y,r=uv.x;
    float strand=a+.009*(fbm2(vec2(33.*a,18.*r))-.5);
    float hair=.62*noise2(vec2(strand*352.,r*61.))+.38*noise2(vec2(strand*720.,r*128.))-.5;
    float grainy=noise3(p*755.)-.5;
    float t=r+(.069*(fbm2(vec2(a*6.,r*7.)+id)-.48)+.008*hair+.005*grainy);
    float f=noise2(vec2(t*12.+id*14.,a*.42))-.5;
    float line=noise2(vec2(t*37.,a*.7+id))-.5;
    vec3 col=mix(vec3(.038,.023,.019),vec3(.29,.113,.044),smoothstep(-.25,.24,f));
    col=mix(col,vec3(.076,.093,.107),smoothstep(.435,.72,noise2(vec2(t*8.,id+3.))));
    col=mix(col,vec3(.55,.35,.192),smoothstep(.07,.41,line)*.63);
    float nap=noise2(vec2(t*104.,id+2.*a))-.5;
    col*=.91+.69*hair+.56*grainy+.48*line+.48*nap;
    col+=vec3(.033,.036,.04)*sq(1.-abs(n.y))*(.6+hair);
    col=mix(col,vec3(.85,.715,.49)*(1.+.32*grainy),smoothstep(.931,.976,t));
    vec2 pores=voronoiPores(vec2(sin(a),cos(a))*r*caps[i].z*450.);
    vec3 ivory=vec3(.81,.675,.46)*(.61+.39*smoothstep(.02,.22,pores.y));
    return mix(col,ivory,1.-smoothstep(-.022,-.009,uv.z));
}
vec3 bark(vec3 p,inout vec3 n){
    vec2 g=grain(p);
    vec2 v=g*vec2(23.,130.)+3.*fbm2(g*22.);
    float b=fbm2(v);
    float m=smoothstep(.46,.66,fbm2(g*6.)+.23*p.y+.15*(b-.5));
    float dots=noise3(p*597.);
    float tufts=fbm2(g*94.+2.*b);
    m=smoothstep(.3,.82,m+1.55*(tufts-.48)+.42*(dots-.5));
    n=normalize(n+vec3(dots-.5,tufts-.48,b-.5)*.72);
    vec3 col=mix(vec3(.016,.009,.005),vec3(.126,.086,.058),smoothstep(.21,.79,b));
    return mix(col,vec3(.073,.095,.021)*(.34+2.1*dots*dots)*(.45+tufts),m)*(.54+dots);
}
vec3 render(vec2 uv){
    float phi=TAU*fract(uTime/3.);
    float az=.075+.264*sin(phi);
    float el=.688+.112*cos(phi)-.36*opening;
    vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 focus=vec3(0,.092+.141*opening,.758);
    if(uCamMode==1)focus=vec3(-.13,.32+.16*opening,.804-.14*opening);
    uv=rot2(.164)*uv*(uCamMode==1?.442:1.173+.16*opening);
    vec3 ro=focus+eye*2.4;
    vec3 rd=normalize(-eye*2.4+right*uv.x+up*uv.y);
    float t=1.51,prev=t;
    vec2 hit;
    for(int j=0;j<210;j++){
        hit=scene(ro+t*rd);
        if(hit.x<.00023||t>3.9)break;
        prev=t;t+=.41*hit.x;
    }
    if(t>3.9||hit.x>.00023){
        float blur=fbm2((ro+rd*((-.8-ro.z)/rd.z)).xy*2.);
        return mix(vec3(.009,.017,.013),vec3(.098,.123,.047),smoothstep(.3,.88,blur));
    }
    if(hit.x<0.)for(int j=0;j<5;j++){
        float m=(t+prev)*.5;
        if(scene(ro+rd*m).x<0.)t=m;else prev=m;
    }
    vec3 p=ro+t*rd;
    int i=int(hit.y);
    vec3 n=normalAt(p,i);
    vec3 light=normalize(vec3(-.68,.89,.48));
    if(uLightMode==2)light=normalize(vec3(1,.2,.19));
    if(uLightMode==3)light=normalize(vec3(.4,.68,-.76));
    float shadow=1.,d=.006;
    for(int j=0;j<36;j++){
        float h=scene(p+n*.002+light*d).x;
        shadow=min(shadow,5.*h/d);
        if(h<.0003||d>.75)break;
        d+=max(.004,h*.84);
    }
    float occ=0.;
    for(int j=1;j<=4;j++){
        float l=.011*float(j*j);
        occ+=.22*sat(1.-scene(p+l*n).x/l);
    }
    vec3 col;
    if(i<0)col=bark(p,n);else col=capColor(p,i,n);
    float illum=smoothstep(.0,1.,shadow)*max(dot(n,light),0.);
    vec3 bounce=mix(vec3(.23,.155,.102),vec3(.244,.303,.37),sat(n.y*.6+.46));
    vec3 c=col*(bounce*(1.-occ)+vec3(1.31,1.115,.871)*illum);
    if(i>=0 && uLightMode==3){
        vec3 coord;fan(p,i,coord);
        float thin=smoothstep(.78,1.,coord.x);
        c+=vec3(.58,.36,.14)*thin*thin*(.36+.64*(1.-occ));
    }
    return c;
}
void main(){
    opening=smoothstep(0.,1.,uOpen);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 c=.5*(render(uv+vec2(.23,-.22)/uResolution.y)+render(uv-vec2(.23,-.22)/uResolution.y))*exp(-.73*dot(uv,uv));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    fragColor=vec4(pow(c,vec3(.454545)),1.);
}
