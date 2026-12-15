#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-deformation-lib-03-soft-contact-flattening
// Soft contact flattening
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
const float PI=3.14159265;
const float FAR=24.;
float sq(float x){return x*x;}

float box3(vec3 p,vec3 halfSize,float fillet){
    vec3 q=abs(p)-halfSize+fillet;
    return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-fillet;
}
float extrude(float profile,float cap,float bevel){
    vec2 q=vec2(profile,cap)+bevel;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-bevel;
}
float disk(vec3 p,float r,float h,float b){return extrude(length(p.xz)-r,abs(p.y)-h,b);}
vec2 nearer(vec2 a,vec2 b){return a.x<b.x?a:b;}

float line(float x,float width){return 1.-smoothstep(width,width+.003,abs(x));}
float gridLine(float x,float period){return abs(fract(x/period+.5)-.5)*period;}
struct Finish {vec3 base;float metal;float rough;};
struct View {vec3 eye;vec3 at;float focal;};
const float INDEX=1.43;
const vec3 EXTINCTION=vec3(.115,1.16,2.81);
const float baseY=.267;
uniform int uCamMode;
uniform int uLightMode;
// Revolve a stadium. V/pi = 2h a² + pi h² a + 4h³/3
// for flat patch radius a and rolling shoulder radius h.
float h,a,lid,pixel;
vec3 key;
void setup(){
    float stroke=.5-.5*cos(2.*PI*fract(uTime/3.));
    h=mix(.555,.255,stroke);
    float k=PI*h*.25;
    a=sqrt(k*k+.565/(PI*h)-2.*h*h/3.)-k;
    lid=baseY+2.*h;
    pixel=2.47/uResolution.y;
    key=normalize(uLightMode==3?vec3(-.4,.48,-1.):uLightMode==2?vec3(1.,.21,.2):vec3(-.8,1.,.62));
    if(uCamMode==1)pixel*=.425;
}
View view(){
    if(uCamMode==1)return View(vec3(2.48,1.14,3.46),vec3(.51,baseY+h,.53),8.0);
    return View(vec3(-1.45,2.02,4.76),vec3(.025,.615,0),3.79);
}
float volume(vec3 p){
    return length(vec2(max(length(p.xz)-a,0.),p.y-baseY-h))-h;
}
vec2 scene(vec3 p){
    vec2 m=vec2(volume(p),1);
    float base=disk(p-vec3(0,.220,0),1.037,.047,.015);
    vec3 bedPoint=p-vec3(0,.094,0);
    float bed=box3(bedPoint,vec3(1.18,.094,1.123),.064);
    m=nearer(m,vec2(bed,4));
    vec3 post=p-vec3(-1.00,.81,-.73);
    m=nearer(m,vec2(box3(post,vec3(.11,.622,.10),.014),5));
    m=nearer(m,vec2(base,2));
    float y=p.y-lid;
    float pad=extrude(length(p.xz)-.735,abs(y-.077)-.077,.017);
    float neck=extrude(length(p.xz)-.302,abs(y-.182)-.032,.009);
    float shank=extrude(length(p.xz)-.237,abs(y-.307)-.101,.014);
    float press=extrude(length(p.xz)-.154,abs(y-1.604)-1.21,.006);
    m=nearer(m,vec2(min(min(pad,neck),shank),3));
    return nearer(m,vec2(press,3));
}
// David Hoskins hash without sine. See THIRD_PARTY_NOTICES.md.
float hash(vec2 v){
    vec3 b=fract(v.xyx*.1031);
    b+=dot(b,b.yzx+33.33);
    return fract((b.x+b.y)*b.z);
}
float grain(vec2 v){
    vec2 q=floor(v),f=fract(v);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(q),hash(q+vec2(1,0)),f.x),mix(hash(q+vec2(0,1)),hash(q+1.),f.x),f.y);
}
vec3 floorColor(vec3 p){
    vec2 q=p.xz;
    float mottling=grain(q*7.)+.6*grain(q*34.)+.35*grain(q*168.);
    return vec3(.033,.048,.064)*(.58+.42*mottling);
}
Finish material(vec3 p,float id){
    float r=length(p.xz);
    if(id==4.)return Finish(vec3(.035,.093,.125)*(.78+.43*grain((p.xz+p.y)*215.)),.24,.39);
    if(id==5.){
        float tick=gridLine(p.y-baseY,.04);
        float major=gridLine(p.y-baseY,.20);
        float mark=line(tick,.0015)*smoothstep(-1.01,-.99,p.x+.087*line(major,.012))*smoothstep(-.65,-.63,p.z);
        return Finish(mix(vec3(.42,.49,.54),vec3(.018,.026,.038),mark),.72,.25);
    }
    if(id==3.){
        float y=p.y-lid;
        float edge=line(y-.046,.003)*smoothstep(.72,.73,r);
        float relief=smoothstep(.17,.18,y)*(1.-smoothstep(.188,.192,y));
        return Finish(vec3(.58,.62,.67)*(1.-.72*edge-.78*relief),.95,y>.404?.063:.17);
    }
    vec3 white=vec3(.60,.635,.62);
    float ring=line(r-.958,.008)+line(r-.985,.004);
    float groundMark=(line(gridLine(p.x,.185),.002)+line(gridLine(p.z,.185),.002))*.40;
    white=mix(white,vec3(.034,.051,.06),clamp(ring+groundMark,0.,1.)*smoothstep(.266,.267,p.y)*(1.-smoothstep(.997,1.015,r)));
    white*=.08+.92*smoothstep(a+.05,a+h+.11,r);
    white+=vec3(.15,.026,.003)*exp(-sq((r-a-.14)/.18));
    return Finish(white,.17,.26);
}
vec3 sky(vec3 d,vec3 p,float rough){
    vec3 c=mix(vec3(.016,.022,.035),vec3(.18,.23,.32),smoothstep(-.20,.8,d.y));
    // Finite-distance strip and window banks give flat faces a changing reflection.
    vec3 a=normalize(d+vec3(.07*p.x,.025*p.y,.08*p.z));
    vec2 uv=a.xz/max(.15,a.y);
    float blur=.085+rough*.89;
    float panel=1.-smoothstep(-blur,blur,max(abs(uv.x+.55)-.63,abs(uv.y+.33)-.83));
    float strip=1.-smoothstep(-blur,blur,max(abs(uv.x-1.32)-.17,abs(uv.y-.27)-1.55));
    float flag=1.-smoothstep(-blur,blur,max(abs(uv.y-1.7)-.23,abs(uv.x)-1.75));
    float above=smoothstep(.05,.25,a.y);
    float azimuth=atan(a.z,a.x);
    float vertical=exp(-sq((azimuth+.95)/(.095+rough*.54)))*
                   smoothstep(-.65,-.15,a.y)*(1.-smoothstep(.39,.78,a.y));
    float window=exp(-sq((azimuth-2.45)/(.20+rough*.6)))*
                 smoothstep(-.26,-.03,a.y)*(1.-smoothstep(.48,.8,a.y));
    c+=vec3(1.95,2.08,2.19)*vertical+vec3(1.36,1.14,.90)*window;
    return c*(1.-.79*flag*above)+above*(vec3(1.85,1.78,1.67)*panel+vec3(1.47,1.77,2.16)*strip);
}
vec3 surfaceNormal(vec3 p){
    const vec2 e=vec2(.0012,0);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
vec2 trace(vec3 o,vec3 d,float limit){
    float t=.002;
    for(int j=0;j<190;j++){
        vec2 m=scene(o+t*d);
        if(m.x<.00037)return vec2(t,m.y);
        t+=max(.00015,m.x*.85);
        if(t>limit)break;
    }
    return vec2(limit,-1);
}
float shadow(vec3 p,vec3 l){
    float t=.018,visibility=1.;
    for(int j=0;j<33;j++){
        vec2 m=scene(p+l*t);
        if(m.y==1.){
            // The translucent penumbra changes continuously across the edge.
            visibility=min(visibility,.69+.31*clamp(m.x*4.4/t,0.,1.));
            t+=clamp(abs(m.x)*.79,.045,.25);
        }else{
            visibility=min(visibility,clamp(4.1*m.x/t,.055,1.));
            if(visibility<.065)break;
            t+=clamp(m.x*.85,.013,.23);
        }
        if(t>2.35)break;
    }
    return visibility;
}
float microfacet(vec3 n,vec3 eye,vec3 light,float roughness){
    vec3 halfVector=normalize(eye+light);
    float ndl=max(dot(n,light),0.),ndv=max(dot(n,eye),.01);
    float nh=max(dot(n,halfVector),0.);
    float width=max(.015,pow(roughness,4.));
    float distribution=width/(PI*sq(nh*nh*(width-1.)+1.));
    return min(3.,distribution*ndl/(4.*(ndl+.16)*(ndv+.16)));
}
vec3 opaque(vec3 p,vec3 n,vec3 rd,float id){
    Finish m=material(p,id);
    vec3 l=normalize(key);
    float shade=shadow(p+.003*n,l);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float s=.038*float(j*j);
        ao-=max(0.,s-scene(p+n*s).x)/s*(.15/float(j));
    }
    float axial=smoothstep(.68,.98,abs(n.y));
    vec3 radial=normalize(vec3(p.x,0,p.z)+vec3(.00001,0,0));
    float cut=mix(p.y-(id==3.?lid:0.),length(p.xz),axial);
    float turn=grain(vec2(cut*189.,p.x*2.))-.5;
    if(id==3.){
        n=normalize(n+.026*turn*mix(vec3(0,1,0),radial,axial));
        m.base*=1.+.17*turn;
    }
    vec3 reflection=reflect(rd,n);
    vec3 env=sky(reflection,p,m.rough);
    if(id==3.){
        vec3 tangent=cross(radial,vec3(0,1,0));
        vec3 halfV=normalize(l-rd);
        float fan=exp(-sq(dot(halfV,tangent)*9.)-sq(dot(halfV,radial)*1.6));
        env=mix(env,env*.52+vec3(2.5,2.35,2.12)*fan,axial);
        env+=vec3(.39,.065,.012)*max(-reflection.y,0.)*exp(-4.*abs(p.y-lid));
    }
    if(m.metal>.35) {
        for(int j=1;j<4;j++){
            float s=.08*float(j*j);
            env*=mix(.72,1.,smoothstep(.003,.5,scene(p+n*.007+s*reflection).x/s));
        }
    }
    float cosI=clamp(-dot(rd,n),0.,1.);
    vec3 F=mix(mix(vec3(.032),m.base,m.metal),vec3(.95),pow(1.-cosI,5.));
    if(id==4.)F*=.14+.86*smoothstep(.12,.62,cosI);
    vec3 diffuse=m.base*(1.-.87*m.metal)*(.28+.17*max(n.y,0.)+.86*max(dot(n,l),0.)*shade);
    vec3 softbox=vec3(.63,.59,.54)*microfacet(n,-rd,l,m.rough)*shade;
    vec3 side=normalize(vec3(2.7,1.9,-.6)-.20*p);
    softbox+=vec3(.24,.31,.38)*microfacet(n,-rd,side,m.rough);
    if(id==2.)ao*=.42+.58*smoothstep(a+.02,a+h+.14,length(p.xz));
    if(id==4.)ao*=.46+.54*smoothstep(1.,1.09,length(p.xz));
    return max(vec3(0),ao*(diffuse+F*(env*(.65+.35*shade)+softbox)));
}

