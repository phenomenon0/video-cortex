#version 300 es
// Thermal schlieren mirage plume | optical bench
// David Hoskins hash, Inigo Quilez SDFs and tetrahedral normal,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-thermal-lib-07-thermal-schlieren-mirage-plume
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
// Surface grain
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float sdRoundCylinder(vec3 p, float r, float rad, float h) {
    vec2 d = vec2(length(p.xz) - r + rad, abs(p.y) - h + rad);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - rad;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float sq(float a){return a*a;}
float grain(vec2 p){
    vec2 i=floor(p),u=fract(p); u=u*u*(3.-2.*u);
    return mix(mix(hash12(i),hash12(i+vec2(1,0)),u.x),
               mix(hash12(i+vec2(0,1)),hash12(i+1.),u.x),u.y)-.5;
}
float phase;
mat2 rotateBy(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Backtrace a shear layer through a train of finite vortex cores.
float heat(vec2 p,float z){
    float h=p.y-.555;
    float grow=smoothstep(.0,.62,h);
    float t=phase-TAU*h/(1.75+.52*uOpen);
    p.x-=grow*(.083*sin(t+z)+.046*sin(2.*t+.7)+.055*h);
    vec2 q=vec2(p.x,h);
    // Fine shear develops only after the laminar region above the plate.
    vec2 adv=vec2(p.x*12.+z*.44,t);
    vec2 fold=vec2(sin(adv.x+2.*t+sin(t*3.)),cos(adv.x*.71-t*4.));
    q+=grow*.032*fold;
    q+=grow*.011*sin(adv.xx*vec2(2.1,3.2)+t*vec2(5.,-7.)+fold.yx*2.);
    for(int i=0;i<7;i++){
        float f=float(i);
        float age=fract(phase/TAU+f/7.+.026*sin(f*6.8+2.));
        float y=age*(1.75+.52*uOpen)-.12;
        float r=.099+.034*sin(1.3+f*2.7)+.058*grow;
        for(int j=0;j<2;j++){
            float side=float(j)*2.-1.;
            vec2 c=vec2(side*(.16+.075*sin(f*4.1+side+z*.45))+.028*sin(f*1.8),y+.092*sin(f*2.4+side+z*.68));
            vec2 d=q-c;
            float spin=side*(2.97+1.28*sin(f*2.1+side*1.7))*smoothstep(-.03,.52,y)*(1.-smoothstep(1.28,1.61,y));
            q=c+rotateBy(spin*exp(-dot(d,d)/(r*r)))*d;
        }
    }
    float a=q.x*19.+z*.5;
    float wave=t-3.1*(q.y-h);
    q+=grow*vec2(.034*sin(2.*wave+1.5*sin(a*.55+wave)),.016*sin(a+3.*wave));
    q.x+=grow*(.019*sin(3.*wave+a)+.008*sin(6.*wave-1.6*a+.9*sin(a+wave))+.003*sin(11.*wave+2.6*a));
    float w=.155+.18*exp(-h*8.)+.047*h;
    float core=exp(-sq(q.x/w)*1.28);
    return core*(1.+.14*cos(34.*q.x+z+sin(wave*4.))+.082*sin(52.*q.x+z-wave*2.))
          *smoothstep(-.025,.044,h)*exp(-.69*h);
}
vec2 optics(vec3 ro,vec3 rd){
    vec2 p=(ro-rd*ro.z/rd.z).xy;
    if(abs(p.x)>.94 || p.y<.48)return vec2(0);
    vec2 g=vec2(0);
    vec2 e=vec2(.009,0.);
    for(int i=-2;i<=2;i++){
        float z=float(i)*.105;
        vec2 q=p+rd.xy*z/rd.z;
        g+=(3.-abs(float(i)))*vec2(heat(q-e,z*4.)-heat(q+e,z*4.),
                              heat(q-e.yx,z*4.)-heat(q+e.yx,z*4.));
    }
    return g/(9.*2.*e.x);
}
float mark(float x,float spacing,float width){
    float d=abs(mod(x+.5*spacing,spacing)-.5*spacing);
    return 1.-smoothstep(width,width+.0038,d);
}
vec3 target(vec2 p,vec2 g){
    vec2 b=abs(p-vec2(0,1.4));
    float border=min(1.79-b.x,1.21-b.y);
    vec2 v=p+g*(.00295+.0017*uOpen)/sqrt(1.+dot(g,g)*.006);
    float ink=max(.26*mark(v.x,.12,.0007),.4*mark(v.y,.06,.0011));
    ink=max(ink,.62*mark(v.x,.72,.002));
    ink=max(ink,.62*mark(v.y,.36,.002));
    if(border<.06){
        float a=1.79-b.x<1.21-b.y?p.y:p.x;
        ink=max(mark(a,.036,.001)*step(.036,border),mark(a,.18,.002)*step(.014,border));
    }
    vec3 light=vec3(.32,.49,.58)*(.98-.14*b.x*b.x-.12*b.y*b.y);
    if(uLightMode==3) light*=1.46;
    float knife=g.x-.16*g.y;
    light*=exp(1.56*knife/sqrt(23.+knife*knife));
    if(border<0.){
        float x=abs(b.x-1.61);
        float rail=1.-smoothstep(.07,.074,x);
        float shine=exp(-sq((x-.046)/.009));
        vec3 frame=vec3(.022,.034,.047)*(.68+.33*grain(vec2(p.x*15.,p.y*351.)));
        frame+=.14*exp(-sq((border+.008)/.004))+.082*exp(-sq((border+.065)/.005));
        vec2 bolt=vec2(x,p.y-.156);
        frame+=.15*exp(-sq((length(bolt)-.016)/.004))-.01*exp(-sq(length(bolt)/.01));
        if(border<-.078)frame=vec3(.009,.017,.026)+rail*vec3(.06,.085,.108)*(.5+shine*3.)*smoothstep(.0,.09,p.y);
        return frame;
    }
    return light*(1.-ink)*(.62+.38*smoothstep(.0,.102,border));
}
vec2 joinMat(vec2 a,float d,float id){return d<a.x?vec2(d,id):a;}
float disk(vec3 p,float y,float r,float h,float b){
    return sdRoundCylinder(p-vec3(0,y,0),r,b,h);
}
vec2 model(vec3 p){
    float r=length(p.xz);
    vec2 m=vec2(disk(p,.025,.477,.025,.009),1.);
    m=joinMat(m,disk(p,.121,.562,.071,.014),2.);
    m=joinMat(m,disk(p,.203,.546,.011,.004),3.);
    m=joinMat(m,disk(p,.246,.478,.032,.009),4.);
    m=joinMat(m,disk(p,.35,.401,.072,.006),5.);
    float a=atan(p.x,p.z+1.e-8);
    float pitch=.0295;
    float y=.30575+pitch*(a/TAU);
    y+=pitch*clamp(floor((p.y-y)/pitch+.5),0.,3.);
    m=joinMat(m,length(vec2(r-.410,p.y-y))-.011,6.);
    m=joinMat(m,disk(p,.4885,.493,.0665,.015),4.);
    vec3 d=p.xzy-vec3(0,.553,.121);
    m=joinMat(m,disk(d,.009,.066,.012,.004),3.);
    m=joinMat(m,disk(d,.045,.054,.024,.004),7.);
    return m;
}
vec3 surface(vec3 p,vec3 rd,float id){
    vec2 k=vec2(1,-1);
    float e=.00065;
    vec3 n=normalize(k.xyy*model(p+e*k.xyy).x+k.yyx*model(p+e*k.yyx).x+
                     k.yxy*model(p+e*k.yxy).x+k.xxx*model(p+e*k.xxx).x);
    float r=length(p.xz),a=atan(p.x,p.z+1.e-7);
    float top=smoothstep(.51,.55,p.y);
    float pits=mix(grain(vec2(a*.482,p.y)*275.),grain(p.xz*310.),top);
    float scale=grain(vec2(a*29.,p.y*60.))*.4+grain(vec2(a*8.,p.y*18.))*.6;
    float brush=grain(vec2(a*11.,p.y*570.));
    float lathe=grain(vec2(r*522.,a*.5));
    float axial=abs(n.y);
    scale=mix(scale,grain(15.*p.xz)+.36*grain(53.*p.xz),axial);
    pits=mix(pits,grain(p.xz*310.),axial);
    float textureGrain=id==4.?pits*.72+scale*.8:brush*.52;
    vec3 R=reflect(rd,n);
    R.y+=.06*textureGrain;
    R.x+=.025*pits;
    float shift=uLightMode==2?1.4:uLightMode==3?-.8:0.;
    float key=exp(-sq((R.x+.77-shift)*4.))*smoothstep(-.7,.4,R.z);
    float strip=exp(-sq((R.x-.88)*9.))*smoothstep(-.75,.22,R.z);
    vec3 env=vec3(.033,.052,.081)+vec3(1.,.92,.78)*key+vec3(.55,.78,1.)*strip*1.5;
    env+=vec3(.48,.68,.83)*smoothstep(.4,.82,-R.z);
    env+=vec3(.85,.95,1.)*smoothstep(.42,.94,R.y);
    vec3 tint=vec3(.07,.09,.115);
    if(id==1.)tint=vec3(.018);
    if(id==3.)tint=vec3(.51,.52,.54);
    if(id==4.)tint=mix(vec3(.066,.073,.09),vec3(.152,.111,.075),.5+scale*1.62);
    if(id==7.)tint=vec3(.65,.34,.12);
    if(uLightMode==3)env=env*.52+vec3(.41,.64,.88)*smoothstep(.67,.98,-R.z);
    vec3 c=tint*(env+.035)*(.84+.64*textureGrain);
    if(id==3.){
        c*=.18+.82*smoothstep(.478,.549,r);
        c+=vec3(.26,.051,.009)*exp(-sq((r-.493)/.041))*max(n.y,0.);
    }
    if(id==2.){
        c*=.26+.74*smoothstep(.046,.126,p.y);
        c*=1.-.83*exp(-sq(length(vec2(a*.56,p.y-.121))/.086));
        c*=1.-.78*exp(-sq((p.y-.17)/.003));
        float vent=(1.-smoothstep(.006,.011,abs(mod(a+.024,.048)-.024)))*(1.-smoothstep(.024,.032,abs(p.y-.12)))*smoothstep(.16,.19,abs(a));
        c*=1.-.93*vent;
    }
    if(id==7.){
        vec2 q=p.xy-vec2(0,.121);
        float radius=length(q);
        c+=vec3(.24,.13,.045)*n.z*(.9+.25*grain(vec2(radius*530.,2.))+.62*exp(-sq((q.x-.55*q.y)/.009)));
        c*=1.-.7*exp(-sq((radius-.044)/.002));
        c*=.8+.2*sin(atan(q.y,q.x+1.e-7)*42.)*(1.-n.z);
        if(abs(q.x-.33*q.y)<.003 && q.y>.012)c=vec3(.01);
    }
    if(top>0.){
        float fan=exp(-sq((p.x-.65*p.z)/(r+.002)*4.));
        float groove=1.-smoothstep(.003,.007,min(abs(r-.26),abs(r-.422)));
        c=mix(c,c*(.62+.4*lathe+.26*pits)+vec3(.18,.21,.26)*fan*(.8+lathe),top)*(1.-.8*groove);
    }
    float power=uLightMode==1?.11:1.+uOpen*.45;
    vec3 red=vec3(1.,.073,.009)*power;
    if(id==5.)c=(red*.31+vec3(.012))*(.68+.75*brush)*smoothstep(.058,.086,.145-abs(p.y-.35));
    if(id==6.)c=vec3(3.2,.35,.029)*power*(.22+.78*abs(dot(rd,n)))*(.79+.2*cos(3.*a+p.y*44.)+.12*pits);
    if(id==4.)c+=red*exp(-max(0.,abs(p.y-.35)-.069)*59.)*(.035+1.64*max(0.,.49-r)*10.)*(.94+.25*pits);
    return c;
}
vec3 draw(vec2 uv){
    bool close=uCamMode==1;
    vec3 ro=close?vec3(.49,.96,1.89):vec3(0,1.36,4.1);
    vec3 fw=normalize((close?vec3(0,.586,0):vec3(0,.924,0))-ro);
    vec3 right=normalize(cross(fw,vec3(0,1,0)));
    vec3 rd=normalize(fw*(close?1.88:1.735)+uv.x*right+uv.y*cross(right,fw));
    float t=(ro.z-.65)/-rd.z;
    for(int i=0;i<112;i++){
        vec3 p=ro+t*rd;
        if(p.z<-.63||p.y<0.||p.y>.56&&rd.y>=0.)break;
        vec2 m=model(p);
        if(m.x<.00036)return surface(p,rd,m.y);
        t+=m.x*.92;
    }
    vec3 b=ro+rd*((-1.25-ro.z)/rd.z);
    if(b.y>.0)return target(b.xy,optics(ro,rd));
    vec3 p=ro-rd*ro.y/rd.y;
    float r=length(p.xz);
    float shadow=smoothstep(.48,.93,r);
    float castShadow=smoothstep(.47,.83,length(p.xz-vec2(.31,-.18)));
    float reflection=smoothstep(.54,.68,r)*(1.-smoothstep(.16,.65,abs(p.x)));
    float occlusion=1.-.71*exp(-sq((abs(p.x)-1.61)/.15)-sq((p.z+1.25)/.16));
    vec3 c=vec3(.044,.073,.096)*(.16+.84*shadow)*(.48+.52*castShadow)*(.92+.23*grain(p.xz*vec2(55,290))+.24*grain(p.xz*147.)+.21*grain(p.xz*7.))*occlusion;
    c+=vec3(.135,.021,.003)*exp(-sq((p.z-.92)*2.))*reflection*(.73+.65*grain(p.xz*vec2(22,167.)));
    return c;
}
void main(){
    phase=TAU*fract(uTime/3.);
    vec2 pos=gl_FragCoord.xy-.5*uResolution;
    vec3 c=.5*(draw((pos+vec2(.24,.19))/uResolution.y)+draw((pos-vec2(.24,.19))/uResolution.y));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(.027+.95*pow(acesToneMap(c),vec3(.45455)),1.);
}
