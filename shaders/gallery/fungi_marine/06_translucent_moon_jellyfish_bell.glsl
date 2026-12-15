#version 300 es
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

// -----------------------------------------------------------------------------
// Math & Noise Helpers
// -----------------------------------------------------------------------------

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
// Aurelia | Hoskins hash and Narkowicz filmic fit retained from original.
// See THIRD_PARTY_NOTICES.md and credit.md#shader-fungi_marine-lib-06-translucent-moon-jellyfish-bell
float t,stroke,R,H,tilt,ct,st,px,boost;
vec3 key;
float sq(float x){return x*x;}
float ga(float x){return exp(-x*x);}
float n(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash12(i),hash12(i+vec2(1,0)),f.x),
               mix(hash12(i+vec2(0,1)),hash12(i+1.),f.x),f.y);
}
float tissue(vec2 p){return .53*n(p)+.29*n(2.17*p)+.18*n(5.23*p);}
vec3 sea(vec2 p){
    vec2 q=p-vec2(-.68,1.35);
    float shaft=tissue(vec2(4.*q.x/(1.85-p.y),p.y*.5));
    vec3 c=vec3(.002,.005,.016)+vec3(.003,.064,.105)*exp(-dot(q,q)*.88)*(.42+.56*shaft);
    if(uLightMode==3)c+=vec3(.02,.095,.16)*ga(length(p)*1.6);
    for(int i=0;i<4;i++){
        float l=float(i);
        vec2 u=p*(4.+l*7.)+l*24.+.13*vec2(sin(t+l),cos(t));
        vec2 id=floor(u);
        vec2 v=fract(u)-.15-.7*vec2(hash12(id+9.),hash12(id+31.));
        float seed=hash12(id);
        float d=length(v)/(.008+.112*exp(-1.3*l)+.018*seed);
        c+=vec3(.06,.18,.24)*ga(d)*sq(smoothstep(.68,1.,seed))*(.04+l*.14);
    }
    return c;
}
// Local y is axial. The same lip curve supports the canal and all tentacle roots.
float field(vec3 p,out vec2 uv){
    float a=atan(p.z,p.x+1.e-7);
    float r=length(p.xz);
    float w=smoothstep(.38,.94,r/R);
    float l=cos(8.*a+.34*sin(3.*a));
    float y=p.y-w*(.019*l+.013*sin(3.*a+t)+.007*sin(13.*a+.4));
    float h=max(y,0.)/H;
    float d=clamp(-y,0.,.42);
    float radius=R+w*(.016*l+.012*sin(5.*a-t)+.005*sin(17.*a))
      -(.02+.09*stroke)*sq(max(0.,1.-h*3.))
      +d*(.15*sin(t-7.*d+2.*a)-.26*stroke+.06*sin(9.*a));
    uv=vec2(a,y);
    return sq(r/radius)+h*h-1.;
}
float F(vec3 p){vec2 uv;return field(p,uv);}
vec3 normal(vec3 p){
    vec2 e=vec2(.001,0);
    return normalize(vec3(F(p+e.xyy)-F(p-e.xyy),F(p+e.yxy)-F(p-e.yxy),F(p+e.yyx)-F(p-e.yyx)));
}
float vessels(float a,float s,vec2 m,float aa){
    float sector=floor(a*8./PI+.5);
    float seed=hash12(vec2(mod(sector,16.),5.));
    float x=(a-sector*PI/8.)*max(.18,s);
    x+=.032*(tissue(m*8.)-.5)+.007*sin(18.*s+seed*23.);
    float fork=smoothstep(.32+.17*seed,.78,s);
    float d=abs(x);
    if(mod(sector,2.)<.5){
        float b=abs(x)-fork*(.11+.025*seed);
        float side=abs(b)-.042*smoothstep(.66+.09*seed,.97,s);
        d=min(d,abs(side));
    }
    return smoothstep(.18,.35,s)*(.0026/aa*ga(d/aa)+.14*ga(d/.012));
}
vec3 membrane(vec3 p,vec3 eye,vec3 c){
    vec2 uv;field(p,uv);
    float a=uv.x,y=uv.y;
    vec3 N=normal(p);
    float facing=abs(dot(N,eye));
    float lit=.22+.78*max(0.,dot(N,key));
    float back=uLightMode==3?1.65:1.;
    float nearSide=.78+.37*p.z;
    float aa=max(.0026,px*.62/max(.22,facing));
    float s=atan(length(p.xz)/R,max(y,0.)/H)*2./PI;
    vec2 m=vec2(cos(a),sin(a))*s;
    float grain=tissue(m*95.);
    vec3 ice=mix(vec3(.18,.62,1.),vec3(.7,.48,1.),.35+.34*sin(4.*a+s*7.));
    float bulbs=ga(sin(4.*a+.17*sin(3.*a))/.083);
    float rim=ga(y/.012)+.4*ga((y-.021)/.006)+bulbs*ga(y/.024);
    if(y<0.){
        float u=-y;
        float k=238.*(a+.023*sin(a*7.)+u*(.137*sin(6.*a+t-u*5.)+.044*sin(14.*a+u*11.)+.042*cos(13.*a+u*8.)))/TAU;
        float id=floor(k+.5);
        float rand=hash12(vec2(mod(id,238.),2.));
        float len=.061+.30*rand+.045*cos(id*TAU/17.);
        float w=min(.32,.058+aa*19.);
        float strand=.081/w*ga((k-id+.36*(rand-.5))/w)*(1.-smoothstep(.38,.5,abs(k-id)));
        float fade=1.-smoothstep(.35*len,len,u);
        return c+ice*nearSide*back*(.52+.48*smoothstep(-.8,.4,p.z))*(.18*strand*fade+.29*rim+.009*fade);
    }
    float canal=vessels(a,s,m,aa);
    float path=1./sqrt(.023+facing*facing);
    float cells=smoothstep(.54,.88,tissue(rot2(.63)*m*139.))*smoothstep(.39,.79,n(m*35.));
    float density=(.036+.043*grain+.24*canal+.54*rim+.055*cells)*path;
    float scatter=1.-exp(-density);
    float fres=pow(1.-min(1.,facing),5.);
    vec3 refl=reflect(-eye,N);
    float spec=pow(max(0.,dot(refl,key)),32.);
    float sheen=ga((refl.y-.62)/.13)*ga((refl.x+.42)/.54);
    c+=vec3(.34,.71,1.)*.105*sheen*(.58+grain);
    vec3 light=ice*.05+ice*(.055+.84*lit+.24*boost)*back*nearSide;
    c*=exp(-density*vec3(.64,.48,.32));
    c+=light*scatter+vec3(.45,.85,1.)*(.33*fres+.08*spec)*lit;
    return c;
}
// Inward-opening horseshoes in four gastric pockets on a curved subumbrella.
vec3 gastric(vec2 q,vec3 c){
    float A=.22*ct/(R*R);
    float B=q.y-ct*(H-.115)+A*q.x*q.x;
    float D=st*st-4.*A*B;
    if(D<=0.)return c;
    vec2 v=vec2(q.x,-2.*B/(st+sqrt(D)));
    v=rot2(.36+.08*sin(t))*v/R;
    if(length(v)>.64)return c;
    float seed=sign(v.x)+3.*sign(v.y);
    vec2 g=abs(v);
    g=vec2(g.x+g.y,g.y-g.x)*.707107-vec2(.31,0.);
    float ang=atan(g.y,g.x+1.e-7);
    float b=clamp(ang,-2.31,2.31);
    float r=.145+.009*sin(3.*b+seed)+.005*sin(7.*b+seed)+.003*sin(18.*b+seed);
    float d=length(g-r*vec2(cos(b),sin(b)));
    float grain=tissue(v*84.);
    float w=.036+.004*sin(b*16.+seed)+.003*sin(33.*b+seed)+.012*grain;
    float mass=1.-smoothstep(.69*w,1.23*w,d);
    float ridge=ga((d-.77*w)/.006);
    float tubule=ga((d-.022)/.009)*(.5+grain);
    vec3 rose=mix(vec3(.39,.074,.113),vec3(1.,.45,.37),grain);
    float pouch=length(g)+.018*(tissue(v*18.)-.5);
    float web=ga((pouch-.201)/.005)+.42*ga((pouch-.189)/.012);
    float light=.78+.31*cos(b+seed)+.16*sin(b*22.+seed+sin(b*8.));
    float stomach=ga(length(v)/.123);
    return c*(1.-.58*mass)+rose*(light*(.48*mass+.24*ridge+.21*tubule)+.12*ga(d/.074))
        +vec3(.56,.38,.59)*(.12*web+.29*stomach+.12*ga((length(v)-.093)/.012));
}
// Four trailing folded ribbons. Project a continuous spine and its two
// independently gathered selvages, integrating across the local width.
vec2 spine(float h,float id){
    float a=.36+.08*sin(t)+id*PI*.5+.31*h+.17*sin(5.*h-t+id)*h;
    float r=.034+.19*sin(2.49*h)+.056*h*sin(id+t-4.*h);
    vec2 v=r*vec2(cos(a),sin(a))+h*h*vec2(.135*sin(t-h*3.),.047*cos(t-3.*h));
    float y=H-.115-h*(1.38+.115*sin(4.*id+1.));
    return vec2(v.x,ct*y-st*v.y);
}
vec3 arms(vec2 q,vec3 c){
    if(abs(q.x)>.69||q.y>.56)return c;
    for(int i=0;i<4;i++){
        float id=float((i+2)%4);
        float l=0.,r=1.;
        for(int j=0;j<13;j++){
            float mid=(l+r)*.5;
            if(spine(mid,id).y>q.y)l=mid;else r=mid;
        }
        float h=(l+r)*.5;
        vec2 f=spine(h,id);
        if(abs(q.y-f.y)>.002)continue;
        float a=h*25.+id*4.+1.6*sin(h*10.+id)-.55*sin(t-h*4.);
        float b=a*2.36+sin(42.*h+id);
        float k=sqrt(max(0.,sin(PI*h)))*(1.-h*.57);
        float w=.039*(1.-h)+.136*k*(.79+.16*cos(a)+.075*sin(b));
        float x=q.x-f.x-k*(.025*sin(a)+.008*sin(b));
        float u=x/max(.002,w);
        if(abs(u)>1.85)continue;
        float fold=a+u*2.2+.34*sin(b+u*5.);
        float lace=.046*sin(107.*h+id+4.*u)+.024*sin(217.*h+2.*sin(b)+3.*u);
        float d=abs(u)-1.+lace+.12*cos(fold);
        float fringe=ga(d/.105)+.55*ga((d+.17)/.076);
        float rib=ga((u-.22*cos(a))/.13);
        float grain=tissue(vec2(u*8.,h*87.)+id*32.);
        float tissueMask=1.-smoothstep(-.09,.07,d);
        float alpha=smoothstep(0.,.065,h)*(.29*tissueMask+.37*fringe+.21*rib)*(1.-smoothstep(.86,1.,h));
        float foldLight=.49+.34*cos(fold)+.105*cos(2.*fold+b)+.31*grain;
        vec3 tint=mix(vec3(.63,.29,.4),vec3(.26,.54,.76),h);
        c=mix(c,tint*foldLight*(.43+.76*fringe+.48*grain+.21*rib),alpha);
    }
    return c;
}
vec3 draw(vec2 p){
    vec3 c=sea(p);
    vec2 q=rot2(.32+.049*sin(t))*(p-vec2(-.055+.04*cos(t),.044+.064*sin(t-.8)));
    if(uCamMode==1)q=p+vec2(.12,.29);

    vec3 eye=vec3(0,st,ct);
    vec3 ro=vec3(q.x,q.y*ct,-q.y*st);
    float lo=-1.24;
    float f=F(ro+eye*lo);
    for(int i=1;i<=64;i++){
        if(i==33){
            c=arms(q,c);
            c=gastric(q,c);
        }
        float hi=-1.24+2.48*float(i)/64.;
        float g=F(ro+eye*hi);
        if((f<0.)!=(g<0.)){
            float l=lo,r=hi;
            for(int j=0;j<10;j++){
                float mid=.5*(l+r);
                if((F(ro+eye*mid)<0.)==(f<0.))l=mid;else r=mid;
            }
            c=membrane(ro+eye*(.5*(l+r)),eye,c);
        }
        lo=hi;f=g;
    }
    return c;
}
void main(){
    t=TAU*fract(uTime/3.);
    boost=clamp(uOpen,0.,1.);
    stroke=.5+.5*cos(t+.41*sin(t+.8));
    R=1.04-.165*stroke-.09*boost;
    H=.49+.147*stroke+.07*boost;
    tilt=(uCamMode==1?.89:.59)+.049*cos(t);
    st=sin(tilt);ct=cos(tilt);
    key=normalize(uLightMode==2?vec3(.99,.12,.05):uLightMode==3?vec3(.15,-.2,-1.):vec3(-.55,.83,-.32));
    px=(uCamMode==1?1.04:2.32)/uResolution.y;
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    vec3 c=.5*(draw(p+vec2(.25,.21)*px)+draw(p-vec2(.25,.21)*px));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    fragColor=vec4(pow(max(c,vec3(0.)),vec3(1./2.2)),1.);
}
