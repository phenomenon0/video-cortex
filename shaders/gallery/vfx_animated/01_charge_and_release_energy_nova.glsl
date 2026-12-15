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

// Hash & Procedural Noise (David Hoskins hash-without-sine style)
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(p.xyx * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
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
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
// Charge-and-release energy nova | three second orthographic stage
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_animated-lib-01-charge-and-release-energy-nova
// Filmic mapping adapted from Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float bell(float x){return exp(-x*x);}
float cloud(vec2 p){
    mat2 m=mat2(1.65,1.32,-1.32,1.65);
    float n=0.;
    float w=.53;
    for(int i=0;i<5;i++){n+=w*(vnoise2(p)-.5);p=m*p+16.;w*=.49;}
    return n;
}
const vec3 blue=vec3(.034,.49,1.35), violet=vec3(.39,.052,1.), gold=vec3(1.5,.36,.041);
float t,a,charge,flash,wave,R,front,px;
vec2 orbit;

// A differentially rotating stream field around an absorbing central eye.
vec3 plasma(vec2 p, vec3 bg){
    float r=length(p)/R;
    if(r>2.8)return bg;
    vec2 dir=p/max(length(p),.0001);
    float rays=cloud(dir*8.+orbit*.46);
    float gain=.58+.48*charge+.54*flash;
    vec3 halo=(blue*.095+violet*.055)*exp(-3.*abs(r-1.))*(1.+rays*1.8);
    vec2 q=rot(2.65*log(.13+r)-a)*p/R;
    vec2 bend=vec2(cloud(q*2.2+orbit*.5),cloud(q*2.4-12.));
    float n=cloud(q*4.+bend*1.32);
    float f=cloud(q*8.+bend*2.8+2.3*n);
    float edge=r-1.+.09*n+.13*bend.x;
    float veil=smoothstep(.8,1.12,r);
    vec3 col=bg*veil+halo*gain*smoothstep(.24,.67,r)*(1.-smoothstep(2.,2.8,r));
    float arm=cloud(q*1.9+1.12*bend)+.49*n+.23*f;
    float heat=exp(7.*arm);
    float thread=bell((arm-.085)*24.);
    vec3 flow=mix(violet, gold,smoothstep(-.14,.22,n+.47*bend.y+.23*f));
    float hole=r-.244+.048*n;
    vec3 inside=flow*(.16*heat+.24*thread+.026)*smoothstep(-.025,.12,hole);
    inside+=gold*(1.+2.*arm)*(1.6*exp(-41.*abs(hole))+.23*bell(hole*8.));
    inside+=vec3(.004,.006,.017);
    inside*=.09+.91*smoothstep(-.085,-.018,hole);
    col+=max(inside,vec3(.002))*gain*(1.-smoothstep(-.17,.13,edge));
    col+=(blue*exp(-10.*abs(edge))*.54+vec3(.39,.88,1.)*exp(-63.*abs(edge))*1.75)
        *gain*exp(3.4*f);
    return col;
}

// Integrate a corrugated expanding sheet across its thickness.
// In projection y = .97*height - .24*z. The wave plane rises to the right.
vec3 shock(vec2 p,vec3 bg,bool nearSide){
    float h=p.y-.16*p.x-.125;
    if(wave<=0. || abs(h)>.24*front+.39 || abs(p.x)>front*1.30)return bg;
    vec3 sum=vec3(0.);
    float tr=1.;
    float side=nearSide?1.:-1.;
    vec2 sheet=vec2(p.x,h*2.6)/front;
    float drift=cloud(sheet*4.+orbit);
    float lace=cloud(sheet*13.+drift*2.7+orbit);
    float wisps=cloud(sheet*26.+lace*2.+drift*5.);
    float obscuration=nearSide?mix(.0,1.,smoothstep(.12,.45,length(p))):1.;
    // Integrate along depth in co-expanding coordinates so adjacent pixels
    // share the same slices even at tangent views of the wave.
    for(int i=0;i<44;i++){
        float depth=(nearSide?43.5-float(i):float(i)+.5)*1.34/44.;
        vec2 v=vec2(p.x/front,side*depth);
        float d=length(v)-1.;
        if(abs(d+.10)>.39)continue;
        float y=h+.24*v.y*front;
        vec2 uv=rot(-.32*t)*v;
        float roll=cloud(uv*4.+y*2.);
        float m=cloud(uv*7.+vec2(roll*1.7,y*6.)+orbit);
        float D=d+.16*roll+.11*m+.094*lace+.04*wisps;
        float H=y+.19*roll+.075*m+.16*drift+.06*lace+.027*wisps;
        float density=bell(H*21.)*(bell(D*24.)*1.75+bell((D+.15)*6.)*.45);
        density*=exp(4.*m+3.9*lace+2.8*wisps)*wave*obscuration*(1.-smoothstep(.30,.39,abs(d+.10)));
        float opacity=1.-exp(-density*.15);
        vec3 src=mix(violet*.78,gold*1.65,smoothstep(-.13,.045,D+.24*m+.18*lace));
        sum+=tr*opacity*src*(.30+2.9*max(m+.11+wisps*.41,0.));
        tr*=1.-opacity;
        if(tr<.02)break;
    }
    return bg*tr+sum;
}
float kink(float u,float id){
    float i=floor(u);
    return mix(hash12(vec2(i,id)),hash12(vec2(i+1.,id)),fract(u))-.5;
}
float path(float u,float id){
    float x=u*7.+sin(3.*a+id)*.72;
    return sin(PI*u)*(.17*kink(x,id)+.067*kink(x*3.3,id+10.)+.027*kink(x*9.,id+21.));
}
vec3 arc(vec2 p,vec2 start,vec2 end,float id,float power,bool ground){
    vec2 v=end-start;
    float len=length(v);
    vec2 axis=v/len;
    vec2 side=vec2(-axis.y,axis.x);
    float along=dot(p-start,axis);
    float across=dot(p-start,side);
    if(abs(across)>.36 || along<-.1 || along>len+.1)return vec3(0.);
    float u=clamp(along/len,0.,1.);
    float d=length(vec2(along-len*u,across-path(u,id)*len));
    float w=max(px*.78,.0026);
    float tip=ground?1.:1.-smoothstep(.54,1.,u);
    vec3 c=(vec3(1.4,2.,2.5)*bell(d/w)+blue*.58*exp(-d*97.)+violet*.12*exp(-d*23.))*tip;
    float split=.31+.16*sin(id);
    float s=clamp((u-split)*2.,0.,1.);
    float fork=path(split,id)+.23*s*sign(sin(id))+path(s,id+7.)*.6;
    float df=abs(across-len*fork);
    c+=(blue*.23*exp(-df*140.)+vec3(.48,.85,1.)*bell(df/w))*smoothstep(split-.003,split+.004,u)*(1.-s);
    if(ground)c+=blue*exp(-length(p-end)*43.)*1.7;
    return c*power*smoothstep(-.012,.034,along)*(1.-smoothstep(.29,.36,abs(across)))*(1.-smoothstep(.047,.10,abs(along-len*u)));
}
vec3 bolts(vec2 p){
    vec3 c=vec3(0.);
    for(int i=0;i<7;i++){
        float k=float(i);
        vec2 b=vec2(-1.19,.24);
        if(i==1)b=vec2(-.61,.77);
        if(i==2)b=vec2(.28,.80);
        if(i==3)b=vec2(1.19,.32);
        if(i==4)b=vec2(-.82,-.648);
        if(i==5)b=vec2(.76,-.648);
        if(i==6)b=vec2(0.,-.648);
        float amp=(flash+.29*charge)*(.66+.32*sin(5.*a+2.4*k));
        c+=arc(p,normalize(b)*R*.91,b,3.7*k+1.2,amp,i>=4);
    }
    return c;
}
vec3 stage(vec2 p){
    vec2 g=vec2(p.x,-(p.y+.648)/.24);
    float r=length(g);
    float glow=.45+.38*charge+.65*flash;
    float haze=cloud(p*3.+orbit*.19);
    vec3 bg=vec3(.005,.009,.028)+vec3(.034,.049,.11)*bell(p.x*.99)*(.68+.9*haze)*glow;
    float bay=abs(fract(p.x*2.3+.5)-.5);
    bg*=.76+.35*smoothstep(.04,.09,bay);
    bg+=gold*.16*bell((bay-.075)*90.)*bell((p.y+.14)*13.);
    if(uLightMode==3)bg+=blue*.29*bell(length(p-vec2(.15,.2))*1.7);
    if(uLightMode==2)bg+=gold*.17*bell((p.x+.95)*3.);
    if(r>1.92 && g.y<0.)return bg;
    float stone=cloud(g*23.)+.35*cloud(g*133.);
    vec2 reflected=vec2(p.x,-1.296-p.y)+vec2(stone,.3*cloud(g*41.))*.037;
    vec3 mirror=plasma(reflected,vec3(.01,.017,.043))+bolts(reflected)*smoothstep(-.015,.042,g.y);
    mirror+=wave*(gold*.17+violet*.24)*bell((abs(g.x)-front*.83+stone*.08)*5.)*smoothstep(.6,1.7,g.y);
    float angle=atan(g.y,g.x+.00001);
    float coupler=abs(sin(angle*12.));
    float footprint=px*length(vec2(g.x,g.y/.24))/max(.001,r);
    float joint=abs(fract(r*2.65+.5)-.5);
    float groove=smoothstep(.004,.025,joint);
    vec3 floorCol=vec3(.009,.015,.036)*(1.+stone)+mirror*.31;
    floorCol*=.38+.62*groove;
    floorCol+=vec3(.035,.046,.07)*bell((joint-.029)/(.008+footprint*1.6))*.009/(.008+footprint*1.6)*glow;
    floorCol*=1.-.6*bell(coupler*13.)*smoothstep(.8,.86,r);
    floorCol+=gold*.44*glow*bell((r-.893)*94.)*(1.-smoothstep(.19,.25,coupler));
    floorCol+=blue*.084*glow*exp(-r*1.85);
    for(int i=0;i<3;i++){
        float radius=i==0?.31:(i==1?.76:.82);
        float d=abs(r-radius);
        float width=sqrt(.000064+.36*footprint*footprint);
        floorCol+=blue*glow*(.61*bell(d/width)*.008/width+.077*exp(-d*24.))*(i==1?.18+.82*smoothstep(.2,.26,coupler):1.);
    }
    floorCol+=gold*.18*exp(-abs(r-1.88)*89.);
    if(uLightMode==2)floorCol+=gold*.08*bell((g.x+.95+stone*.1)*5.);
    if(uLightMode==3)floorCol+=blue*.13*bell((g.x+stone*.1)*3.);
    return floorCol;
}
void main(){
    t=fract(uTime/3.);
    a=t*TAU;
    orbit=vec2(cos(a),sin(a));
    charge=smoothstep(0.,.29,t)*(1.-smoothstep(.29,.35,t));
    flash=smoothstep(.29,.37,t)*(1.-smoothstep(.41,.72,t));
    wave=smoothstep(.30,.37,t)*(1.-smoothstep(.43,.74,t));
    front=.29+.78*(1.-exp(-22.*max(t-.30,0.)));
    R=.315-.128*charge+.052*flash+.012*sin(a);
    px=(uCamMode==1?.85:2.)/max(1.,uResolution.y);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px-vec2(0.,uCamMode==1?0.:.073);
    vec3 c=shock(p,stage(p),false);
    c=plasma(p,c);
    c=shock(p,c,true)+bolts(p);
    float r=length(p);
    vec2 dir=p/max(.001,r);
    float ribbon=cloud(rot(1.73*r-a)*dir*7.+r);
    c+=blue*charge*exp(ribbon*9.)*.093*bell((r-.37)*3.)*smoothstep(R*.9,R*1.2,r);
    for(int i=0;i<3;i++){
        float j=float(i);
        float size=8.+j*4.;
        float age=fract(t-.296+j*.009);
        float scale=.47+(.79+.22*j)*(1.-exp(-5.*age));
        scale-=.72*smoothstep(.58,1.,age);
        float live=smoothstep(.0,.065,age)*(1.-smoothstep(.91,1.,age));
        vec2 grid=rot(.35*age+j)*p*size/scale;
        vec2 seed=hash22(floor(grid)+j*17.);
        vec2 delta=fract(grid)-.5-(seed-.5)*.64;
        float d=length(vec2(dot(delta,rot(.35*age+j)*dir)*.52,dot(delta,rot(.35*age+j)*vec2(-dir.y,dir.x))));
        float w=min(.046,max(px*size*.65,.022));
        c+=live*gold*bell(d/w)*(1.-smoothstep(.13,.18,length(delta)))*smoothstep(.68,.97,seed.x)*(.55+flash)*smoothstep(R,1.4*R,r)*(1.-smoothstep(.63,1.22,r));
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.23,.65,.12))*.53+.018);
    c=max(c,.002);
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(min(c,vec3(.995)),vec3(1./2.2)),1.);
}
