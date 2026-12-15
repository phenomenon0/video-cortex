#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-07-recurved-stem-prickles
// Rose cane | laterally flattened, recurved prickles inserted into the outer stem.
// Filmic fit by Krzysztof Narkowicz. Smooth union after Inigo Quilez.
// Three-second azimuth inspection, orthographic macro lens.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen,uLoop;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float PI=3.14159265;
const float TAU=6.28318531;
float sat(float x){return clamp(x,0.,1.);}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float gauss(float x){return exp(-x*x);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float yaw;
vec2 axis(float y){return vec2(.033*sin(3.7*y+.2),.022*cos(4.*y));}
float radius(float y){return .19-.018*y+.008*sin(8.*y+.6)+.004*cos(15.*y);}
vec4 bud(float y){
    if(y<-.277)return vec4(-.515,.11,.81,.137);
    if(y<.321)return vec4(.054,1.105,1.03,.19);
    return vec4(.539,-1.83,.81,.152);
}
// In local coordinates x points away from the cane. Each section
// narrows across the grain as the lower lip sweeps into the tip.
vec3 hook(vec2 v,float y,vec4 b){
    vec2 q=rot(b.y)*v;
    return vec3((q.y-radius(y))/b.z,(y-b.x)/b.z,q.x/b.z);
}
vec3 field(vec3 p){
    vec2 v=p.xz-axis(p.y);
    float d=length(v)-radius(p.y);
    vec3 result=vec3(d,0.,0.);
    for(int i=0;i<3;i++){
        vec4 b=bud(.5*float(i-1));
        vec3 q=hook(v,p.y,b);
        float t=clamp(q.x/.376,-.16,1.);
        float s=1.-t;
        float mid=.028*sin(3.14*t)-b.w*t*t*t;
        vec2 w=vec2(q.y-mid,(q.z-.016*t*t)*(1.78-.27*t));
        float h=.166*s*(.82+.31*s*s-.13*s+.18*t*t);
        float a=max((length(w)-h)*.50,max(q.x-.376,-q.x-.065))*b.z;
        float k=.053*b.z;
        float f=sat(.5+.5*(d-a)/k);
        float dist=mix(d,a,f)-k*f*(1.-f);
        if(dist<result.x)result=vec3(dist,f,max(0.,t));
    }
    return result;
}
vec3 normal(vec3 p){
    vec2 e=vec2(.00023,-.00023);
    return normalize(e.xyy*field(p+e.xyy).x+e.yyx*field(p+e.yyx).x+
                     e.yxy*field(p+e.yxy).x+e.xxx*field(p+e.xxx).x);
}
float shadow(vec3 p,vec3 L){
    float r=1.,s=.006;
    for(int i=0;i<34;i++){
        float d=field(p+s*L).x;
        r=min(r,11.*d/s);
        if(r<.01||s>.82)break;
        s+=clamp(d,.003,.09);
    }
    return sat(r);
}
vec3 garden(vec2 p){
    vec2 q=p+vec2(.19*yaw,0);
    float light=mix(fbm(q*1.09+14.),noise2(q*2.1+8.),.44);
    vec3 c=mix(vec3(.005,.018,.019),vec3(.145,.164,.061),smoothstep(.33,.8,light));
    c*=.36+.86*smoothstep(-.85,.78,q.y-.24*q.x);
    for(int i=0;i<42;i++){
        float j=float(i);
        vec2 a=vec2(hash(vec2(j,78)),hash(vec2(j,71)))*vec2(3.2,2.5)-vec2(1.6,1.1);
        float r=hash(vec2(j,9));
        float d=length(q-a+vec2(.08*r*yaw+.38,.07));
        c+=vec3(.86,.87,.51)*(.012+.166*r*r)*smoothstep(.27,.75,light)*(1.-smoothstep(.035+.086*r,.126+.129*r,d));
    }
    return c;
}
vec3 shade(vec3 p,vec3 V){
    vec3 N=normal(p),F=field(p);
    vec2 v=p.xz-axis(p.y);
    vec4 b=bud(p.y);
    vec3 q=hook(v,p.y,b);
    float f=F.y,t=F.z;
    vec2 uv=vec2(atan(v.x,v.y)*.19,p.y);
    float m=fbm(uv*vec2(17,6));
    uv.x+=.009*m;
    float vein=fbm(uv*vec2(175,26));
    float grain=noise2(uv*415.);
    vec2 grid=uv*vec2(23,15);
    vec2 id=floor(grid);
    vec2 cell=fract(grid)-.217-.566*vec2(hash(id),hash(id+1.));
    cell.y+=.16*cell.x*(hash(id+7.)-.5);
    float spot=length(cell*vec2(1,1.7+1.66*hash(id+8.)))/(.48+1.2*hash(id+11.));
    float pore=(1.-smoothstep(.045,.125,spot))*smoothstep(.31,.71,hash(id+5.));
    vec3 skin=mix(vec3(.042,.088,.015),vec3(.19,.257,.048),sat(m*1.65-.32));
    skin=mix(skin,vec3(.169,.051,.024),smoothstep(.53,.84,m+.112*v.x/.19+.08*vein));
    skin*=.54+.70*vein+.21*grain;
    skin=mix(skin,vec3(.58,.39,.16),pore*.57);
    float w=(q.y-.028*sin(3.14*t)+b.w*t*t*t)/(.166*(1.-t)*(.82+.31*(1.-t)*(1.-t)-.13*(1.-t)+.18*t*t)+.012);
    vec2 flow=vec2(t*6.,w*16.+b.x*72.);
    float streak=fbm(flow+noise2(flow*.41));
    vec3 wax=mix(vec3(.119,.008,.008),vec3(.46,.056,.018),streak);
    wax=mix(wax,vec3(.57,.247,.056),smoothstep(.55,1.07,t+streak*.21));
    vec2 tissue=vec2(q.x,q.y+.37*q.z);
    float pits=noise2(tissue*520.)-.5;
    float strata=fbm(flow*2.73+streak*2.)-.5;
    wax*=1.+.3*pits+.41*strata-.67*smoothstep(.85,1.,t);
    wax+=vec3(.23,.128,.067)*smoothstep(.72,.90,streak+.23*pits)*(.95-t);
    skin*=1.-.21*gauss((spot-.122)*29.)*smoothstep(.31,.71,hash(id+5.));
    vec3 color=mix(skin,wax,smoothstep(.18,.87,f+.17*(vein-.5)));
    N=normalize(N+mix(vec3(.178*(vein-.5)+.095*(grain-.5),.135*(grain-.5),.055*(vein-.5)),vec3(.051,.226,.118)*(streak-.5+strata+.65*pits),f));
    vec3 L=normalize(vec3(-.15,.82,.57));
    if(uLightMode==2)L=normalize(vec3(.95,.28,.02));
    if(uLightMode==3)L=normalize(vec3(.36,.51,-.86));
    float vis=shadow(p+.002*N,L);
    float ao=.54+.46*sat(field(p+N*.074).x/.074);
    float spec=pow(sat(dot(N,normalize(V+L))),59.);
    vec3 c=color*(vec3(.23,.29,.34)*ao*(.82+.45*N.y)+vec3(1.6,1.38,1.06)*vis*sat(dot(N,L)));
    c+=vec3(1,.91,.72)*spec*.28*vis;
    c+=vec3(1.,.32,.086)*f*(.035+.28*t)*sat(dot(-N,L))*(.35+.65*t);
    c+=vec3(.108,.151,.119)*pow(1.-sat(dot(N,V)),3.)*(.52+.45*N.y);
    vec3 edge=normalize(vec3(.79,.54,-.34));
    float fill=pow(sat(dot(N,normalize(V+edge))),27.);
    c+=(vec3(.21,.174,.109)*fill+color*.59*sat(dot(N,edge)))*ao;
    return c;
}
vec3 render(vec2 uv){
    vec2 xy=rot(.51)*uv*(uCamMode==1?.355:.808)+(uCamMode==1?vec2(.318,.005):vec2(.036,.035));
    vec3 V=vec3(sin(yaw),0,cos(yaw));
    vec3 p=vec3(xy.x*V.z,xy.y,-xy.x*V.x)+V*.69;
    for(int i=0;i<110;i++){
        float d=field(p).x;
        if(d<.00013)return shade(p,V);
        p-=V*d*.76;
        if(dot(p,V)<-.68)break;
    }
    return garden(uv*(uCamMode==1?.46:1.));
}
void main(){
    yaw=.365*sin(TAU*fract(uTime/3.)+.48);
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec2 a=vec2(.25,.75)/uResolution.y;
    vec3 c=.25*(render(uv+a)+render(uv-a)+render(uv+vec2(a.y,-a.x))+render(uv-vec2(a.y,-a.x)));
    c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
    c=pow(c,vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
