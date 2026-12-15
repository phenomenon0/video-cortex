#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-skin-lib-07-trabecular-spongy-bone-cutaway
// Trabecular spongy bone cutaway: 3D proximal femur specimen with dense ivory
// cortical shell cleanly sectioned to expose an anisotropic load-aligned 3D
// trabecular strut lattice and deep marrow cavities on a studio bench.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float PI = 3.14159265;
const float FAR = 18.0;

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float hash31(vec3 p) {
    vec3 q = fract(p * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3(vec3 p) {
    float s = 0.55 * vnoise3(p);
    s += 0.29 * vnoise3(p * 2.07 + vec3(11.3, 5.7, 3.1));
    s += 0.16 * vnoise3(p * 4.19 + vec3(2.9, 17.1, 8.3));
    return s;
}

// Hash adapted from David Hoskins, smooth min and tetrahedral normals after
// Inigo Quilez, filmic curve after Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// In section coordinates +Z faces the viewer. The bench is at z = -.32.
const vec3 H=vec3(.51,.235,-.002);
const vec2 A=vec2(.51,.8601744);
vec3 shaft(vec3 p){
    vec2 d=p.xy-vec2(-.325,.076);
    return vec3(dot(d,A),dot(d,vec2(-A.y,A.x)),p.z);
}
float outerBone(vec3 p){
    vec3 s=shaft(p);
    float f=smoothstep(-.72,.13,s.x);
    float r=.178+.103*f*f;
    vec2 yz=s.yz+vec2(.023*sin(6.*s.x),.142*(1.-f));
    float stem=length(vec3(max(s.x-.06,0.),yz))-r;
    vec3 q=p-vec3(-.35,.275,-.079);
    float greater=length(q*vec3(1.12,1.,.87))-.212;
    float lesser=length((p-vec3(-.27,-.235,-.112))*vec3(1.17,1.,1.1))-.112;
    float body=smin(smin(stem,greater,.14),lesser,.09);
    vec3 b=p-vec3(.027,.152,-.018);
    b.y-=.135*b.x+.039*cos(6.*b.x);
    float neck=length(vec3(max(abs(b.x)-.29,0.),b.y*.91,b.z*1.16))-.193;
    float head=length((p-H)*vec3(1.,1.015,1.))-.32;
    // Shallow ligament insertion interrupts the medial contour.
    head=smax(head,.054-length(p-vec3(.824,.146,.038)),.037);
    float d=smin(smin(body,neck,.18),head,.096);
    return max(-p.z-.32,d+.004*sin(16.*p.x+5.*p.z)*sin(17.*p.y-9.*p.z)
          +.0018*sin(43.*p.y+25.*p.x)*cos(29.*p.z-37.*p.x));
}
float thickness(vec3 p){
    float stem=1.-smoothstep(-.66,-.14,shaft(p).x);
    return .014+.052*stem+.014*(1.-smoothstep(-.26,.32,p.x))
         +.033*exp(-sq((p.x+.1)*5.)-sq((p.y+.11)*7.));
}
float section(vec3 p){
    return max(p.z-.042+.075*sat(uOpen),-.87-shaft(p).x);
}
float web(vec3 p,float inner){
    vec3 q=p;
    // Crossing arches. The medial fan widens toward the dome.
    q.y-=.117*sin(4.2*p.x+.44);
    q.x-=.33*p.y+.43*p.y*p.x;
    q+=.006*sin(p.yzx*32.+p.zxy*21.)+.0024*sin(p.zxy*97.-p*57.);
    q*=vec3(89.,116.,105.);
    vec3 a=q+1.4*sin(q.zxy*.29);
    vec3 b=q.yzx*1.17+q.zxy*.56+1.8;
    vec3 c=q.zxy*.79-q*.74+3.1;
    vec3 g=abs(vec3(dot(sin(a),cos(a.yzx)),dot(sin(b),cos(b.zxy)),dot(sin(c),cos(c.yzx))));
    g=sqrt(g*g+.012);
    float t=.37+.13*exp(75.*min(inner,0.))+.065*sin(18.*p.x+8.*p.y)*sin(21.*p.y-9.*p.z)
             +.094*exp(-sq((p.x-.49)*4.)-sq((p.y-.38)*6.))-.115*exp(-sq(p.x*6.)-sq((p.y-.12)*8.));
    float rods=smin(smax(g.x,g.y,.28),smax(smin(g.x,g.y,.32),g.z,.28),.31);
    float plate=g.x+.34+.23*sin(q.y*.4+q.x*.23);
    return (smin(rods,plate,.21)-t)*.0056;
}
float field(vec3 p){
    float d=outerBone(p),cut=section(p);
    if(max(cut,d)>.002)return max(cut,d);
    float inner=d+thickness(p);
    // Thin progressively down the endosteal wall toward the open canal.
    float canal=-.39-shaft(p).x-.61*inner+.043*sin(27.*p.z+16.*p.y);
    float taper=smoothstep(-.19,.03,canal);
    float solid=smin(-inner,max(web(p,inner)+.0039*taper,canal),.003);
    return smax(max(d,solid),cut,.0013);
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.00038;
    return safeNorm(k.xyy*field(p+e*k.xyy)+k.yyx*field(p+e*k.yyx)
                   +k.yxy*field(p+e*k.yxy)+k.xxx*field(p+e*k.xxx));
}
float shadow(vec3 p,vec3 l,bool bench){
    float t=bench?.006:.0016,vis=1.;
    for(int i=0;i<40;i++){
        vec3 x=p+t*l;
        if(x.z>.05&&!bench)break;
        float d=bench?max(outerBone(x),section(x)):field(x);
        vis=min(vis,(bench?4.:8.)*d/t);
        if(vis<.01)break;
        t+=bench?clamp(d*.56,.006,.042):max(.65*d,.0009);
        if(bench&&t>1.35)break;
    }
    return sat(vis);
}
vec3 lightDir(){
    if(uLightMode==2)return normalize(vec3(-1.,.24,.14));
    if(uLightMode==3)return normalize(vec3(.25,1.,.06));
    return normalize(vec3(-.72,.57,.83));
}
vec3 shade(vec3 p,vec3 v){
    vec3 n=normalAt(p),l=lightDir();
    float d=outerBone(p),inner=d+thickness(p);
    float depth=max(0.,-section(p));
    float core=smoothstep(-.002,.006,-inner);
    float cut=1.-smoothstep(.0004,.002,depth);
    float stain=fbm3(p*13.);
    vec3 fibre=shaft(p)*vec3(25.,225.,210.);
    float grain=mix(vnoise3(fibre),vnoise3(p*204.),smoothstep(-.45,.06,p.x));
    float pits=smoothstep(.68,.9,grain);
    vec3 tint=mix(vec3(.56,.34,.18),vec3(.91,.79,.58),stain);
    tint=mix(tint,vec3(.84,.704,.51),cut*.65);
    tint*=1.+.23*(grain-.5)-.4*pits;
    float air=exp(-depth*(4.+39.*core));
    float pore=vnoise3(p*330.);
    float ridges=vnoise3(vec3(fibre.x*.47,fibre.yz*.47+stain*3.));
    tint*=.82+.26*pore+.10*ridges;
    tint*=mix(vec3(1.),vec3(.71,.43,.21),smoothstep(.57,.88,stain+.21*grain)*(.9-.6*cut));
    vec3 relief=vec3(pore-.5,ridges-.5,grain-.5);
    n=safeNorm(n+relief*mix(.24,.082,cut));
    float sh=shadow(p+n*.0009,l,false);
    float ao=1.;
    for(int i=0;i<4;i++){
        float r=.0025*exp2(float(i));
        ao-=.17*(1.-sat(field(p+n*r)/r));
    }
    float ndl=sat(dot(l,n));
    float rim=safePow(1.-sat(dot(v,n)),3.);
    vec3 fill=mix(vec3(.085,.055,.038),vec3(.24,.29,.36),sat(n.z*.6+.3));
    if(uLightMode==3)fill*=.68;
    vec3 direct=vec3(1.08,1.,.91)*ndl*sh;
    vec3 bounce=mix(vec3(.66,.31,.15),vec3(1.),air);
    vec3 color=tint*(fill*ao*air*bounce+direct*sqrt(air)+vec3(.031,.013,.006)*ao);
    color+=vec3(.25,.31,.39)*(1.-.82*core)*rim*ao*air*sat(n.x+.2);
    color+=.055*sh*safePow(dot(n,safeNorm(v+l)),24.);
    // Attenuated warm edge light through thin plates.
    float transmission=sat(.5+field(p+l*.005)*220.);
    color+=vec3(1.,.54,.22)*transmission*air*ao*(1.-ndl)*(uLightMode==3?.64:.087);
    return color;
}
vec3 render(vec2 offset){
    float phase=2.*PI*fract(uTime/3.);
    vec3 v=normalize(vec3(-.32+.27*sin(phase),-.49+.19*cos(phase),1.));
    vec3 right=normalize(cross(vec3(0,1,0),v)),up=cross(v,right);
    bool macro=uCamMode==1;
    vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)/min(uResolution.y,.75*uResolution.x);
    vec3 target=macro?vec3(.28,.22,.02):vec3(-.008,-.066,-.085);
    vec3 ro=target+(macro?.5:1.61)*(uv.x*right+uv.y*up)+v*1.8;
    float t=(ro.z-.044)/v.z,prev=t,stop=(ro.z+.32)/v.z;
    for(int i=0;i<290;i++){
        vec3 p=ro-v*t;
        float d=field(p);
        if(d<.00010){
            if(d<0.){
                for(int j=0;j<5;j++){
                    float mid=.5*(prev+t);
                    if(field(ro-mid*v)<0.)t=mid;else prev=mid;
                }
                p=ro-t*v;
            }
            return shade(p,v);
        }
        prev=t;
        t+=d*(d>.002?.74:.57);
        if(t>stop)break;
    }
    vec3 p=ro-stop*v;
    float contact=smoothstep(-.015,.25,max(outerBone(p),section(p)));
    float sh=shadow(p,lightDir(),true);
    float pool=exp(-.92*dot(p.xy,p.xy));
    return vec3(.039,.060,.073)*(.32+.8*pool)*(.16+.84*contact)*(.41+.59*smoothstep(.0,1.,sh))*(.87+.26*vnoise3(p*195.));
}
void main(){
    vec3 x=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 tap=i==0?vec2(-.375,.125):i==1?vec2(.125,.375):i==2?vec2(.375,-.125):vec2(-.125,-.375);
        x+=.25*render(tap);
    }
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    x=(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);
    fragColor=vec4(pow(clamp(x,0.,1.),vec3(1./2.2)),1.);
}
