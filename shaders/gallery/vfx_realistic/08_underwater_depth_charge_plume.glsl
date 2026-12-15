#version 300 es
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

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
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

    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

const mat2 ROT2 = mat2(0.80, -0.60, 0.60, 0.80);

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = ROT2 * p * 2.07 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

vec3 acesToneMap(vec3 x) {
    x = x / (1.0 + 0.16 * max(x, vec3(0.0)));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 0.992);
}
// Underwater depth charge plume — vfx_realistic/08
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_realistic-lib-08-underwater-depth-charge-plume
// Original Hoskins hashes and Narkowicz filmic curve retained.
// Schlick surface reflection and Beer-Lambert spray extinction.
float t,a,impulse,glow,extent;
vec3 key;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
vec3 sky(vec3 d){
    vec2 uv=d.xy/max(.17,d.y+.31);
    float n=fbm2(uv*vec2(2.4,5.)+3.);
    n=.56*n+.44*fbm2(uv*vec2(6.,13.)+n*2.);
    float shine=exp(-3.8*length(d.xy-vec2(.41,.36)));
    vec3 c=mix(vec3(.007,.014,.03),vec3(.041,.063,.085),exp(-6.*max(0.,d.y)));
    return c*(.42+n)+vec3(.18,.22,.28)*shine*(.08+smoothstep(.31,.74,n));
}
float water(vec2 p){
    float w=.081*sin(dot(p,vec2(1.7,2.7))-a)+.048*sin(dot(p,vec2(-3.,4.5))-2.*a)
       +.028*sin(dot(p,vec2(3.,8.))+2.*a)+.018*sin(dot(p,vec2(-11.,9.))-3.*a);
    float r=length(p);
    return w+.064*sq(w*5.)+impulse*(.42*exp(-r*r)+.16*exp(-sq((r-.48-1.42*t)*3.6)));
}
vec3 ocean(vec3 ro,vec3 rd,inout float farT){
    if(rd.y>=0.) return sky(rd);
    float s=.1,b=s;
    for(int i=0;i<84;i++){
        vec3 p=ro+s*rd;
        float h=p.y-water(p.xz);
        if(h<0.)break;
        b=s;s+=max(.008,h*.78+s*.009);
        if(s>65.)return sky(rd);
    }
    for(int j=0;j<7;j++){
        float m=(b+s)*.5;
        vec3 p=ro+m*rd;
        if(p.y>water(p.xz))b=m;else s=m;
    }
    farT=s;
    vec2 p=ro.xz+rd.xz*s;
    vec2 e=vec2(.01,0.);
    float h=water(p),r=length(p);
    vec2 q=p*vec2(13.,27.)+vec2(sin(a),cos(a))*.53;
    float f=fbm2(q);
    vec2 slope=vec2(h-water(p+e),h-water(p+e.yx))*100.;
    slope+=1.09*(vec2(fbm2(q+f*2.),fbm2(q.yx-f*3.))-.49);
    vec3 N=normalize(vec3(slope.x,1.,slope.y));
    vec3 R=reflect(rd,N);
    float F=.02+.98*pow(sat(1.+dot(N,rd)),5.);
    float refl=exp(-sq((p.x+R.x*p.y)*.98))*smoothstep(.0,.5,R.y)*impulse*(1.-smoothstep(1.9,2.6,t));
    vec3 env=mix(vec3(.023,.05,.085),vec3(.22,.32,.42),sat(R.y));
    env+=vec3(1.4,1.42,1.45)*pow(sat(dot(R,key)),48.);
    env+=refl*vec3(.37,.56,.68);
    env+=vec3(1.1,1.36,1.6)*pow(sat(R.y),6.)+vec3(3.,3.2,3.4)*pow(sat(dot(R,normalize(vec3(.15,.63,-.8)))),94.);
    vec3 c=mix(vec3(.002,.018,.026)*(.75+h*2.),env,.046+.94*F);
    c+=glow*vec3(.005,.59,.65)*exp(-.75*r*r)*(.3+f);
    float foam=impulse*(exp(-sq((r-.5-1.42*t)*2.7))+.93*exp(-.52*r*r));
    c=mix(c,vec3(.24,.36,.42)*(.65+.5*dot(N,key)),smoothstep(.91,1.34,foam*.66+f+max(0.,h)*.64));
    return mix(c,sky(rd),smoothstep(10.,34.,s));
}
// Invert the expanding trajectory to keep the torn filament pattern
// attached to parcels of water as they climb, fan out and fall.
float field(vec3 p,bool fine){
    float y=max(0.,p.y);
    float height=(y+2.45*t*t)/(.024+t);
    float spread=.29+.20*t+.123*y;
    vec2 x=(p.xz-vec2(.07*t*t-.065*y,.045*y))/spread;
    float r=length(x);
    vec3 q=vec3(x.x,height*.82,x.y);
    float roll=noise3D(q*1.86+8.);
    q+=.38*vec3(roll,noise3D(q*2.1),noise3D(q*1.67+41.));
    float n=noise3D(q*2.28)+.56*noise3D(q*4.7+31.)+.32*noise3D(q*9.67);
    if(fine)n+=.21*noise3D(q*19.5)+.17*noise3D(q*40.2)+.128*noise3D(q*82.)+.079*noise3D(q*164.);
    else n+=.293;
    float top=5.5+.13*uOpen-height-.61*r*r;
    float body=min(1.14-r,1.04*top)+1.6*(n-1.14);
    vec3 surf=vec3(p.xz/(.43+t),y-.09*t);
    float eddy=noise3D(surf*4.8)+.51*noise3D(surf*10.3)+.26*noise3D(surf*22.);
    if(fine)eddy+=.18*noise3D(surf*49.)+.12*noise3D(surf*99.);
    else eddy+=.15;
    float skirt=.18-length(vec2((length(p.xz)-.75*t-.27)*.53,y*.91))+.66*(eddy-1.06);
    skirt-=.46*(1.-smoothstep(0.,.48,t));
    // Faster lateral sheets separate from the dense throat.
    vec2 side=(p.xz-vec2(.065*t*t,0.))/(.24+t);

    vec2 flank=vec2(abs(side.x)-(.33-.038*sign(side.x))*height,side.y+.12*height);
    vec3 stream=vec3(flank.x,flank.y,height*.51)+sign(side.x)*9.;
    float sheet=noise3D(stream*4.)+.55*noise3D(stream*8.3)+.32*noise3D(stream*16.7);
    if(fine)sheet+=.22*noise3D(stream*35.)+.14*noise3D(stream*71.);
    else sheet+=.18;
    stream+=vec3(noise3D(stream*5.),noise3D(stream*7.),0.)*.21;
    sheet+=.28*(noise3D(stream*23.)-.5)+.18*(noise3D(stream*56.)-.5);
    float jets=.23-length(flank*vec2(.86,1.2))+.54*(sheet-1.15);
    jets=min(jets,(4.59+.19*sign(side.x)-height)*.48+.29*(sheet-1.));
    jets=min(jets,(1.95-abs(side.x))*.82+.35*(sheet-1.12));
    return min(max(max(body,1.98*jets),skirt*1.52),(extent-length(p.xz))*2.-.34);
}
vec3 plume(vec3 ro,vec3 rd,vec3 bg,float farT){
    float s=(ro.z-extent)/(-rd.z),endT=min(farT,(ro.z+extent)/(-rd.z));
    if(endT<=s || impulse<=0.)return bg;
    float stepT=(endT-s)/164.;
    float T=1.;
    vec3 col=vec3(0.);
    s+=stepT*(.28+.44*hash12(gl_FragCoord.xy));
    for(int i=0;i<164;i++,s+=stepT){
        vec3 p=ro+s*rd;
        if(p.y>5.6 || p.y<-.25 || length(p.xz)>extent)continue;
        float d=field(p,true);
        if(d<-.29)continue;
        float density=smoothstep(-.29,.31,d);
        float shadow=0.;
        for(int j=1;j<=4;j++){
            float k=float(j);
            shadow+=k*max(0.,field(p+key*(.046*k*k),false)+.24);
        }
        float lee=smoothstep(.1,1.,-p.x*key.x)*(1.-smoothstep(1.,3.6,p.y))*(1.-smoothstep(1.35,2.2,t));
        float sun=exp(-1.62*shadow-lee*1.38);
        float froth=smoothstep(.41,.83,noise3D(p*vec3(8.,3.,8.)-vec3(0.,t*3.,0.))*.6+
                      noise3D(p*vec3(21.,7.,21.)-vec3(0.,t*7.,0.))*.4);
        vec3 light=vec3(.019,.045,.075)*(.46+.27*p.y)*(.56+.84*density)*(.61+.88*froth)+sun*vec3(1.13,.99,.79);
        light+=glow*vec3(.018,.78,.66)*exp(-dot(p,p)*.85)*(.68+.85*froth);
        float alpha=1.-exp(-8.5*density*impulse*stepT);
        col+=light*T*alpha;
        T*=1.-alpha;
        if(T<.02)break;
    }
    return col+T*bg;
}
// Sparse droplets are indexed by launch velocity, with separate depths.
// Small footprints stay inside their original cells.
vec3 rain(vec3 ro,vec3 rd,float farT){
    vec3 c=vec3(0.);
    for(int i=0;i<6;i++){
        float id=float(i);
        float z=(id-2.5)*.23*(t+.24);
        float s=(ro.z-z)/(-rd.z);
        vec2 p=ro.xy+s*rd.xy;
        if(s>=farT || p.y<0.)continue;
        vec2 v=vec2((p.x-.065*t*t)/(.24+t),(p.y+2.45*t*t)/(.024+t));
        float b=abs(v.x);
        float h=5.86-.49*b*b;
        float mask=smoothstep(.0,.75,p.y)*(1.-smoothstep(h-.42,h+.16,v.y));
        float arc=exp(-sq((b-.35*v.y)*2.8))+exp(-sq(b*1.84));
        vec2 cell=v*(26.+id*2.6)+id*17.;
        vec2 ix=floor(cell);
        float clump=noise2D(ix*.105+id*22.);
        if(hash12(ix+4.)>.42*smoothstep(.33,.84,clump))continue;
        vec2 delta=fract(cell)-.18-.64*vec2(hash12(ix),hash12(ix+9.));
        vec2 drift=normalize(vec2(v.x+.001,v.y-4.9*t));
        float d=length(delta-.54*dot(delta,drift)*drift);
        float size=.011+.058*sq(hash12(ix+1.2));
        float aa=clamp(9.*(26.+id*2.6)/((.16+t)*uResolution.y*(uCamMode==1?3.22:1.31)),.013,.15);
        c+=vec3(.66,.79,.88)*(1.-smoothstep(size-aa,size+aa,d))*min(1.,size/aa)*impulse*mask*(.22+.34*arc)*(.28+.94*hash12(ix+17.))*smoothstep(.0,.4,farT-s);
    }
    return c;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    float phase=fract(uTime/3.);
    a=TAU*phase;
    t=mod(phase*3.+.09,3.);
    impulse=smoothstep(0.,.20,t)*(1.-smoothstep(2.29,2.93,t));
    glow=(uLightMode==1?.035:1.)*impulse*exp(-1.02*t)*2.4;
    extent=2.12+.86*t;
    key=normalize(vec3(.76,.64,-.36));
    if(uLightMode==2)key=normalize(vec3(-1.,.19,.24));
    if(uLightMode==3)key=normalize(vec3(.22,.48,-1.));
    if(uLightMode==1)key=normalize(vec3(.6,.7,.44));
    vec3 ro=vec3(0.,.86,9.);
    bool macro=uCamMode==1;
    vec3 fw=normalize(vec3(macro?.55:0.,(macro?2.63:2.16)-ro.y,-9.));
    vec3 rt=normalize(cross(fw,vec3(0.,1.,0.)));
    vec3 rd=normalize(fw*(macro?3.22:1.31)+uv.x*rt+uv.y*cross(rt,fw));
    float farT=80.;
    vec3 c=ocean(ro,rd,farT);
    c=plume(ro,rd,c,farT)+rain(ro,rd,farT);
    c=pow(acesToneMap(max(vec3(.001),c*(1.-.45*dot(uv,uv)))),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