vec3 boundaryNormal(vec3 p){
    const vec2 e=vec2(.0011,0);
    return normalize(vec3(volume(p+e.xyy)-volume(p-e.xyy),volume(p+e.yxy)-volume(p-e.yxy),volume(p+e.yyx)-volume(p-e.yyx)));
}
float traverse(vec3 o,vec3 d){
    float t=.003;
    for(int i=0;i<105;i++){
        float s=-volume(o+d*t);
        if(s<.00045)break;
        t+=clamp(s*.91,.00015,.45);
        if(t>4.)break;
    }
    return t;
}
// Thin layer of air inclusions. Trace in co-moving angular / axial
// coordinates, allowing bubbles to stretch with the equator.
vec3 voids(vec3 p,vec3 v){
    vec2 local=vec2(atan(p.z,p.x)*.10*318.309886,(p.y-baseY-h)/h*13.);
    vec2 dir=vec2(dot(v.xz,vec2(-p.z,p.x))*31.831/max(.03,dot(p.xz,p.xz)),v.y*13./h);
    vec3 sum=vec3(0);
    for(int j=0;j<4;j++){
        float z=.004+float(j)*.014;
        vec2 q=local+dir*z;
        vec2 cell=mod(floor(q),vec2(200.,1000.))+float(j)*13.;
        float seed=hash(cell+9.);
        vec2 d=fract(q)-.5-.31*(vec2(hash(cell),hash(cell+44.))-.5);
        float radius=.044+.123*sq(seed);
        float dist=length(d)/radius;
        float blur=clamp(pixel*27./radius,.08,1.2);
        float mask=(1.-smoothstep(1.-blur,1.+blur,dist))*smoothstep(.945,.999,seed);
        float glint=exp(-sq(length(d/radius-vec2(.23,-.48))/.41));
        sum+=mask*vec3(.66,glint,1.-smoothstep(.04,.48,abs(dist-.8)));
    }
    return sum;
}
vec3 lens(vec3 p,vec3 n,vec3 rd){
    vec3 v=refract(rd,n,1./INDEX),o=p-.002*n;
    float path=traverse(o,v);
    vec3 end=o+v*path,en=boundaryNormal(end);
    vec3 outgoing=refract(v,-en,INDEX);
    float escape=1.-INDEX*INDEX*(1.-sq(clamp(dot(en,v),0.,1.)));
    vec3 background=vec3(.19,.18,.16);
    if(escape>0.){
        if(outgoing.y<-.015){
            float gap=(baseY-end.y)/outgoing.y;
            vec3 basePoint=end+max(gap,0.)*outgoing;
            if(length(basePoint.xz)<1.037)background=material(basePoint,2.).base*.76;
            else background=floorColor(basePoint);
        }else background=sky(outgoing,end,.36)*.57;
    }
    // Integrate light scattered toward the viewer along the refracted chord.
    // A chord toward the key supplies the optical depth on the illumination leg.
    vec3 glow=vec3(0);
    vec3 rear=normalize(vec3(-.8,.68,-1.));
    for(int j=0;j<6;j++){
        float distance=path*(float(j)+.5)/6.;
        float lightingPath=traverse(o+v*distance,rear);
        glow+=exp(-(distance+lightingPath)*vec3(.78,1.94,3.3));
    }
    float y=(p.y-baseY)/h-1.;
    float shade=shadow(p+n*.006,key);
    float diffuse=max(dot(n,key),0.)*shade;
    float contact=smoothstep(.0,.47,1.-abs(y));
    vec3 color=background*exp(-path*(EXTINCTION+vec3(1.6)))*smoothstep(.005,.27,escape);
    color+=vec3(.86,.21,.009)*glow*path*(uLightMode==3?.56:.28);
    color+=vec3(.68,.076,.007)*(.042+.82*diffuse+.15*max(-n.y,0.));
    color*=.18+.82*contact;
    float az=atan(p.z,p.x);
    vec2 uv=vec2(az,y*.72);
    float stipple=grain(uv*132.)-.5;
    color*=.78+.045*stipple+.24*max(0.,dot(key,n));
    vec3 air=voids(p,v)*smoothstep(.15,.69,contact);
    color=color*(1.-.68*min(air.x,1.))+vec3(1.,.63,.27)*(.32*air.y+.05*air.z);
    float mark=line(gridLine(atan(p.z,p.x),PI/8.),.009)*line(y,.071);
    color=mix(color,vec3(.86,.57,.24),.58*mark);
    float fresnel=.029+.971*pow(1.-clamp(-dot(rd,n),0.,1.),5.);
    vec3 ref=reflect(rd,n);
    vec3 env=sky(ref,p,.037);
    float pane=1.-smoothstep(-.048,.048,max(abs(ref.x+.57)-.26,abs(ref.y-.46)-.122));
    env+=vec3(6.4,5.7,5.2)*pane*smoothstep(.08,.35,ref.z);
    env+=vec3(2.1,2.5,2.8)*exp(-sq((ref.x-.81)/.056)-sq((ref.y-.22)/.45))*smoothstep(.05,.37,ref.z);
    env*=1.+.17*stipple;
    float t=(lid-p.y)/max(.001,ref.y);
    env=mix(env,vec3(.16,.041,.01),smoothstep(.02,.11,ref.y)*(1.-smoothstep(.7,.77,length(p.xz+t*ref.xz))));
    return mix(color,env,fresnel);
}
vec3 render(vec2 offset){
    View camera=view();
    vec3 forward=normalize(camera.at-camera.eye);
    vec3 right=normalize(cross(forward,vec3(0,1,0))),up=cross(right,forward);
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/max(1.,min(uResolution.y,uResolution.x*.75));
    vec3 rd=normalize(camera.focal*forward+uv.x*right+uv.y*up);
    float groundT=rd.y<-.002?min(FAR,-camera.eye.y/rd.y):FAR;
    vec2 h=trace(camera.eye,rd,groundT);
    vec3 p=camera.eye+rd*h.x;
    if(h.y<0.){
        if(groundT>=FAR)return floorColor(vec3(0,0,-12.))*.58;
        vec3 light=normalize(key);
        float sh=shadow(p+vec3(0,.003,0),light);
        float illumination=.58+.49*exp(-.086*dot(p.xz-vec2(-.7,1.4),p.xz-vec2(-.7,1.4)));
        return mix(floorColor(p)*(.32+.68*sh)*illumination,floorColor(vec3(0,0,-12.))*.58,smoothstep(5.,19.,groundT));
    }
    vec3 n=surfaceNormal(p);
    if(h.y==3. && p.y>lid+.15){
        float y=p.y-lid;
        if(length(p.xz)<.32 && (abs(y-.154)<.002 || abs(y-.214)<.002 || abs(y-.408)<.002))n=vec3(0,1,0);
    }
    if(h.y==2. && p.y<.195)n.y=min(n.y,0.);
    if(h.y==1.)return lens(p,n,rd);

    return opaque(p,n,rd,h.y);
}
void main(){
    setup();
    vec3 a=render(vec2(-.24,.18)),b=render(vec2(.24,-.18));
    vec3 linear=max(vec3(0),.5*(a+b));
    // ACES approximation by Krzysztof Narkowicz.
    vec3 x=linear*.8;
    vec3 c=pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(clamp(c,0.,1.),1.);
}
