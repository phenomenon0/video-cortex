#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-10-woven-selvedge
// Shuttle-woven selvedge | doubled-back ecru picks enclose a vermilion tracer.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
precision highp int;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float fp;
vec3 L;
float up(vec2 ij){
    return ij.x< -6.5 ? step(.5,mod(ij.x-ij.y,4.)) : mod(ij.x+ij.y+1.,2.);
}
vec2 level(vec2 ij,vec2 axis,float t){
    float a=up(ij), b=up(ij+axis*sign(t));
    float u=abs(t);
    return vec2(mix(a,b,u*u*(3.-2.*u))-.5,(b-a)*sign(t)*6.*u*(1.-u))*.55;
}
vec3 yarn(vec3 dye,float s,float t,vec2 d,vec2 h){
    s=clamp(s,-.999,.999);
    float cap=sqrt(1.-s*s);
    vec2 side=vec2(d.y,-d.x);
    vec3 n=normalize(vec3(1.04*s*side-cap*h.y*d,cap));

    float angle=asin(s);
    float phase=angle+1.67*t+.54*noise(vec2(t*1.3,angle*.7));
    float twist=3.*phase+1.9*noise(vec2(t*.35,1.));
    float ply=cos(twist)*.9-.32*cos(2.*twist);
    float footprint=fp*(1.7+2.25/max(cap,.2));
    float strands=(noise(vec2(t*3.,phase*6.))-.5)*exp(-sq(footprint*2.5));
    float fine=noise(vec2(t*6.,phase*14.+strands*1.7))-.5;
    float fil=noise(vec2(t*10.,phase*28.+fine*2.))-.5;
    float hair=strands*.64+fine*exp(-sq(footprint*5.))+fil*exp(-sq(footprint*11.));
    ply*=exp(-sq(footprint*1.7));
    ply+=hair*3.3;
    n=normalize(n+vec3(side,0)*(.17*sin(twist)*exp(-sq(footprint*1.7))+.39*hair));
    float ao=(.35+.65*smoothstep(-.3,.23,h.x+.17*cap-.14))*(.65+.35*cap);
    float lam=max(0.,dot(n,L))+.14*max(0.,-dot(n,L));
    vec3 H=normalize(L+vec3(0,0,1));
    vec3 T=normalize(vec3(d-.32*side*cap,h.y+.32*s));
    float flash=exp(-sq(dot(H,T)*4.))*(.25+.75*lam)*(.6+1.6*max(hair,0.));
    dye*=.7+.6*noise(vec2(t*.85,phase*.33));
    return (dye*(.19+.93*lam)+vec3(.029,.033,.038)*flash)*ao*max(.18,1.+.21*ply);
}
// Broad bias fold and a shallower ridge ending at the binding.
float relief(vec2 p){
    float a=p.x+14.+.46*p.y+1.8*sin(.17*p.y);
    float b=p.y-4.-.36*p.x;
    return 3.8*exp(-sq(a/5.6))+2.4*exp(-sq(b/4.2))*smoothstep(-16.,0.,p.x);
}
vec3 scene(vec2 p){
    float z=relief(p);
    vec2 grad=vec2(relief(p+vec2(.03,0)),relief(p+vec2(0,.03)))-z;
    grad/=.03;
    vec3 key=L;
    vec3 U=normalize(vec3(1,0,grad.x)),N=normalize(vec3(-grad,1));
    L=vec3(dot(U,key),dot(cross(N,U),key),dot(N,key));
    float edge=1.21*sin(.158*p.y)+.39*sin(.28*p.y+.8);
    float a=p.x+14.+.46*p.y+1.8*sin(.17*p.y);
    float b=p.y-4.-.36*p.x;
    vec2 q=vec2(p.x-edge+.82*(smoothstep(-8.,8.,a)-1.),p.y+.58*smoothstep(-6.,6.,b));
    q+=vec2(.053*sin(.81*q.y+.6*q.x)+.09*sin(.38*q.y-.17*q.x),.074*sin(.48*q.x+.36*q.y)+.04*sin(.91*q.x-.48*q.y));
    vec2 ij=floor(q+.5),r=q-ij;
    ij.x=min(ij.x,0.); r.x=q.x-ij.x;
    vec2 w=level(ij,vec2(0,1),r.y),f=-level(ij,vec2(1,0),r.x);
    vec3 cream=vec3(.72,.605,.45);
    vec3 dye=ij.x< -6.5 ? vec3(.024,.054,.09)*(.6+.8*hash(vec2(ij.x,8))) : cream;
    if(ij.x==-3.||ij.x==-4.) dye=vec3(.45,.031,.019);
    float rw=.444+.046*noise(vec2(ij.x*7.,q.y*1.3));
    float rf=.403+.061*noise(vec2(ij.y*3.,min(q.x,0.)*1.2));
    rw+=.014*(noise(vec2(ij.x*28.,q.y*10.))-.5);
    rf+=.018*(noise(vec2(ij.y*82.,min(q.x,0.)*11.))-.5);
    // Width contracts on the descending flank and spreads on a float.
    rw-=.019*abs(w.y);
    rf-=.021*abs(f.y)*(1.-step(0.,q.x));
    float x=r.x/rw,y=-r.y/rf;
    vec2 dir=vec2(1,0);
    float orient=1.-2.*mod(ij.y,2.);
    float path=orient*q.x+(1.-orient)*PI*.25+floor(ij.y*.5)*7.;
    if(q.x<=0.){y*=orient;dir*=orient;f.y*=orient;}
    if(q.x>0.){
        float v=mod(q.y+.5,2.)-1.;
        float a=atan(v,q.x);
        dir=vec2(-sin(a),cos(a));
        rf=mix(rf,.438,smoothstep(0.,.42,q.x));
        y=(length(vec2(q.x,v))-.5)/rf;
        path=(a+PI*.5)*.5+floor(ij.y*.5)*7.;
        f=vec2(.275*sin(a),.55*cos(a));
    }
    float abrasion=noise(vec2(q.x*4.,q.y*.87))*.6+noise(q*.34)*.4;
    if(ij.x< -6.5) dye+=vec3(.068,.083,.09)*smoothstep(.56,.93,abrasion);
    vec3 warp=yarn(dye,x,q.y+ij.x*19.37,vec2(0,1),w);
    vec3 pick=yarn(cream,y,path,dir,f);
    float body=1.-smoothstep(-7.4,-5.9,q.x);
    pick*=mix(vec3(1),vec3(.205,.31,.44),body);
    warp*=1.-.68*smoothstep(-.1,.24,f.x)*exp(-max(abs(y)-1.,0.)*3.);
    pick*=1.-.7*smoothstep(-.1,.24,w.x)*exp(-max(abs(x)-1.,0.)*3.);
    // Pressure flattens the upper yarn. Tiny fibres bridge the margins.
    float fleck=noise(q*16.);
    float nap=.028*(fleck-.5)*exp(-sq(10.*fp));
    float ma=1.-smoothstep(rw-fp*.76-.012,rw+fp*.76+.012,abs(r.x)+nap);
    float mb=1.-smoothstep(rf-fp*.76-.012,rf+fp*.76+.012,abs(y)*rf-nap);
    float falloff=max(q.x-.74,0.);
    // Evaluate lift at the casting edge. The table beyond it is flat.
    float lift=relief(vec2(edge,p.y));
    float spread=(.62+lift)*max(-key.x,0.)/max(.4,key.z);
    float shade=.17+.83*smoothstep(spread-.74-lift*1.13,spread+1.55+lift*1.15,falloff);
    shade*=.25+.75*smoothstep(.0,1.3+lift,falloff);
    vec3 bg=vec3(.096,.077,.066)*shade*(.83+.19*noise(p*.6)+.11*noise(p*8.));
    bg=mix(bg,vec3(.018,.016,.014),1.-smoothstep(.0,.65,q.x));
    vec3 c=mix(bg,warp,ma);
    c=mix(c,pick,mb);
    c=mix(c,warp,smoothstep(-.025,.025,w.x-f.x)*ma*mb);
    // Loose cotton fibres, bowed between neighbouring points on the return.
    if(q.x>.18 && q.x<1.68){
        float fuzz=0.;
        for(int k=0;k<8;k++){
            float id=float(k);
            float t=q.y*(.61+.96*hash(vec2(id,7.)))+id*.327;
            vec2 seed=vec2(floor(t),id*15.);
            float u=fract(t);
            float reach=.18+.53*hash(seed);
            float xf=.53+reach*sin(PI*u)+.115*sin(TAU*u+id)+.04*sin(11.*u+id);
            float width=.003+.004*hash(seed+13.);
            fuzz+=smoothstep(.25,.84,hash(seed+6.))*sin(PI*u)*exp(-sq((q.x-xf)/(width+fp*.68)))*width/(width+fp*.68);
        }
        c=mix(c,cream*(.45+.45*key.z),min(.68,fuzz*.36));
    }
    // Fine protruding ends change direction independently of the main ply.
    if(q.x<.99){
        float veil=0.;
        for(int k=0;k<4;k++){
            vec2 v=turn(1.27*float(k)+.4)*q*1.3;
            vec2 seed=floor(v)+float(k)*19.;
            vec2 u=fract(v)-.5;
            float d=u.y+.15*sin(u.x*4.+6.*hash(seed))+.4*(hash(seed+1.)-.5);
            float radius=.009+fp;
            veil+=exp(-sq(d/radius)-sq(u.x*5.))*smoothstep(.44,.98,hash(seed+9.))*.008/radius;
        }
        c+=vec3(.069,.063,.058)*veil*(1.-smoothstep(.6,.99,q.x));
    }
    return c;
}
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
vec3 film(vec3 x){return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
void main(){
    float a=TAU*fract(uTime/3.);
    fp=(uCamMode==1?14.:43.)/max(1.,uResolution.y);
    vec2 p=turn(.32)*(gl_FragCoord.xy-.5*uResolution)*fp-vec2(uCamMode==1?3.:9.,0);
    L=normalize(vec3(-.85*cos(a-2.3),.58+.36*sin(a-2.3),uLightMode==2?.16:.78));
    if(uLightMode==3)L=normalize(vec3(1.,.35+.44*sin(a),-.12));
    vec3 key=L;
    vec2 offset=vec2(.28,.19)*fp;
    vec3 col=scene(p+offset);
    L=key;
    vec3 c=film((col+scene(p-offset))*.45);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
