#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-06-stress-fringes-between-crossed-polarizers
// Stress fringes between crossed polarizers
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
const float PI=3.14159265;
const float FAR=24.;
float sq(float x){return x*x;}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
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
float phaseNoise(vec3 p){
    uvec3 k=uvec3(ivec3(floor(p)));
    uint v=(k.x*2246822519u)^(k.y*3266489917u)^(k.z*668265263u);
    v=(v^(v>>13u))*2246822519u;
    return float(v>>8u)/16777216.-.5;
}
float line(float x,float width){return 1.-smoothstep(width,width+.003,abs(x));}
float gridLine(float x,float period){return abs(fract(x/period+.5)-.5)*period;}
struct Finish {vec3 base;float metal;float rough;};
struct View {vec3 eye;vec3 at;float focal;};
const float INDEX=1.48;
const vec3 EXTINCTION=vec3(.18,.12,.14);
uniform int uCamMode;
uniform int uLightMode;
float load,seat,angle;
bool through;
View view(){
    if(uCamMode==1)return View(vec3(1.42,2.45,.88),vec3(.48,.20,0),4.53);
    return View(vec3(.82,5.1,2.33),vec3(0,.09,.111),4.26);
}
float volume(vec3 p){
    p.xz=spin(.105)*p.xz;
    return box3(p-vec3(0,.306,0),vec3(.91,.016,.826),.006);
}
vec2 scene(vec3 p){
    vec2 m=vec2(through?10.:volume(p),1);
    vec3 a=p;a.x=abs(a.x);
    // Grounded light table with a polarizing cover.
    m=nearer(m,vec2(box3(p-vec3(0,.02,0),vec3(1.147,.02,.944),.014),7));
    vec3 b=p;b.xz=spin(-.085)*p.xz;
    m=nearer(m,vec2(box3(b-vec3(0,.06,0),vec3(.902,.020,.834),.008),4));
    float relief=.695-seat;
    float profile=max(length(p.xz*vec2(1.,1.-.36*relief))-.695,a.x-seat);
    m=nearer(m,vec2(extrude(profile,abs(p.y-.16)-.08,.004),3));
    vec3 post=vec3(a.x-.756,p.y-.185,abs(p.z)-.63);
    m=nearer(m,vec2(disk(post,.038,.082,.004),2));
    vec2 h=abs(post.xz);
    float hex=max(h.x,.5*h.x+.866025*h.y);
    float cap=disk(post-vec3(0,.093,0),.029,.012,.002);
    m=nearer(m,vec2(max(cap,min(.097-post.y,.013-hex)),8));
    post.y=abs(post.y)-.092;
    m=nearer(m,vec2(max(disk(post,.056,.013,.004),p.y>.2?.030-length(post.xz):-.1),5));
    // Sliding platen, plunger and fixed guide
    m=nearer(m,vec2(box3(a-vec3(seat+.055,.16,0),vec3(.055,.07,.147),.009),2));
    vec3 ax=vec3(p.y-.16,a.x,p.z);
    m=nearer(m,vec2(disk(ax-vec3(0,seat+.229,0),.062,.119,.005),5));
    m=nearer(m,vec2(max(box3(a-vec3(1.041,.16,0),vec3(.093,.12,.17),.015),.063-length(ax.xz)),2));
    m=nearer(m,vec2(max(disk(ax-vec3(0,.94,0),.088,.008,.003),.063-length(ax.xz)),6));
    m=nearer(m,vec2(max(disk(ax-vec3(0,1.146,0),.095,.012,.003),.053-length(ax.xz)),5));
    m=nearer(m,vec2(disk(ax-vec3(0,seat+.44,0),.052,.092,.002),6));
    float t=atan(ax.z,ax.x+1e-7)-sign(p.x)*angle;
    float k=ax.y-seat;
    float knurl=.0022*cos(40.*t)*smoothstep(.54,.551,k)*(1.-smoothstep(.656,.668,k));
    knurl-=.0025*exp(-sq((k-.665)/.002));
    m=nearer(m,vec2(disk(ax-vec3(0,seat+.606,0),.133+knurl,.074,.009),6));
    return m;
}
vec3 floorColor(vec3 p){
    float g=phaseNoise(p*620.)+.36*phaseNoise(p*vec3(52,1,320));
    return vec3(.026,.033,.045)*(.65+.48*exp(-dot(p.xz+.8,p.xz+.8)*.6))*(1.+.15*g);
}
// Deviatoric stress vector (sigma_x - sigma_z, 2 tau_xz) for a pair
// of opposing radial forces. Integrate across the finite bearing arc.
vec2 stress(vec2 v){
    float r=dot(v,v)+.000001;
    return abs(v.x)*vec2(v.x*v.x-v.y*v.y,2.*v.x*v.y)/(r*r);
}
vec3 fringe(vec3 p){
    vec2 q=p.xz/.695;
    // Finite thickness averages the field near the bearing surface.
    float gap=seat/.695-abs(q.x);
    q.x-=sign(q.x)*.017*exp(-max(0.,gap)/.021);
    vec2 s=vec2(0);
    float arc=acos(seat/.695);
    for(int i=-14;i<=14;i++){
        float u=float(i)/14.5;
        vec2 h=vec2(cos(arc*u),sin(arc*u));
        s+=sqrt(1.-u*u)*(stress(q-h)+stress(q+h));
    }
    s/=22.82;
    float order=length(s)*(.53+.86*load);
    float axis=sq(dot(s,vec2(.953,-.303)))/max(1e-7,dot(s,s));
    // Approximate finite RGB passbands as Gaussians in reciprocal wavelength.
    vec3 phi=2.*PI*order*vec3(.852,1.,1.178);
    vec3 contrast=exp(-phi*phi*vec3(.00058,.00084,.00077));
    vec3 spectrum=.5-.5*cos(phi)*contrast;
    return vec3(.003,.005,.009)+1.29*axis*spectrum*vec3(1.,.94,.96);
}
Finish material(vec3 p,float id){
    float grain=phaseNoise(p*690.);
    if(id==6.){
        float a=atan(p.z,p.y-.16+1e-7)-sign(p.x)*angle;
        float k=abs(p.x)-seat;
        float band=k>.542&&k<.67?.83+.17*cos(40.*a):1.;
        return Finish(vec3(.61,.295,.071)*band*(1.+grain*.1),.94,.22);
    }
    if(id==8.&&p.y<.286)return Finish(vec3(.012),.12,.6);
    if(id==8.)return Finish(vec3(.48,.25,.085)*(.98+.13*grain),.94,.21);
    if(id==5.)return Finish(vec3(.48,.55,.63)*(.98+.08*grain),.96,.16);
    if(id==2.||id==7.){
        float brush=phaseNoise(p*vec3(36,460,760));
        vec3 c=id==2.?vec3(.105,.142,.19):vec3(.034,.046,.065);
        if(p.y>.279&&abs(p.x)>1.&&abs(p.z)<.13)
            c+=.36*line(gridLine(p.z,.025),.0015)*step(abs(abs(p.x)-1.055),.025+.02*line(gridLine(p.z,.125),.003));
        return Finish(c*(1.+.19*brush+.07*grain),.84,.26);
    }
    if(id==3.)return Finish(vec3(.036,.14,.185),.16,.11);
    return Finish(vec3(.18,.29,.37),.08,.19);
}
vec3 sky(vec3 d,vec3 p,float rough){
    vec3 c=mix(vec3(.045,.052,.066),vec3(.30,.36,.42),smoothstep(-.20,.8,d.y));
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
        if(m.x<.00066)return vec2(t,m.y);
        t+=max(.00025,m.x*.79);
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
            t+=clamp(m.x*.79,.013,.23);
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
    vec3 l=normalize(((uLightMode==2)?vec3(-4.,1.,1.):vec3(-2.6,4.6,2.2))-p*.24);
    float shade=shadow(p+.003*n,l);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float s=.038*float(j*j);
        ao-=max(0.,s-scene(p+n*s).x)/s*(.15/float(j));
    }
    vec3 reflection=reflect(rd,n);
    vec3 env=sky(reflection,p,m.rough);
    if(uLightMode==2)env*=.25+1.65*abs(reflection.x);
    float ribbon=reflection.x+.57*reflection.z+.94*p.x-.64*p.z;
    env*=.44+.56*smoothstep(-1.6,.85,ribbon);
    env+=vec3(1.65,1.94,2.29)*exp(-sq((ribbon+.82)/.22));
    if(id==6.||id==5.)env+=vec3(1.9,1.77,1.63)*exp(-sq((reflection.z-.29)/.15));
    if(m.metal>.35) {
        for(int j=1;j<4;j++){
            float s=.08*float(j*j);
            env*=mix(.72,1.,smoothstep(.003,.5,scene(p+n*.007+s*reflection).x/s));
        }
    }
    float cosI=clamp(-dot(rd,n),0.,1.);
    vec3 F=mix(mix(vec3(.032),m.base,m.metal),vec3(.95),pow(1.-cosI,5.));
    vec3 diffuse=m.base*(1.-.87*m.metal)*(.28+.17*max(n.y,0.)+.86*max(dot(n,l),0.)*shade);
    vec3 softbox=vec3(.63,.59,.54)*microfacet(n,-rd,l,m.rough)*shade;
    vec3 side=normalize(vec3(2.7,1.9,-.6)-.20*p);
    softbox+=vec3(.24,.31,.38)*microfacet(n,-rd,side,m.rough);
    return max(vec3(0),ao*(diffuse+F*(env*(.65+.35*shade)+softbox)));
}
vec3 boardHit(vec3 o,vec3 d){
    if(d.y>=-.006){vec3 light=sky(d,o,.16);return light/(1.+.80*light);}
    vec3 p=o-d*(o.y/d.y);
    return floorColor(p)*(.59+.46*exp(-.086*dot(p.xz-vec2(-.7,1.4),p.xz-vec2(-.7,1.4))));
}
vec3 behind(vec3 o,vec3 d){
    through=true;
    vec2 h=trace(o,d,d.y<-.006?clamp(-o.y/d.y,0.,FAR):FAR);
    if(h.y<0.)return boardHit(o,d);
    vec3 p=o+d*h.x,n=surfaceNormal(p);
    if(h.y==3.){
        vec3 r=reflect(d,n);
        vec3 edge=sky(r,p,.065)*vec3(.31,.45,.51)+vec3(.006,.014,.023);
        if(n.y>.998)return fringe(p)*(uLightMode==3?1.65:1.);
        float y=(p.y-.08)/.16;
        return edge*(.4+.6*y+.64*exp(-sq((y-.08)/.04)))+(.05+.16*exp(-sq((y-.19)/.09)))*fringe(p);
    }
    if(h.y==4.)return vec3(.002,.004,.008)+.035*sky(reflect(d,n),p,.12)*abs(1.-n.y);
    return opaque(p,n,d,h.y)*vec3(.46,.58,.69);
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
        t+=clamp(s*.91,.0006,.45);
        if(t>4.)break;
    }
    return t;
}
vec3 lens(vec3 p,vec3 n,vec3 rd){
    float ior=INDEX;
    float incidence=clamp(dot(-rd,n),0.,1.);
    vec3 v=refract(rd,n,1./ior);
    vec3 o=p-n*.002;
    float depth=traverse(o,v);
    vec3 end=o+v*depth;
    vec3 en=boundaryNormal(end);
    vec3 outDir=refract(v,-en,ior);
    for(int bounce=0;bounce<3;bounce++){
        if(dot(outDir,outDir)>.1)break;
        v=reflect(v,en);o=end-en*.002;
        float back=traverse(o,v);
        depth+=back;end=o+v*back;en=boundaryNormal(end);
        outDir=refract(v,-en,ior);
    }
    vec3 ray=dot(outDir,outDir)<.1?reflect(v,-en):outDir;
    vec3 trans=dot(outDir,outDir)<.1?sky(ray,end,.24)*.37:behind(end+en*.006,ray);
    vec3 atten=exp(-EXTINCTION*depth);
    float f=.037+.963*pow(1.-incidence,5.);
    vec3 r=reflect(rd,n);
    vec3 reflected=sky(r,p,.07);
    if(n.y>.999){
        vec2 st=spin(.105)*p.xz;
        float x=abs(st.x),z=abs(st.y);
        float tick=line(gridLine(st.x,.032),.0013);
        float len=.021+.023*line(gridLine(st.x,.16),.003);
        if(x<.59&&z>.776-len&&z<.776)trans+=.37*tick;
        reflected=vec3(.065,.092,.132)+vec3(.85,1.05,1.3)*exp(-sq((p.x-.47*p.z+.97)/.16))
                   +vec3(.24,.32,.47)*exp(-sq((p.x-.56*p.z-.96)/.085));
    }
    return mix(trans*atten,reflected,f);
}
vec3 render(vec2 offset){
    through=false; View camera=view();
    vec3 forward=normalize(camera.at-camera.eye);
    vec3 right=normalize(cross(forward,vec3(0,1,0))),up=cross(right,forward);
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/max(1.,min(uResolution.y,uResolution.x*.75));
    vec3 rd=normalize(camera.focal*forward+uv.x*right+uv.y*up);
    float groundT=rd.y<-.002?min(FAR,-camera.eye.y/rd.y):FAR;
    vec2 h=trace(camera.eye,rd,groundT);
    vec3 p=camera.eye+rd*h.x;
    if(h.y<0.){
        if(groundT>=FAR)return floorColor(vec3(0,0,-12.))*.58;
        vec3 light=normalize(vec3(-2.6,4.6,2.2)-.24*p);
        float sh=shadow(p+vec3(0,.003,0),light);
        float illumination=.58+.49*exp(-.086*dot(p.xz-vec2(-.7,1.4),p.xz-vec2(-.7,1.4)));
        return floorColor(p)*(.32+.68*sh)*illumination;
    }
    vec3 n=surfaceNormal(p);
    if(h.y==1.)return lens(p,n,rd);

    return opaque(p,n,rd,h.y);
}
void main(){
    load=.5-.5*cos(2.*PI*fract(uTime/3.));
    seat=.693-.007*load;
    angle=load*1.13;
    vec3 linear=.5*(render(vec2(-.24,.18))+render(vec2(.24,-.18)));
    // Narkowicz filmic fit, see THIRD_PARTY_NOTICES.md
    vec3 x=max(vec3(.002),linear*.86);
    vec3 c=pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
