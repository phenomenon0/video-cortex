#version 300 es
precision highp float;
precision highp int;
// 904 | Cytoplasmic streaming
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float TAU=6.28318530718;
const vec2 core=vec2(.388,.111);
const float arc=.153;
const float Q=.499+arc*TAU*.25;
const float run=4.*Q;
float px,phase,focus,salt;
vec2 light;
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float dot2(vec2 v){return dot(v,v);}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float h(vec2 p){
    uvec2 v=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
    uint z=v.x^v.y;
    z=(z^(z>>16))*2246822519u;
    z=(z^(z>>13))*3266489917u;
    return float(z^(z>>16))/4294967296.;
}
float n(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+1.),f.x),f.y);
}
float tissue(vec2 p){
    mat2 m=mat2(1.71,1.23,-1.23,1.71);
    return .52*n(p)+.27*n(m*p)+.14*n(m*m*p)+.07*n(m*m*m*p);
}
float box(vec2 p,vec2 b){
    vec2 q=abs(p)-b;
    return length(max(q,0.))+min(0.,max(q.x,q.y));
}
// Unroll four straights and four arcs, starting halfway up the right wall.
vec2 cortex(vec2 p){
    vec2 a=abs(p),d=a-core;
    float s=clamp(a.y,0.,core.y)+max(-d.x,0.);
    if(d.y>0.) s+=arc*atan(d.y,max(d.x,0.));
    if(p.x<0.) s=2.*Q-s;
    if(p.y<0.) s=run-s;
    return vec2(s,box(p,core));
}
// Out-of-focus discs at the far surface
float haze(vec2 p,float blur){
    vec2 i=floor(p-.5);
    float b=0.;
    for(int j=0;j<2;j++)for(int k=0;k<2;k++){
        vec2 id=i+vec2(k,j);
        uint bits=uint(h(id+52.)*16777215.);
        vec2 r=p-id-.5-.60*(vec2(bits&255u,(bits>>8)&255u)/255.-.5);
        float t=float(bits>>16)/255.;
        b+=t*t*(1.-smoothstep(.18*t,.27*t+.9*blur,length(r)));
    }
    return b;
}
vec3 plastids(vec3 c,vec2 uv,float count,float y,float scale,float fade){
    float stepS=run/count;
    float base=floor(uv.x/stepS);
    for(int j=-1;j<=1;j++){
        float i=base+float(j);
        vec2 id=vec2(mod(i,count),count+salt);
        float a=h(id),b=h(id+7.),e=h(id-19.);
        if(e<.12) continue;
        vec2 v=uv-vec2((i+.25+.5*a)*stepS,y+.029*(b-.5));
        vec2 r=turn(1.65*(e-.55))*v/(scale*vec2(.032+.013*b,.017+.01*a));
        if(dot2(r)>2.65) continue;
        float f=tissue(r*3.6+id);
        float d=length(r)+.18*(f-.5);
        float soft=px/.023+.018+.11*sq(b)+.21*(1.-focus);
        float z=sqrt(max(0.,1.-d*d));
        float rim=g((d-.89)/(.063+soft));
        vec2 stack=r*vec2(7.3,4.1)+id+f*1.4;
        float grains=haze(stack,.26);
        float lamella=.5+.5*cos(72.*r.y+9.*f+3.*r.x);
        grains=grains*(.56+.84*lamella)+.15*lamella*f;
        float key=dot(r,light);
        float glint=g((d-.81)/(.07+soft))*smoothstep(.28,.86,key);
        vec3 body=mix(vec3(.018,.109,.025),vec3(.23,.43,.032),a*a);
        body*= (.23+1.24*f+2.35*grains)*(.57+.56*z+.38*key);
        body+=vec3(.106,.24,.021)*rim*(.4+f)+vec3(.46,.71,.34)*glint*(.3+1.5*f);
        body+=vec3(.34,.42,.13)*g(length((r-vec2(.6*a-.3,.6*b-.3))*vec2(4.,5.)));
        c*=1.-.67*fade*g(.94*length(r-vec2(.1,-.25)));
        c=mix(c,body,fade*(1.-smoothstep(1.-soft,1.+soft,d)));
        c+=fade*vec3(.026,.09,.014)*g(d);
    }
    return c;
}
// A periodic train advances by exactly one repeat each loop. Different
// train lengths produce shear without forcing a full lap in three seconds.
vec3 flow(vec2 uv,float repeats,float count,float y,float width,float size){
    float stride=run/repeats;
    float x=(uv.x/stride-phase)*count;
    float cell=stride/count;
    vec3 l=vec3(0);
    for(int j=-1;j<=1;j++){
        float i=floor(x)+float(j);
        vec2 id=vec2(mod(i,count),repeats+salt);
        uint bits=uint(h(id-11.)*16777215.);
        float a=float(bits&255u)/255.,b=float((bits>>8)&255u)/255.,k=float(bits>>16)/255.;
        float t=TAU*(phase+a);
        vec2 v=vec2((x-i-.18-.64*b)*cell,uv.y-y-width*(k-.5)-.003*sin(t));
        float rad=size*(.27+.88*a*a);
        float w=sqrt(rad*rad+px*px+sq(.002*sin(t)));
        vec2 r=v/w;
        float d=length(r);
        if(d>7.)continue;
        float amp=(.31+1.5*b)*sq(rad/w);
        float ring=g((d-.77)*5.4);
        l+=amp*(vec3(1.,.39,.036)*(.54*g(d)+.67*ring+.098*g(d*.35))
             +vec3(1.,.92,.54)*2.95*g(length(r-vec2(-.26,.26))*2.45));
    }
    return l;
}
vec3 film(vec3 x){
    return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));
}
void main(){
    phase=fract(uTime/3.);
    float zoom=uCamMode==1?2.5:1.;
    px=1./(zoom*uResolution.y);
    vec2 screen=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 p=turn(-.32)*screen/zoom;
    if(uCamMode==1)p+=vec2(.32,-.213);
    light=uLightMode==2?vec2(.97,.24):vec2(-.51,.86);
    float grain=h(gl_FragCoord.xy)-.5;
    vec2 world=p;
    p+=.046*(vec2(tissue(p*4.+12.),tissue(p*4.-5.))-.5);
    p.y+=.021*sin(6.*p.x+.7)+.009*sin(14.*p.x);
    vec2 pitch=vec2(1.196,.642);
    float row=floor(p.y/pitch.y+.5);
    p.x+=row*.394;
    vec2 tile=floor(p/pitch+.5);
    p-=pitch*tile;
    salt=floor(100.*h(tile));
    focus=dot(tile,tile)==0.?1.:.38;
    float cloud=tissue(world*8.+2.);
    float micro=tissue(world*142.);
    float scatter=haze(world*12.,.47)+.41*haze(world*27.,.36);
    vec3 c=vec3(.003,.014,.024)+vec3(.008,.044,.047)*cloud*cloud
          + vec3(.012,.035,.026)*scatter*(.32+.68*cloud);
    vec2 uv=cortex(p);
    float wall=.067-box(p,vec2(.52,.243));
    float joint=min(.598-abs(p.x),.321-abs(p.y));
    float join=smoothstep(.0,.010,joint);
    float dev=(micro-.5)*.004*join;
    float d=wall+dev;
    float fold=tissue(world*12.)-.5;
    float ton=uv.y-.081+.043*fold+.004*(micro-.5);
    float gel=smoothstep(-.028,.042,ton);
    float field=(.48+cloud)*(.4+micro);
    c+=vec3(.025,.083,.044)*field*(gel+.38*g(ton/.038));
    c+=vec3(.08,.16,.084)*g(ton/.003)*field;
    uv.y+=.010*fold;
    float vis=focus*(1.-.84*uOpen)*smoothstep(-.003,.012,wall);
    if(uv.y>.051 && vis>.001){
        c=plastids(c,uv,39.,.166,.95,vis);
        c=plastids(c,uv,52.,.115,.73,.78*vis);
    }
    vec3 sparks=vec3(0);
    if(uv.y>.039 && wall>-.003){
        vec2 current=uv;
        current.y+=.019*fold;
        float lane=current.y-.105;
        float ang=TAU*(uv.x/run-phase/6.);
        vec2 advection=vec2(cos(6.*ang),sin(6.*ang))*(1.32+lane*53.);
        float wisps=n(advection*2.1);
        float threads=sin(lane*1140.+19.*wisps+micro*3.);
        float strand=g(threads*2.4)*g((lane+.008)/.026);
        c+=vec3(.065,.084,.037)*strand*wisps*(1.-smoothstep(.001,.003,px));
        c+=vec3(.16,.103,.032)*g(lane/.032)*wisps*wisps;
        sparks=flow(current,7.,15.,.115,.060,.0044)
              +flow(current,5.,9.,.094,.042,.0085)
              +flow(current,9.,18.,.143,.063,.0028);
        sparks*=focus*(.18+1.48*cloud)*(.31+1.29*wisps)*smoothstep(.039,.07,uv.y)*smoothstep(-.003,.01,wall);
    }
    float key=dot(light,normalize(p-clamp(p,vec2(-.52,-.243),vec2(.52,.243))+vec2(.00001)));
    key*=join;
    float edge=.002+(1.-focus)*.009+px;
    float fibers=.42+.55*n(world*255.)+.32*sin(1420.*d+micro*7.);
    float membrane=g((d-.017-.004*fold)/(.0011+px));
    float pores=sq(n(world*190.));
    c+=vec3(.24,.49,.29)*membrane*(.23+1.7*pores)*focus;
    float layers=g(d/.014)*(.43+fibers*.56)+1.2*g((d-.006)/edge)+.47*g((d+.007)/edge);
    c*=1.-.83*g((d-.017)/.011);
    vec3 tint=vec3(.21,.53,.43);
    if(uLightMode==2)c*=vec3(.52,.46,.35)*(.98+.69*key);
    if(uLightMode==3){tint=vec3(.6,.87,.32);c*=vec3(.76,1.42,1.57);}
    c=mix(vec3(.013,.049,.048)*(.5+micro),c,join);
    c+=tint*layers*field*(.16+.85*sq(max(key,0.))+.21*abs(key))*join;
    c+=vec3(.055,.12,.095)*field*g(joint/.0023);
    c+=sparks*(uLightMode==1?.18:1.);
    c*=mix(.47,1.,mix(1.,focus,join))*(.44+1.14*cloud)*(.91-.24*screen.x+.14*screen.y)*exp(-1.3*dot2(screen));
    c=vec3(.016)+.984*(film(c)+grain*.023);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
